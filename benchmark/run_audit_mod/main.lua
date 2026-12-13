local mod = RegisterMod("Isaac Agent Run Audit", 1)
local game, json = Game(), require("json")
local run, ids
local d6 = CollectibleType.COLLECTIBLE_D6

local function emit(event, data)
    local level = game:GetLevel()
    run.seq = run.seq + 1
    data.run_id = run.id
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

local function scanActives(player)
    local d6Ready = false
    for slot = 0, 3 do
        local id = player:GetActiveItem(slot)
        local charge = id > 0 and player:GetActiveCharge(slot) or 0
        local battery = id > 0 and player:GetBatteryCharge(slot) or 0
        local previous = run.actives[slot]
        if (previous or id > 0) and (not previous or previous.item_id ~= id
            or previous.charge ~= charge or previous.battery_charge ~= battery) then
            local state = {slot=slot,item_id=id,charge=charge,battery_charge=battery,
                previous_item_id=previous and previous.item_id or 0}
            run.actives[slot] = state
            emit("active_state", state)
        end
        if id == d6 and not player:NeedsCharge(slot) then d6Ready = true end
    end
    return d6Ready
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
    run.offers, run.bosses, run.d6Offers = {}, {}, {}
    local current = game:GetRoom()
    run.clear = current:IsClear()
    emit("room", {first=current:IsFirstVisit(), room_type=current:GetType(), clear=run.clear})
end

local function visible(entity)
    if not entity.Visible or entity.Color.A <= 0 or entity:GetSprite().Color.A <= 0 then return false end
    local point = Isaac.WorldToScreen(entity.Position + entity.PositionOffset)
    return point.X >= 0 and point.Y >= 0 and point.X < Isaac.GetScreenWidth()
        and point.Y < Isaac.GetScreenHeight()
end

local function entityKey(entity)
    return tostring(entity.Index) .. ":" .. tostring(entity.InitSeed)
end

local function emitOffer(event, key, item, id, blind, price, roomType)
    emit(event, {entity=key,item_id=item and id or nil,name=item and item.Name or nil,
        hidden=blind,price=price,room_type=roomType})
end

local function observeOffersAndBosses(d6Ready)
    local blind = (game:GetLevel():GetCurses() & LevelCurse.CURSE_OF_BLIND) ~= 0
    local config = Isaac.GetItemConfig()
    local roomType = game:GetRoom():GetType()
    for _, entity in ipairs(Isaac.GetRoomEntities()) do
        local pedestal = entity.Type == EntityType.ENTITY_PICKUP
            and entity.Variant == PickupVariant.PICKUP_COLLECTIBLE and entity.SubType > 0
        if (pedestal or entity:IsBoss()) and visible(entity) then
            local key = entityKey(entity)
            if pedestal then
                local pickup = entity:ToPickup()
                local item = not blind and config:GetCollectible(entity.SubType) or nil
                local state = tostring(item and entity.SubType) .. ":" .. tostring(pickup.Price)
                if run.offers[key] ~= state then
                    run.offers[key] = state
                    emitOffer("pedestal_offer", key, item, entity.SubType, blind, pickup.Price, roomType)
                end
                if d6Ready and run.d6Offers[key] ~= state then
                    run.d6Offers[key] = state
                    emitOffer("d6_pedestal_ready", key, item, entity.SubType, blind, pickup.Price, roomType)
                end
            elseif not run.bosses[key] then
                run.bosses[key] = true
                emit("boss_seen", {entity=key,type=entity.Type,variant=entity.Variant,
                    subtype=entity.SubType,room_type=roomType})
            end
        end
    end
end

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    if game:GetNumPlayers() ~= 1 then return end
    ids = ids or itemIds()
    run = {seq=0, visit=0, counts={}, contacts={}, resources={}, actives={}}
    local player = Isaac.GetPlayer(0)
    local pair, seeds = _G.IsaacAgentPair, game:GetSeeds()
    if not continued and type(pair) == "table" and type(pair.run_id) == "string"
        and pair.run_id:match("%S") and type(pair.seed) == "number" and math.tointeger(pair.seed)
        and (pair.seed & 0xffffffff) == (seeds:GetStartSeed() & 0xffffffff) then
        run.id = pair.run_id
    end
    emit("start", {seed=seeds:GetStartSeedString(), continued=continued,
                   player_type=player:GetPlayerType(), difficulty=game.Difficulty, challenge=game.Challenge})
    room()
    scanInventory(player, true)
    scanResources(player, true)
    scanActives(player)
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
    if game:GetFrameCount() % 5 == 0 then
        scanInventory(player, false)
        observeOffersAndBosses(scanActives(player))
    end
    local clear = game:GetRoom():IsClear()
    if run.clear ~= clear then emit("room_status", {clear=clear}) end
    run.clear = clear
end)

mod:AddCallback(ModCallbacks.MC_USE_ITEM, function(_, id, _, _, flags, slot)
    if run then emit("active_use", {item_id=id,use_flags=flags,slot=slot}) end
end)

mod:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, function(_, npc)
    if run and npc:IsBoss() then
        emit("boss_death", {entity=entityKey(npc),type=npc.Type,variant=npc.Variant,
            subtype=npc.SubType,room_type=game:GetRoom():GetType()})
    end
end)

local function finish(outcome)
    if not run then return end
    local player = Isaac.GetPlayer(0)
    scanInventory(player, false)
    scanResources(player, false)
    scanActives(player)
    emit("end", {outcome=outcome})
    run = nil
end

mod:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, function() finish("death") end, EntityType.ENTITY_PLAYER)
mod:AddCallback(ModCallbacks.MC_POST_GAME_END, function(_, died) finish(died and "death" or "ending") end)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function() finish("exit") end)
