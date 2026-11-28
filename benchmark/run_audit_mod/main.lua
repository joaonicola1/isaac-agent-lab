local mod = RegisterMod("Isaac Agent Run Audit", 1)
local game, json = Game(), require("json")
local run, ids

local function emit(event, data)
    local level = game:GetLevel()
    run.seq = run.seq + 1
    data.event, data.seq, data.tick = event, run.seq, game:GetFrameCount()
    data.stage, data.stage_type = level:GetStage(), level:GetStageType()
    data.room_id, data.visit = level:GetCurrentRoomIndex(), run.visit
    Isaac.DebugString("ISAAC_AUDIT " .. json.encode(data))
end

local function itemIds()
    local config, result = Isaac.GetItemConfig(), {}
    for id = 1, config:GetCollectibles().Size - 1 do
        if config:GetCollectible(id) then result[#result + 1] = id end
    end
    return result
end

local function scanInventory(player, baseline)
    local active, slots = {}, {}
    for slot = 0, 3 do
        local id = player:GetActiveItem(slot)
        slots[tostring(slot)] = id
        if id > 0 then active[id] = (active[id] or 0) + 1 end
    end
    for _, id in ipairs(ids) do
        local count = math.max(player:GetCollectibleNum(id, true), active[id] or 0)
        local before = run.counts[id] or 0
        if count ~= before then
            local data = {item_id=id, name=Isaac.GetItemConfig():GetCollectible(id).Name,
                          before=before, after=count, active_slots=slots}
            local contact = run.contacts[id]
            if not baseline and count > before and contact and contact.visit == run.visit
                and game:GetFrameCount() - contact.tick <= 150 then
                data.pedestal_seed, data.contact_tick = contact.seed, contact.tick
                run.contacts[id] = nil
            end
            emit(baseline and "starting_item" or "item_change", data)
            run.counts[id] = count
        end
    end
end

local function scanResources(player, baseline)
    local current = {coins=player:GetNumCoins(), bombs=player:GetNumBombs(), keys=player:GetNumKeys(),
                     red_half_hearts=player:GetHearts(), soul_half_hearts=player:GetSoulHearts()}
    for name, value in pairs(current) do
        if baseline or value ~= run.resources[name] then
            emit(baseline and "starting_resource" or "resource_change",
                 {resource=name, before=run.resources[name], after=value})
        end
    end
    run.resources = current
end

local function room()
    if not run then return end
    run.visit, run.contacts = run.visit + 1, {}
    local current = game:GetRoom()
    run.clear = current:IsClear()
    emit("room", {first=current:IsFirstVisit(), room_type=current:GetType(), clear=run.clear})
end

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    if game:GetNumPlayers() ~= 1 then return end
    ids = ids or itemIds()
    run = {seq=0, visit=0, counts={}, contacts={}, resources={}}
    local player = Isaac.GetPlayer(0)
    emit("start", {seed=game:GetSeeds():GetStartSeedString(), continued=continued,
                   player_type=player:GetPlayerType(), difficulty=game.Difficulty, challenge=game.Challenge})
    room()
    scanInventory(player, true)
    scanResources(player, true)
end)

mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, room)

mod:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, function(_, pickup, collider)
    if not run or not collider:ToPlayer() or pickup.SubType <= 0 then return end
    local id, tick = pickup.SubType, game:GetFrameCount()
    local previous = run.contacts[id]
    if not previous or previous.seed ~= pickup.InitSeed or tick - previous.tick > 150 then
        emit("pedestal_contact", {item_id=id, pedestal_seed=pickup.InitSeed})
    end
    run.contacts[id] = {visit=run.visit, seed=pickup.InitSeed, tick=tick}
end, PickupVariant.PICKUP_COLLECTIBLE)

mod:AddCallback(ModCallbacks.MC_POST_UPDATE, function()
    if not run then return end
    local player = Isaac.GetPlayer(0)
    scanResources(player, false)
    if game:GetFrameCount() % 5 == 0 then scanInventory(player, false) end
    local clear = game:GetRoom():IsClear()
    if run.clear ~= clear then emit("room_status", {clear=clear}) end
    run.clear = clear
end)

local function finish(outcome)
    if not run then return end
    local player = Isaac.GetPlayer(0)
    scanInventory(player, false)
    scanResources(player, false)
    emit("end", {outcome=outcome})
    run = nil
end

mod:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, function() finish("death") end, EntityType.ENTITY_PLAYER)
mod:AddCallback(ModCallbacks.MC_POST_GAME_END, function(_, died) finish(died and "death" or "ending") end)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function() finish("exit") end)
