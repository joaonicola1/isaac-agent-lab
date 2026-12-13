local mod = RegisterMod("Isaac Agent Room Pilot", 1)
local game = Game()
local json = require("json")
local phase, age, attempt = "off", 0, 0
local goal, timeout = 12, 900
local variant, roomKey, roomName, move, shoot
local A = ButtonAction
local autoStart = false
local firelane = include("firelane")
local threatGate = include("threat_gate")
local shortSearch = include("short_search")
local aimTrace = include("aim_trace")
local aimDiag = include("aim_diag")
local aimState
local diagnostics, contactTrial, firstSeen = false, false, nil
local activePolicy = firelane.id
local policyTicks, modelRejections, modelQueries, previousHealth, healthLoss
local motionOverrides, aimOverrides, contactOverrides
local walks = {left=A.ACTION_LEFT, right=A.ACTION_RIGHT, up=A.ACTION_UP, down=A.ACTION_DOWN}
local shots = {left=A.ACTION_SHOOTLEFT, right=A.ACTION_SHOOTRIGHT, up=A.ACTION_SHOOTUP, down=A.ACTION_SHOOTDOWN}
local variants, condition, fixedVariant = {}, 1, false
local conditions = {}
local projectileKeys, projectileCount, projectilePeak
local obstaclesByType = {}
for name, id in pairs(GridEntityType) do
    if name:match("^GRID_ROCK") or name == "GRID_PIT" or name == "GRID_POOP" or name == "GRID_TNT" then
        obstaclesByType[id] = name
    end
end

local function roomObstacles(room)
    local counts, total = {}, 0
    for i = 0, room:GetGridSize() - 1 do
        local grid = room:GetGridEntity(i)
        local name = grid and obstaclesByType[grid:GetType()]
        if name and grid.CollisionClass ~= GridCollisionClass.COLLISION_NONE then
            counts[name] = (counts[name] or 0) + 1
            total = total + 1
        end
    end
    return counts, total
end

local function change(nextPhase)
    phase, age, move, shoot = nextPhase, 0, nil, nil
end

local function log(kind, extra)
    extra.event, extra.attempt, extra.wall_ms = kind, attempt, Isaac.GetTime()
    extra.policy = activePolicy
    extra.condition = condition
    Isaac.DebugString("ISAAC_BENCH " .. json.encode(extra))
end

local function logDiag(event,tick,data)
    data.event,data.tick,data.attempt,data.condition=event,tick,attempt,condition
    data.room,data.policy,data.version=roomKey,activePolicy,1
    Isaac.DebugString("ISAAC_AIM_DIAG "..json.encode(data))
end

local function diagnosticSearch(room,player,enemies,projectiles,reference,shot,clearShot,referenceDodge)
    local function record(...)
        logDiag("override",age,aimDiag.override(room,player,enemies,projectiles,firstSeen,json.EMPTY_ARRAY,
            reference,shot,...))
    end
    return shortSearch.chooseWithAim(room,player,enemies,projectiles,reference,shot,clearShot,referenceDodge,record)
end

local function note(message)
    Isaac.DebugString("ROOM_PILOT " .. message)
end

local function gotoRoom()
    change("arriving")
    Isaac.ExecuteCommand("goto d." .. tostring(variant))
end

local function startPilot(arguments)
    if phase ~= "off" then return end
    arguments = arguments or ""
    if arguments:match("^%s*legacy%f[%W]") then activePolicy = "legacy" end
    local command = arguments:match("^%s*(%a+)")
    if command == "aimdiag" then
        local id=arguments:match("^%s*aimdiag%s+(%d+)%s*$")
        if not id then note("usage: isaacpilot aimdiag ROOM"); return end
        variants,activePolicy,goal,diagnostics={tonumber(id)},shortSearch.aimId,6,true
    elseif command == "ab" or command == "searchab" or command == "aimbiasab" or command == "contactab" then
        local first, second = arguments:match("^%s*%a+%s+(%d+)%s+(%d+)%s*$")
        if not first or tonumber(first) == tonumber(second) then
            note("usage: isaacpilot " .. command .. " ROOM1 ROOM2 (distinct variants)")
            return
        end
        variants = {tonumber(first), tonumber(first), tonumber(second), tonumber(second)}
        if command == "contactab" then
            conditions = {shortSearch.aimId, shortSearch.contactId, shortSearch.contactId, shortSearch.aimId}
            activePolicy, contactTrial = shortSearch.aimId, true
        elseif command == "aimbiasab" then
            conditions = {shortSearch.id, shortSearch.aimId, shortSearch.aimId, shortSearch.id}
            activePolicy = shortSearch.id
        else
            local challenger = command == "searchab" and shortSearch.id or threatGate.id
            conditions = {firelane.id, challenger, challenger, firelane.id}
        end
        goal = 6
    else
        for id in arguments:gmatch("%d+") do variants[#variants + 1] = tonumber(id) end
    end
    fixedVariant = #variants > 0
    variant = variants[condition] or 1
    change("initial")
    note("armed")
    note("measure d." .. variant)
end

mod:AddCallback(ModCallbacks.MC_EXECUTE_CMD, function(_, command, arguments)
    if command == "isaacpilot" then startPilot(arguments) end
end)

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    if continued then return end
    if autoStart then
        startPilot(type(autoStart) == "string" and autoStart or "")
    end
end)

