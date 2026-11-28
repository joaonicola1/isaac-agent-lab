local mod = RegisterMod("Isaac Agent Telemetry", 1)
local json = require("json")
local game = Game()
local run
local SAMPLE_TICKS = 3

local function emit(kind, fields)
    run.seq = run.seq + 1
    fields.v, fields.event, fields.seq = 1, kind, run.seq
    fields.tick, fields.visit = run.tick, run.visit
    fields.ms = (Isaac.GetTime() - run.started) % 4294967296
    Isaac.DebugString("ISAAC_AGENT " .. json.encode(fields))
end

local function finish(reason)
    if run then
        emit("end", {reason = reason})
        run = nil
    end
end

local function checkRoom()
    local clear = game:GetRoom():IsClear()
    if not clear and not run.fighting then
        run.fighting = true
        emit("combat", {})
    elseif clear and run.fighting then
        run.fighting = false
        emit("clear", {})
    end
end

local function enter()
    if not run then return end
    run.visit = run.visit + 1
    run.fighting = false
    emit("room", {})
    checkRoom()
end

local function health(player)
    return player:GetHearts() + player:GetSoulHearts()
end

local function trackHealth()
    local current = health(Isaac.GetPlayer(0))
    if current < run.hp then
        emit("hp_loss", {units = run.hp - current})
    end
    run.hp = current
end

local function start(_, continued)
    finish("restart")
    local player = Isaac.GetPlayer(0)
    if continued or player:GetPlayerType() ~= PlayerType.PLAYER_ISAAC
        or game.Difficulty ~= Difficulty.DIFFICULTY_NORMAL
        or game.Challenge ~= Challenge.CHALLENGE_NULL or game:GetNumPlayers() ~= 1 then
        return
    end
    run = {visit = 0, seq = 0, tick = 0, started = Isaac.GetTime(), hp = health(player)}
    emit("start", {seed = game:GetSeeds():GetStartSeedString()})
    -- The first MC_POST_NEW_ROOM precedes MC_POST_GAME_STARTED.
    enter()
end

local function motion(entity)
    return {x = entity.Position.X, y = entity.Position.Y,
            vx = entity.Velocity.X, vy = entity.Velocity.Y}
end

local function onScreen(entity, width, height)
    if not entity.Visible or entity.Color.A <= 0 or entity:GetSprite().Color.A <= 0 then
        return false
    end
    local pos = Isaac.WorldToScreen(entity.Position + entity.PositionOffset)
    return pos.X >= 0 and pos.Y >= 0 and pos.X < width and pos.Y < height
end

local function sample()
    local entities = {}
    local width, height = Isaac.GetScreenWidth(), Isaac.GetScreenHeight()
    for _, entity in ipairs(Isaac.GetRoomEntities()) do
        if onScreen(entity, width, height) then
            local kind
            if entity.Type == EntityType.ENTITY_PROJECTILE then
                kind = "projectile"
            elseif entity:IsActiveEnemy(false) and not entity:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
                kind = "enemy"
            end
            if kind then
                local value = motion(entity)
                value.kind = kind
                entities[#entities + 1] = value
            end
        end
    end
    emit("obs", {player = motion(Isaac.GetPlayer(0)),
                 entities = #entities > 0 and entities or json.EMPTY_ARRAY})
end

local function update()
    if not run then return end
    run.tick = run.tick + 1
    if game:GetNumPlayers() ~= 1 then
        finish("coop")
        return
    end
    trackHealth()
    checkRoom()
    if run.tick == 1 or run.tick % SAMPLE_TICKS == 0 then sample() end
end

local function momDied(_, npc)
    if not run or npc.Variant ~= 0 then return end
    local level = game:GetLevel()
    local stage, variant = level:GetStage(), level:GetStageType()
    local xl = (level:GetCurses() & LevelCurse.CURSE_OF_LABYRINTH) ~= 0
    local depth = stage == LevelStage.STAGE3_2 or (stage == LevelStage.STAGE3_1 and xl)
    if depth and variant <= StageType.STAGETYPE_AFTERBIRTH and not level:IsAscent()
        and game:GetRoom():GetType() == RoomType.ROOM_BOSS then
        trackHealth()
        checkRoom()
        finish("mom")
    end
end

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, start)
mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, enter)
mod:AddCallback(ModCallbacks.MC_POST_UPDATE, update)
mod:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, momDied, EntityType.ENTITY_MOM)
mod:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, function() finish("death") end, EntityType.ENTITY_PLAYER)
mod:AddCallback(ModCallbacks.MC_POST_GAME_END, function(_, died)
    finish(died and "death" or "other_ending")
end)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function() finish("exit") end)