local function direction(dx, dy, left, right, up, down)
    if dx == 0 and dy == 0 then return nil end
    if math.abs(dx) >= math.abs(dy) then return dx > 0 and right or left end
    return dy > 0 and down or up
end

local function decide(player)
    move, shoot = nil, nil
    local nearest, threatTime, threatMiss = math.huge, math.huge, math.huge
    local threatMove, hostile = nil, 0
    local enemies, projectiles = {}, {}
    for _, entity in ipairs(Isaac.GetRoomEntities()) do
        if entity.Type == EntityType.ENTITY_PROJECTILE then
            local projectile = entity:ToProjectile()
            if not projectile:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
                hostile = hostile + 1
                local key = tostring(entity.Index) .. ":" .. tostring(entity.InitSeed)
                if not projectileKeys[key] then
                    projectileKeys[key] = true
                    projectileCount = projectileCount + 1
                end
            end
        end
        local screen = Isaac.WorldToScreen(entity.Position + entity.PositionOffset)
        if entity.Visible and entity.Color.A > 0 and entity:GetSprite().Color.A > 0
            and screen.X >= 0 and screen.Y >= 0 and screen.X < Isaac.GetScreenWidth()
            and screen.Y < Isaac.GetScreenHeight() then
            local delta = entity.Position - player.Position
            if entity:IsActiveEnemy(false) and not entity:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
                if activePolicy ~= "legacy" then enemies[#enemies + 1] = entity end
                local distance = delta:Length()
                if distance < nearest then
                    nearest = distance
                    shoot = direction(delta.X, delta.Y, A.ACTION_SHOOTLEFT, A.ACTION_SHOOTRIGHT, A.ACTION_SHOOTUP, A.ACTION_SHOOTDOWN)
                    move = nil
                    if distance < 80 then
                        move = direction(-delta.X, -delta.Y, A.ACTION_LEFT, A.ACTION_RIGHT, A.ACTION_UP, A.ACTION_DOWN)
                    end
                end
            elseif entity.Type == EntityType.ENTITY_PROJECTILE then
                if activePolicy ~= "legacy" and not entity:ToProjectile():HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
                    projectiles[#projectiles + 1] = entity
                end
                local vel = entity.Velocity - player.Velocity
                local speed = vel:LengthSquared()
                if speed > 0 then
                    local t = -delta:Dot(vel) / speed
                    local miss = (delta + vel * t):Length()
                    if t >= 0 and t <= 12 and miss <= 24 and (t < threatTime or (t == threatTime and miss < threatMiss)) then
                        local side = -delta.X * vel.Y + delta.Y * vel.X > 0 and -1 or 1
                        threatTime, threatMiss = t, miss
                        threatMove = direction(-vel.Y * side, vel.X * side, A.ACTION_LEFT, A.ACTION_RIGHT, A.ACTION_UP, A.ACTION_DOWN)
                    end
                end
            end
        end
    end
    projectilePeak = math.max(projectilePeak, hostile)
    if activePolicy ~= "legacy" then
        local gate = activePolicy == threatGate.id and threatGate.isThreat or nil
        local search = activePolicy == shortSearch.id and shortSearch.choose or nil
        if activePolicy == shortSearch.aimId then search = shortSearch.chooseWithAim end
        if contactTrial and activePolicy == shortSearch.contactId then search = shortSearch.chooseWithContact end
        if diagnostics then
            aimDiag.seen(firstSeen,projectiles,age)
            aimDiag.seen(firstSeen,enemies,age)
            search=diagnosticSearch
        end
        local walk, shot, mode, rejected, queries, changed, aimChanged, contactChanged = firelane.decide(
            game:GetRoom(), player, enemies, projectiles, gate, search
        )
        move, shoot = walks[walk], shots[shot]
        -- firelane's returned shot already verifies a visible in-range enemy and a clear cardinal ray.
        aimTrace.decision(aimState, age, shot ~= nil, mode == "dodge")
        policyTicks[mode] = policyTicks[mode] + 1
        modelRejections = modelRejections + rejected
        modelQueries = modelQueries + queries
        if changed then motionOverrides = motionOverrides + 1 end
        if aimChanged then aimOverrides = aimOverrides + 1 end
        if contactChanged then contactOverrides = contactOverrides + 1 end
        return
    end
    if threatMove then move = threatMove end
end

mod:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.LATE, function(_, target, amount, flags, source)
    if (diagnostics or contactTrial) and phase=="combat" and target:ToPlayer() then
        logDiag("damage",age,aimDiag.damage(target,amount,flags,source,firstSeen))
    end
    if phase == "combat" and aimState and aimTrace.isPlayerTearHit(target, amount, flags, source, Isaac.GetPlayer(0)) then
        aimTrace.hit(aimState, age)
    end
    -- Leave the engine's damage and subsequent callbacks unchanged.
end)

mod:AddCallback(ModCallbacks.MC_INPUT_ACTION, function(_, entity, hook, action)
    if phase ~= "combat" or not entity or not entity:ToPlayer() or action < 0 or action > 7 then return end
    local chosen = action == move or action == shoot
    if hook == InputHook.GET_ACTION_VALUE then return chosen and 1.0 or 0.0 end
    return chosen
end)

local function health(player)
    return player:GetHearts() + player:GetSoulHearts()
end

local function fightStart()
    local desc = game:GetLevel():GetCurrentRoomDesc().Data
    local seed = game:GetSeeds():GetStartSeedString()
    local level = game:GetLevel()
    local key = string.format("%s:%d:%d:d.%d", seed, level:GetStage(), level:GetStageType(), desc.Variant)
    if roomKey and roomKey ~= key then
        note("abort: room changed from " .. roomKey .. " to " .. key)
        change("done")
        return
    end
    roomKey, roomName = key, desc.Name
    attempt = attempt + 1
    change("combat")
    projectileKeys, projectileCount, projectilePeak = {}, 0, 0
    policyTicks = {aligned=0, dodge=0, reposition=0, search=0}
    previousHealth, healthLoss, modelRejections, modelQueries = health(Isaac.GetPlayer(0)), 0, 0, 0
    motionOverrides, aimOverrides, contactOverrides = 0, 0, 0
    aimState = activePolicy ~= "legacy" and aimTrace.new() or nil
    firstSeen=(diagnostics or contactTrial) and {} or nil
    local grid, obstacles = roomObstacles(game:GetRoom())
    log("start", {room=roomKey, name=roomName, enemies=game:GetRoom():GetAliveEnemiesCount(), grid=grid, obstacles=obstacles,
                  player_type=Isaac.GetPlayer(0):GetPlayerType(), difficulty=game.Difficulty, starting_hp=previousHealth})
    if attempt == goal + 1 then
        note("closed d." .. variant)
        if variants[condition + 1] then
            condition = condition + 1
            variant, roomKey, attempt = variants[condition], nil, 0
            activePolicy = conditions[condition] or activePolicy
            note("measure d." .. variant)
            change("reset")
        else
            note("complete")
            change("done")
        end
    end
end

mod:AddCallback(ModCallbacks.MC_POST_UPDATE, function()
    if phase == "off" or phase == "done" then return end
    age = age + 1
    local room, player = game:GetRoom(), Isaac.GetPlayer(0)
    if phase == "initial" and age >= 8 then
        gotoRoom()
    elseif phase == "arriving" then
        local data = game:GetLevel():GetCurrentRoomDesc().Data
        if age >= 3 and data and data.Variant == variant and not room:IsClear() and room:GetAliveEnemiesCount() > 0 then
            fightStart()
        elseif age == 45 then
            if fixedVariant or attempt > 0 or variant >= 30 then
                note("abort: unable to reload combat room " .. variant)
                change("done")
            else
                variant = variant + 1
                gotoRoom()
            end
        end
    elseif phase == "combat" then
        local currentHealth = health(player)
        if (diagnostics or contactTrial) and currentHealth<previousHealth then
            logDiag("hp_loss",age-1,{before=previousHealth,after=currentHealth,
                loss=previousHealth-currentHealth,sample_tick=age})
        end
        healthLoss = healthLoss + math.max(0, previousHealth - currentHealth)
        previousHealth = currentHealth
        if room:IsClear() or player:IsDead() or age >= timeout then
            local outcome = room:IsClear() and "clear" or (player:IsDead() and "death" or "timeout")
            log("end", {outcome=outcome, ticks=age, hostile_projectiles=projectileCount,
                        peak_projectiles=projectilePeak, policy_ticks=policyTicks, hp_loss=healthLoss,
                        model_rejections=modelRejections, model_queries=modelQueries, motion_overrides=motionOverrides,
                        aim_trace=aimState and aimTrace.finish(aimState, age, json.EMPTY_ARRAY),
                        aim_overrides=aimOverrides, contact_overrides=contactOverrides})
            -- Revive only after recording a terminal death, for the following trial.
            if player:IsDead() then player:Revive() end
            change("reset")
        else
            decide(player)
        end
    elseif phase == "reset" and age >= 3 then
        player:AddHearts(player:GetMaxHearts() - player:GetHearts())
        gotoRoom()
    end
end)
