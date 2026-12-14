local mod = RegisterMod("Isaac Agent Natural Run",1)
local game,json = Game(),require("json")
local fight,nav=include("run_firelane"),include("run_nav")
local setting=include("run_settings")
local breakPoop=type(setting)=="table" and setting.break_poop==true
local selectivePoop=type(setting)=="table" and setting.selective_poop==true
local firstHitPoop=type(setting)=="table" and setting.first_hit_poop==true
local firstHitRevision="visible-first-hit-poop-v3"
local plainRevision,selectiveRevision="visible-plain-poop-v1","visible-selective-poop-v2"
if type(setting)=="table" then setting=setting.policy end
local search=setting~="original" and include("run_short_search") or nil
local breach=setting=="driver" and include("run_breach") or nil
local breachId="visible-plate-breach-v4"
local brakeId="visible-plate-brake-v5"
local pickupId="visible-pedestal-choice-v1"
local exitRetryId="visible-treasure-exit-retry-v6"
local frontierRetryId="visible-frontier-retry-v7"
local wallAimId="visible-wall-aim-v2"
local leadId="visible-lead-v1"
local learnedId="visible-lead-ridge-v1"
local motionWeights=setting=="driver" and include("run_motion") or nil
local function validMotion(weights)
    if type(weights)~="table" or #weights~=9 then return false end
    for i=1,9 do
        if type(weights[i])~="table" or #weights[i]~=15 then return false end
        for h=1,15 do
            local v=weights[i][h]
            if type(v)~="number" or not (v>=0 and v<=1.5) then return false end
        end
    end
    return true
end
local trapId="visible-trap-detour-v1"
local clearId="visible-clear-room-v1"
local rewardId="visible-reward-v1"
local lootId="visible-loot-fire-v1"
local plateExitId="visible-plate-exit-v1"
local combatId="visible-combat-distance-v1"
local revisitId="visible-frontier-revisit-v8"
local function hasFrontierRetry(revision)
    return revision==frontierRetryId or revision==revisitId
end
local function breachReady(revision)
    return type(breach)=="table" and breach.id==breachId and type(breach.tick)=="function" and type(breach.plan)=="function"
        and (revision~=brakeId or breach.brakeId==brakeId)
end
if setting=="driver" then
    Isaac.DebugString("ISAAC_RUN_MODULE "..json.encode({module="run_breach",ready=breachReady(),
        expected=breachId,brake_ready=breachReady(brakeId),actual=type(breach)=="table" and breach.id or false,
        plan=type(breach)=="table" and type(breach.plan) or "missing",
        tick=type(breach)=="table" and type(breach.tick) or "missing"}))
end
local state,walk,shot,bomb
local A=ButtonAction
local moves={left=A.ACTION_LEFT,right=A.ACTION_RIGHT,up=A.ACTION_UP,down=A.ACTION_DOWN}
local shots={left=A.ACTION_SHOOTLEFT,right=A.ACTION_SHOOTRIGHT,up=A.ACTION_SHOOTUP,down=A.ACTION_SHOOTDOWN}
local outward={Vector(-1,0),Vector(0,-1),Vector(1,0),Vector(0,1)}
local doorRanks={[RoomType.ROOM_TREASURE]=1,[RoomType.ROOM_DEFAULT]=2,[RoomType.ROOM_BOSS]=3}

local function log(event,data)
    local level=game:GetLevel()
    data.v,data.event,data.tick="run-v1",event,state.tick
    data.combat_policy,data.run_id=state.policyId,state.runId
    data.navigation_revision,data.pickup_revision=state.navRevision,state.pickupRevision
    data.obstacle_policy=state.obstaclePolicy
    data.aim_revision=state.aimRevision
    data.lead_revision=state.leadRevision
    data.trap_revision=state.trapRevision
    data.clear_revision,data.reward_revision=state.clearRevision,state.rewardRevision
    data.loot_revision=state.lootRevision
    data.plate_exit_revision,data.combat_distance_revision=state.plateExit,state.combatDistance
    data.stage,data.stage_type,data.room_id=level:GetStage(),level:GetStageType(),level:GetCurrentRoomIndex()
    Isaac.DebugString("ISAAC_RUN "..json.encode(data))
end

local function health(player) return player:GetHearts()+player:GetSoulHearts() end

local function syncHealth(player)
    local current=health(player)
    if current<state.hp then
        state.hpLoss=state.hpLoss+state.hp-current
        log("damage",{hp_before=state.hp,hp_after=current,hp_loss=state.hpLoss})
    end
    state.hp=current
    return current
end

local function finish(outcome,reason)
    if state then
        local player=Isaac.GetPlayer(0)
        local hp=syncHealth(player)
        log("end",{motion_queries=state.predictor and state.predictor.queries, outcome=outcome,reason=reason,mode=state.mode,hp=hp,hp_loss=state.hpLoss,
            contact_overrides=state.contactOverrides,items=player:GetCollectibleCount(),
            room_type=game:GetRoom():GetType(),terminal_hp_positive=outcome=="death" and hp>0})
        local notify=state.notify
        if state.pair then state.pair.stop=nil end
        state,walk,shot=nil,nil,nil
        if notify then notify(outcome,reason) end
    end
end

local function onScreen(point)
    local p=Isaac.WorldToScreen(point)
    return p.X>=0 and p.Y>=0 and p.X<Isaac.GetScreenWidth() and p.Y<Isaac.GetScreenHeight()
end

local function visible(entity)
    return entity.Visible and entity.Color.A>0 and entity:GetSprite().Color.A>0
        and onScreen(entity.Position+entity.PositionOffset)
end

-- Queries for impassable cells stop at the viewport on large scrolling rooms.
local function observedRoom(room)
    return {
        GetGridWidth=function() return room:GetGridWidth() end,
        GetGridSize=function() return room:GetGridSize() end,
        GetGridPosition=function(_,i) return room:GetGridPosition(i) end,
        GetGridIndex=function(_,p) return room:GetGridIndex(p) end,
        GetGridCollisionAtPos=function(_,p) return room:GetGridCollisionAtPos(p) end,
        IsPositionInRoom=function(_,p,m) return onScreen(p) and room:IsPositionInRoom(p,m) end,
        CheckLine=function(_,a,b,...)
            if onScreen(a) and onScreen(b) then return room:CheckLine(a,b,...) end
            return false
        end,
        WallAim=state.aimRevision==wallAimId,
        IsVisiblePoint=function(_,p) return onScreen(p) end,
        RecordWallAim=function(_,enemy,direction)
            state.wallAimTicks=state.wallAimTicks+1
            if state.wallAimTicks==1 then
                log("wall_aim",{enemy=enemy.Type,variant=enemy.Variant,direction=direction})
            end
        end,
        ComparePoop=state.obstaclePolicy==selectiveRevision or state.obstaclePolicy==firstHitRevision,
        FirstHitPoop=state.obstaclePolicy==firstHitRevision,
        PlainPoopAt=state.obstaclePolicy and function(_,point)
            if not onScreen(point) then return end
            local index=room:GetGridIndex(point)
            if not onScreen(room:GetGridPosition(index)) then return end
            local grid=room:GetGridEntity(index)
            if grid and grid:GetType()==GridEntityType.GRID_POOP and grid:GetVariant()==0
                and grid.CollisionClass~=GridCollisionClass.COLLISION_NONE and grid:GetSprite().Color.A>0 then return index end
        end or nil,
    }
end

local function enter()
    if not state then return end
    local level,room=game:GetLevel(),game:GetRoom()
    local floor=tostring(level:GetStage())..":"..tostring(level:GetStageType())
    local id=level:GetCurrentRoomIndex()
    local pending=state.pending
    if floor~=state.floor then
        state.graph,state.floor,pending={},floor,nil
    end
    local fresh=not state.graph[id]
    local info=state.graph[id] or {doors={},links={},blocked={},positions={},covered={}}
    if fresh and (room:GetGridWidth()>15 or room:GetGridSize()>135) then
        info.needsSurvey=true
        info.survey={cells={},edges={}}
    end
    state.graph[id]=info
    if fresh then state.progress=state.tick end
    if pending and pending.from~=id then
        local previous=state.graph[pending.from]
        previous.links[pending.slot]=id
        -- Only a confirmed departure can create a return target.
        if pending.deferUntil then
            previous.deferUntil,previous.returnUsed=pending.deferUntil,true
        end
        local back,distance=nil,100
        for slot=0,7 do
            local door=room:GetDoor(slot)
            if door and onScreen(door.Position) then
                local d=(door.Position-Isaac.GetPlayer(0).Position):Length()
                if d<distance then back,distance=slot,d end
            end
        end
        if back then
            info.links[back],info.entrySlot=pending.from,back
            info.entryPosition=Isaac.GetPlayer(0).Position
        end
    end
    state.id,state.pending,state.focus,state.hpSeen=id,nil,nil,{}
    state.poopTarget=nil
    state.poopChoice,state.choiceCell=nil,nil
    state.skipped,state.covered,state.pedestals={},info.covered,{}
    state.navReason,state.exploreGoal,state.surveyCell=nil,nil,nil
    state.wallAimTicks=0
    state.motion={}
    state.trapRoute=nil
    state.hazardSince,state.rewardWait=nil,{}
    state.plateAttempts={}
    info.failedLoot=info.failedLoot or {}
    state.loot,state.lootFireTicks,state.firingLoot=nil,{},false
    state.returnRetries,state.fireTicks,state.fireTarget=0,0,nil
    state.plateWait,state.plateRoute,state.combatEvading=nil,nil,nil
    state.exitRetries,state.exitRetryAt,state.frontierRetries=0,info.deferUntil or 0,{}
    info.deferUntil=nil
    if info.breach then info.breach.task=nil end
    bomb=false
    walk,shot=nil,nil
    log("room",{room_type=room:GetType(),new_room=fresh})
end

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED,function(_,continued)
    finish("exit","new_game")
    local p=Isaac.GetPlayer(0)
    if continued or game:GetNumPlayers()~=1 or p:GetPlayerType()~=PlayerType.PLAYER_ISAAC
        or game.Difficulty~=Difficulty.DIFFICULTY_NORMAL or game.Challenge~=Challenge.CHALLENGE_NULL then return end
    local seeds=game:GetSeeds()
    local actualSeed=seeds:GetStartSeed() & 0xffffffff
    local selected,pair=setting,nil
    if setting=="driver" then
        pair=_G.IsaacAgentPair
        if type(pair)~="table" or type(pair.seed)~="number" or math.tointeger(pair.seed)==nil
            or (pair.seed & 0xffffffff)~=actualSeed or type(pair.run_id)~="string" or pair.run_id==""
            or type(pair.finish)~="function" then return end
        selected=pair.policy
    end
    if search and (game:GetLevel():GetStage()~=LevelStage.STAGE1_1 or (selected~="v2" and selected~="v3")) then return end
    if pair and (pair.lead_revision==learnedId or pair.compare_motion==true) and not validMotion(motionWeights) then
        Isaac.DebugString("ISAAC_RUN_MODULE "..json.encode({module="run_motion",ready=false,reason="invalid_weights"}))
        return
    end
    local revision=pair and pair.navigation_revision
    local obstaclePolicy=firstHitPoop and firstHitRevision or selectivePoop and selectiveRevision or (breakPoop and plainRevision or nil)
    if obstaclePolicy and pair and pair.obstacle_revision then
        local requested=pair.obstacle_revision
        if requested=="off" then obstaclePolicy=nil
        elseif requested==plainRevision or requested==selectiveRevision or requested==firstHitRevision then obstaclePolicy=requested
        else return end
    end
    local wantsBreach=revision==breachId or revision==brakeId or revision==exitRetryId or hasFrontierRetry(revision)
    if wantsBreach and not breachReady(revision) then
        Isaac.DebugString("ISAAC_RUN_MODULE "..json.encode({module="run_breach",ready=false,reason="arm_rejected",run_id=pair.run_id}))
        return
    end
    local policyId,choose=fight.id,nil
    if selected=="v2" then policyId,choose=search.aimId,search.chooseWithAim
    elseif selected=="v3" then policyId,choose=search.contactId,search.chooseWithContact end
    state={tick=0,progress=0,mode="start",nItems=p:GetCollectibleCount(),hp=health(p),
        hpLoss=0,contactOverrides=0,policyId=policyId,choose=choose,notify=pair and pair.finish,
        runId=pair and pair.run_id,pair=pair,obstaclePolicy=obstaclePolicy,
        aimRevision=pair and pair.aim_revision==wallAimId and wallAimId or nil,
        leadRevision=pair and (pair.lead_revision==leadId or pair.lead_revision==learnedId) and pair.lead_revision or nil,
        predictor=pair and pair.lead_revision==learnedId and {weights=motionWeights,queries=0} or nil,
        trapRevision=pair and pair.trap_revision==trapId and trapId or nil,
        clearRevision=pair and pair.clear_revision==clearId and clearId or nil,
        rewardRevision=pair and pair.reward_revision==rewardId and rewardId or nil,
        lootRevision=pair and pair.loot_revision==lootId and lootId or nil,
        plateExit=pair and pair.plate_exit_revision==plateExitId and plateExitId or nil,
        combatDistance=pair and pair.combat_distance_revision==combatId and selected=="v3" and combatId or nil,
        pickupRevision=pair and pair.pickup_revision==pickupId and pickupId or nil,
        navRevision=pair and pair.navigation_revision=="visible-frontier-v2" and "visible-frontier-v2" or "visible-plate-retry-v3"}
    if wantsBreach then state.navRevision,state.usesBreach=revision,true end
    if pair then
        local active=state
        pair.stop=function()
            if state==active then finish("wall_limit","1800_wall_seconds") end
        end
    end
    log("start",{seed=seeds:GetStartSeedString(),seed_number=actualSeed,starting_hp=state.hp,
        player_type=p:GetPlayerType(),difficulty=game.Difficulty})
    enter()
end)
mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM,enter)

local function focus(key,event,fields)
    if state.focus~=key then
        state.focus,state.focusSince=key,state.tick
        if event then log(event,fields) end
    end
    return state.tick-state.focusSince
end

local function concealed(pickup)
    local level=game:GetLevel()
    if (level:GetCurses() & LevelCurse.CURSE_OF_BLIND)~=0 then return true end
    if pickup.IsBlind then return pickup:IsBlind() end
    -- Vanilla's alternate treasure rooms may show a question mark without the curse.
    local stage=level:GetStageType()
    return game:GetRoom():GetType()==RoomType.ROOM_TREASURE and
        (stage==StageType.STAGETYPE_REPENTANCE or stage==StageType.STAGETYPE_REPENTANCE_B)
end

local function desirability(p,e)
    local pickup=e:ToPickup()
    if not pickup or pickup.Price~=0 then return end
    local v=pickup.Variant
    if v==PickupVariant.PICKUP_COLLECTIBLE then
        if (state.pickupRevision or state.rewardRevision) and concealed(pickup) then
            if pickup:GetSprite():GetAnimation()~="Empty" then return 1,true end
        elseif pickup.SubType>0 then return 1 end
        return
    end
    if v==PickupVariant.PICKUP_HEART then
        if pickup.SubType==HeartSubType.HEART_SOUL or pickup.SubType==HeartSubType.HEART_HALF_SOUL
            or pickup.SubType==HeartSubType.HEART_BLACK or p:GetHearts()<p:GetMaxHearts() then return 2 end
    end
    if v==PickupVariant.PICKUP_KEY or v==PickupVariant.PICKUP_BOMB or v==PickupVariant.PICKUP_COIN then return 3 end
end

local function avoidOtherPedestals(room,candidates,target)
    -- Block competing occupied cells only for this walking query. The engine owns collection.
    local blocked={}
    for _,other in ipairs(candidates) do
        if other.priority==1 and other~=target then blocked[room:GetGridIndex(other.entity.Position)]=true end
    end
    return setmetatable({GetGridCollisionAtPos=function(_,pos)
        if blocked[room:GetGridIndex(pos)] then return GridCollisionClass.COLLISION_SOLID end
        return room:GetGridCollisionAtPos(pos)
    end},{__index=room})
end

local function keepD6(p,id)
    if not id or p:GetActiveItem(0)~=CollectibleType.COLLECTIBLE_D6 then return false end
    local config=Isaac.GetItemConfig()
    local offer=config:GetCollectible(id)
    local current=config:GetCollectible(CollectibleType.COLLECTIBLE_D6)
    return offer and current and offer.Type==ItemType.ITEM_ACTIVE and offer.Quality<current.Quality
end

-- A fireplace can hurt Isaac on an otherwise traversable tile. Keep it out
-- of both path searches, including the fallback that ignores path weights.
local function litFire(e)
    -- CollisionDamage stays positive on the burnt base. The in-game sprite
    -- names its visible extinguishing animation "Dissapear" plus a suffix.
    if e.Variant==0 and e:GetSprite():GetAnimation():match("^Dissapear") then return false end
    return e.CollisionDamage>0
end

local function guardFloor(room,fires)
    if not next(fires) then return room end
    return setmetatable({GetGridCollisionAtPos=function(_,pos)
        if fires[room:GetGridIndex(pos)] then return GridCollisionClass.COLLISION_SOLID end
        return room:GetGridCollisionAtPos(pos)
    end},{__index=room})
end

local function abandonLoot(loot,reason)
    state.graph[state.id].failedLoot[loot.key]={offer=loot.offer,fire=loot.fire,reason=reason}
    state.skipped[loot.key]=true
    state.loot,state.firingLoot=nil,false
    log("pedestal_skip",{item_id=loot.id,grid=loot.grid,fire=loot.fire,reason=reason})
end

-- Use only current observations. A changed offer or a visibly cleared fire
-- invalidates the previous failure. Room graph lifetime is one floor.
local function guardLoot(room,p,key,id,target,fires)
    local failed=state.graph[state.id].failedLoot
    local old=failed[key]
    local offer=id or "unknown"
    if old then
        local gone=old.fire and onScreen(room:GetGridPosition(old.fire)) and not fires[old.fire]
        if old.offer==offer and not gone then
            state.skipped[key]=true
            log("pedestal_remember",{item_id=id,reason=old.reason,fire=old.fire})
            return false
        end
        failed[key]=nil
    end
    local loot={key=key,id=id,offer=offer,grid=room:GetGridIndex(target),tick=state.tick}
    state.loot=loot
    local pos=p.Position
    local delta=target-pos
    local nearest
    for cell,fire in pairs(fires) do
        local offset=fire.Position-pos
        local t=offset:Dot(delta)/math.max(1,delta:LengthSquared())
        local dist=offset:LengthSquared()
        if t>0 and t<=1 and (offset-delta*t):LengthSquared()<=32^2
            and (not nearest or dist<nearest) then
            loot.fire,nearest=cell,dist
        end
    end
    if not loot.fire then return false end
    local flame=fires[loot.fire]
    local ticks=state.lootFireTicks[key] or 0
    if flame.Variant~=0 or not p:HasWeaponType(WeaponType.WEAPON_TEARS) or ticks>=90 then
        abandonLoot(loot,ticks>=90 and "fire_timeout" or "unsupported_fire")
        return false
    end
    local d=flame.Position-pos
    local horizontal=math.abs(d.X)>math.abs(d.Y)
    local along=math.max(math.abs(d.X),math.abs(d.Y))
    local across=math.min(math.abs(d.X),math.abs(d.Y))
    local reach=math.max(40,p.TearRange-20)
    if across<=10 and along<=reach then
        shot=nav.axis(pos,flame.Position)
        state.mode="pedestal_fire"
        if ticks==0 or not state.firingLoot then
            log("pedestal_fire",{item_id=id,grid=loot.grid,fire=loot.fire,direction=shot})
        end
        state.firingLoot=true
    else
        -- Align on the near side. Never aim a walking command at a lit tile.
        local point=horizontal and Vector(pos.X,flame.Position.Y) or Vector(flame.Position.X,pos.Y)
        if along>reach then point=flame.Position-d*(math.min(reach,100)/along) end
        local step,ok=nav.path(room,pos,point)
        if not ok or not step then
            abandonLoot(loot,"fire_alignment")
            return false
        end
        walk,state.mode,state.firingLoot=step,"pedestal_align",false
    end
    state.lootFireTicks[key]=ticks+1
    return true
end

local function collect(room,p,candidates,fires)
    local count,ranked,hasBeam,hasOrb=0,state.pickupRevision~=nil,false,false
    if state.pickupRevision then
        for _,c in ipairs(candidates) do
            if c.priority==1 then
                count=count+1
                local id
                if not c.hidden then id=c.entity.SubType end
                c.id=id
                local item=id and Isaac.GetItemConfig():GetCollectible(id)
                c.key="pedestal:"..room:GetGridIndex(c.entity.Position)
                c.quality=item and item.Quality
                if not c.quality or item.Type==ItemType.ITEM_ACTIVE then ranked=false end
                hasBeam,hasOrb=hasBeam or id==397,hasOrb or id==675
            end
        end
    end
    local beamTie=ranked and hasBeam and hasOrb and p:GetCollectibleCount()<=1
    table.sort(candidates,function(a,b)
        if a.priority~=b.priority then return a.priority<b.priority end
        if a.priority==1 and state.pickupRevision then
            if ranked and a.quality~=b.quality then return a.quality>b.quality end
            if beamTie and (a.id==397)~=(b.id==397) then return a.id==397 end
            if ranked and (state.focus==a.key)~=(state.focus==b.key) then return state.focus==a.key end
        end
        if a.distance==b.distance and state.pickupRevision then return a.entity.Index<b.entity.Index end
        return a.distance<b.distance
    end)
    for index,candidate in ipairs(candidates) do
        local e=candidate.entity
        -- One choice per pedestal per visit prevents swapping active items forever.
        local pedestal=e.Variant==PickupVariant.PICKUP_COLLECTIBLE
        local key=pedestal and ("pedestal:"..room:GetGridIndex(e.Position)) or ("pickup:"..e.Index)
        local id
        if candidate.hidden or (state.pickupRevision and pedestal) then id=candidate.id
        else id=e.SubType end
        if pedestal and state.pedestals[key] and
            (state.pedestals[key]~=(id or "unknown") or (candidate.hidden and e:ToPickup().Touched)) then
            state.skipped[key]=true
        end
        if pedestal and state.rewardRevision and not state.skipped[key] and keepD6(p,id) then
            state.skipped[key]=true
            log("pedestal_skip",{item_id=id,reason="keep_d6_lower_quality_active"})
        end
        if pedestal and state.lootRevision and not state.skipped[key] then
            if guardLoot(room,p,key,id,e.Position,fires) then return true end
            if state.firingLoot then log("pedestal_resume",{item_id=id,reason="fire_no_longer_blocking"}) end
            state.firingLoot=false
        end
        if not state.skipped[key] then
            local route=room
            if ranked and count>1 and pedestal then route=avoidOtherPedestals(room,candidates,candidate) end
            local step,reachable=nav.path(route,p.Position,e.Position)
            if pedestal and state.rewardRevision and not reachable then
                local since=state.rewardWait[key]
                if not since then
                    state.rewardWait[key]=state.tick
                    since=state.tick
                    log("pedestal_retry",{item_id=id,reason="path_rejected"})
                end
                step,reachable=nav.visibleFloorPath(route,p.Position,e.Position,p.Size)
                if not reachable and state.tick-since<15 then
                    state.mode="pedestal_wait"
                    return true
                end
            end
            if reachable then
                local reason
                if state.pickupRevision and pedestal then
                    if index>1 then reason="reachable_fallback"
                    elseif ranked and count>1 then
                        if candidate.quality~=candidates[2].quality then reason="visible_quality"
                        elseif beamTie and candidate.id==397 then reason="starting_build_tie"
                        else reason="distance_or_current_target" end
                    else reason="distance_or_current_target" end
                end
                local age=focus(key,pedestal and "pedestal" or nil,{item_id=id,quality=candidate.quality,
                    choice_reason=reason,grid=state.pickupRevision and pedestal and room:GetGridIndex(e.Position) or nil})
                if age<180 then
                    state.mode=pedestal and "pedestal" or "pickup"
                    if pedestal then state.pedestals[key]=id or "unknown" end
                    walk=step
                    return true
                end
            end
            if pedestal and state.lootRevision then
                abandonLoot(state.loot,reachable and "approach_timeout" or "no_visible_path")
            elseif pedestal and state.rewardRevision then
                log("pedestal_skip",{item_id=id,reason=reachable and "approach_timeout" or "no_visible_path"})
            end
            state.skipped[key]=true
        end
    end
    return false
end

local function useTrap(room,observed,p)
    if room:GetType()~=RoomType.ROOM_BOSS then return false end
    for i=0,room:GetGridSize()-1 do
        local pos=room:GetGridPosition(i)
        if onScreen(pos) then
            local grid=room:GetGridEntity(i)
            if grid and grid:GetType()==GridEntityType.GRID_TRAPDOOR then
                local step,reachable=nav.path(observed,p.Position,pos)
                if reachable then
                    if state.trapRevision then
                        local started
                        step,state.trapRoute,started=nav.trapStep(observed,p.Position,pos,p.Size,state.tick,state.trapRoute,step)
                        if started then log("trap_detour",started) end
                    end
                    state.mode,walk="trapdoor",step
                    focus("trap:"..i)
                    return true
                end
            end
        end
    end
    return false
end

local function seeDoors(room,p)
    local info=state.graph[state.id]
    for slot=0,7 do
        local d=room:GetDoor(slot)
        if d and onScreen(d.Position) then
            local rank=doorRanks[d.TargetRoomType]
            info.positions[slot]={pos=d.Position,type=d.TargetRoomType}
            if rank and (d:IsOpen() or (not room:IsClear() and not d:IsLocked()) or
                (d.TargetRoomType==RoomType.ROOM_TREASURE and d:IsLocked() and p:GetNumKeys()>0)) then
                info.doors[slot]=rank
            else info.doors[slot]=nil end
        end
    end
end

-- Reconsider only currently visible, unvisited exits after normal routing runs out.
local function openFrontier(room,info,slot)
    if not info.doors[slot] or info.links[slot] then return false end
    local door=room:GetDoor(slot)
    return door and onScreen(door.Position) and door:IsOpen() and not door:IsLocked()
end

local function retryFrontier(room,info)
    local best
    for slot=0,7 do
        if info.blocked[slot] and (state.frontierRetries[slot] or 0)<2 and openFrontier(room,info,slot)
            and (not best or info.doors[slot]<info.doors[best]) then best=slot end
    end
    return best
end

-- A switch can retract spikes before CheckLine updates its path weights.
-- Keep the existing door ranking, including affordable treasure doors.
local function plateExit(room,slot,p)
    if not state.plateExit or not room:IsClear() or room:GetType()~=RoomType.ROOM_DEFAULT
        or room:GetGridWidth()>15 or room:GetGridSize()>135 then return end
    local door=room:GetDoor(slot)
    if not door or not onScreen(door.Position) then return end
    local affordable=door.TargetRoomType==RoomType.ROOM_TREASURE and door:IsLocked() and p:GetNumKeys()>0
    if not affordable and (not door:IsOpen() or door:IsLocked()) then return end
    local pressed,waiting=false,false
    local width=room:GetGridWidth()
    for i=width,room:GetGridSize()-width-1 do
        local center=room:GetGridPosition(i)
        if i%width~=0 and i%width~=width-1 and room:IsPositionInRoom(center,0) then
            if not onScreen(center) then return end
            local grid=room:GetGridEntity(i)
            if grid then
                local kind=grid:GetType()
                if kind==GridEntityType.GRID_PRESSURE_PLATE and grid:GetVariant()==0 and grid.State==3 then
                    pressed=true
                elseif kind==GridEntityType.GRID_SPIKES or kind==GridEntityType.GRID_SPIKES_ONOFF then
                    -- State 1 is the observed retracted frame. Check again on each update.
                    if grid.State~=1 then waiting=true end
                end
            end
        end
    end
    if pressed then return waiting and "wait" or "ready" end
end

local function traverse(room,observed,p,openOnly)
    local info=state.graph[state.id]
    local slot,reason,deferred=nav.frontier(state.graph,state.id)
    local retryNormal=hasFrontierRetry(state.navRevision) and not openOnly and room:GetType()==RoomType.ROOM_DEFAULT
    if retryNormal and reason=="known_frontiers_exhausted" then
        if state.tick>=state.exitRetryAt then slot=retryFrontier(room,info) end
        if slot then
            reason="open_unvisited_exit"
            state.frontierRetries[slot]=(state.frontierRetries[slot] or 0)+1
            state.focus=nil
            info.blocked[slot]=nil
            log("door_retry",{slot=slot,attempt=state.frontierRetries[slot],reason=reason})
        elseif state.plateExit and state.tick>=state.exitRetryAt and state.returnRetries<2
            and info.entrySlot and info.links[info.entrySlot] and info.blocked[info.entrySlot] then
            -- A path from the last combat position can fail. Re-evaluate the graph
            -- from the new position, without inventing an unvisited destination.
            local back=room:GetDoor(info.entrySlot)
            if back and onScreen(back.Position) and back:IsOpen() and not back:IsLocked() then
                info.blocked[info.entrySlot]=nil
                local via=nav.frontier(state.graph,state.id)
                if via==info.entrySlot then
                    slot,reason=via,"open_return_path"
                    state.returnRetries=state.returnRetries+1
                    state.focus=nil
                    log("door_retry",{slot=slot,attempt=state.returnRetries,reason=reason})
                else
                    info.blocked[info.entrySlot]=true
                end
            end
        end
    end
    if not slot and deferred and not openOnly then
        slot,reason=deferred,"return_to_blocked_frontier"
    end
    if slot==nil and room:GetType()==RoomType.ROOM_TREASURE then slot,reason=info.entrySlot,"treasure_return" end
    if openOnly then
        local proposed=slot and room:GetDoor(slot)
        if not proposed or not onScreen(proposed.Position) or not proposed:IsOpen() then
            slot=nil
            -- Prefer unwalked open doors in an uncleared room; a known exit can also release Isaac.
            for candidate=0,7 do
                local door=room:GetDoor(candidate)
                if door and onScreen(door.Position) and door:IsOpen() and info.doors[candidate] and not info.blocked[candidate] then
                    if slot==nil or not info.links[candidate] then slot=candidate end
                    if not info.links[candidate] then break end
                end
            end
        end
        reason="open_exit_no_visible_target"
    end
    state.navReason=reason
    local dest=slot and info.positions[slot]
    if not dest then return false end
    local door=(state.navRevision==exitRetryId or hasFrontierRetry(state.navRevision))
        and room:IsClear() and room:GetType()==RoomType.ROOM_TREASURE
        and slot==info.entrySlot and room:GetDoor(slot)
    local canRecover=door and onScreen(door.Position) and door:IsOpen()
    if info.blocked[slot] then
        if not canRecover or state.exitRetries>=2 or state.tick<state.exitRetryAt then return false end
        state.exitRetries=state.exitRetries+1
        state.focus=nil
        info.blocked[slot]=nil
        log("door_retry",{slot=slot,attempt=state.exitRetries,reason="open_treasure_entry"})
    end
    local facing=outward[slot%4+1]
    local inside=dest.pos-facing*40
    local age=focus("door:"..slot,"door",{slot=slot,target_type=dest.type,reason=reason,remembered=not onScreen(dest.pos)})
    if age>330 then
        info.blocked[slot]=true
        state.pending=nil
        if state.plateExit then log("door_blocked",{slot=slot,reason="timeout"}) end
        state.navReason="door_timeout"
        state.exitRetryAt=state.tick+45
        return false
    end
    local delta=p.Position-inside
    local offset=delta:Dot(facing)
    local across=math.abs(delta.X*facing.Y-delta.Y*facing.X)
    if offset>=-12 and across<10 then
        walk=nav.axis(p.Position,p.Position+facing*40)
        state.pending={from=state.id,slot=slot}
        if state.navRevision==revisitId and retryNormal and not info.returnUsed and retryFrontier(room,info) then
            state.pending.deferUntil=state.exitRetryAt
        end
    else
        local step,reachable=nav.path(observed,p.Position,inside)
        local retryFloor=retryNormal and state.frontierRetries[slot] and openFrontier(room,info,slot)
        local status
        if not reachable and not openOnly then status=plateExit(room,slot,p) end
        if not reachable and not status and (retryFloor or (canRecover and state.exitRetries>0)) then
            local visibleRoom=observedRoom(room)
            step,reachable=nav.visibleFloorPath(visibleRoom,p.Position,inside,p.Size)
            if not reachable and canRecover and info.entryPosition and (info.entryPosition-p.Position):Length()>8 then
                step,reachable=nav.visibleFloorPath(visibleRoom,p.Position,info.entryPosition,p.Size)
            end
        end
        if status then
            if not state.plateWait then
                state.plateWait=state.tick
                log("plate_floor",{slot=slot,status=status})
            end
            local elapsed=state.tick-state.plateWait
            if elapsed<10 or (status=="wait" and elapsed<30) then
                state.mode,state.navReason="plate_wait","spikes_retracting"
                return true
            elseif status=="ready" then
                step,reachable=nav.visibleFloorPath(observedRoom(room),p.Position,inside,p.Size)
                if reachable and state.plateRoute~=slot then
                    state.plateRoute=slot
                    log("plate_exit",{slot=slot,walk=step or "stay"})
                end
            end
        end
        if not reachable then
            if state.plateExit then log("door_blocked",{slot=slot,reason="path"}) end
            info.blocked[slot]=true
            state.navReason="door_path_blocked"
            state.exitRetryAt=state.tick+45
            return false
        end
        walk=step
    end
    state.mode="door"
    return true
end

local function pressurePlates(room)
    local plates={}
    for i=0,room:GetGridSize()-1 do
        if onScreen(room:GetGridPosition(i)) then
            local grid=room:GetGridEntity(i)
            if grid and grid:GetType()==GridEntityType.GRID_PRESSURE_PLATE then
                plates[#plates+1]={index=i,variant=grid:GetVariant(),state=grid.State}
            end
        end
    end
    return plates
end

local function plateGeometry(room,p,index)
    local cells,edges,features={},{},{}
    local w,n=room:GetGridWidth(),room:GetGridSize()
    for i=0,n-1 do
        local pos=room:GetGridPosition(i)
        if onScreen(pos) and room:IsPositionInRoom(pos,0) then
            cells[i+1]=string.format("%x",room:GetGridCollisionAtPos(pos))
            local mask=0
            for k,j in ipairs({i-1,i+1,i-w,i+w}) do
                if j>=0 and j<n and math.abs(i%w-j%w)<=1 then
                    local b=room:GetGridPosition(j)
                    if onScreen(b) and room:IsPositionInRoom(b,0) and room:CheckLine(pos,b,0,0,false,false) then
                        mask=mask | (1<<(k-1))
                    end
                end
            end
            edges[i+1]=string.format("%x",mask)
            local g=room:GetGridEntity(i)
            if g then features[#features+1]=string.format("%d:%d:%d:%d",i,g:GetType(),g:GetVariant(),g.State) end
        else cells[i+1],edges[i+1]=".","." end
    end
    log("plate_geometry",{origin=room:GetGridIndex(p.Position),target=index,width=w,
        collision_cells=table.concat(cells),ground_edges=table.concat(edges),features=table.concat(features,",")})
end

-- A compulsory switch is recognized only in a single-screen room with every exit observed closed.
local function closedExits(room)
    if room:GetGridWidth()>15 or room:GetGridSize()>135 then return false end
    local found=false
    for slot=0,7 do
        local door=room:GetDoor(slot)
        if door then
            if not onScreen(door.Position) or door:IsOpen() then return false end
            found=true
        end
    end
    return found
end

local function breachContext(room,observed,p,liveBomb)
    local info=state.graph[state.id]
    info.breach=info.breach or {}
    local function kind(i)
        if not onScreen(room:GetGridPosition(i)) then return end
        local grid=room:GetGridEntity(i)
        return grid and grid:GetType()
    end
    function observed:PlainRock(i)
        return kind(i)==GridEntityType.GRID_ROCK and
            self:GetGridCollisionAtPos(self:GetGridPosition(i))~=GridCollisionClass.COLLISION_NONE
    end
    function observed:HazardAt(i)
        local t=kind(i)
        return t and (t==GridEntityType.GRID_SPIKES or t==GridEntityType.GRID_SPIKES_ONOFF or t==GridEntityType.GRID_SPIDERWEB)
    end
    function observed:BlastFeature(i)
        local t=kind(i)
        return t and (t==GridEntityType.GRID_TNT or t==GridEntityType.GRID_ROCK_BOMB or t==GridEntityType.GRID_ROCK_SPIDER)
    end
    return {session=info.breach,room=observed,player=p,hp=state.hp,nav=nav,tick=state.tick,liveBomb=liveBomb,note=log,brake=state.navRevision==brakeId}
end

local function handleBreach(ctx)
    local active,direction,deploy,reason=breach.tick(ctx)
    if active then state.mode,state.navReason,walk,bomb="plate",reason,direction,deploy end
    return active
end

local function pressPlate(room,observed,p,plates,ctx)
    for _,plate in ipairs(plates) do
        local key="plate:"..plate.index
        if plate.variant==0 and plate.state==0 then
            local target=room:GetGridPosition(plate.index)
            if state.navRevision=="visible-frontier-v2" then
                if not state.skipped[key] then
                    local step,ok=nav.path(observed,p.Position,target)
                    if ok and focus(key,"plate",{index=plate.index,variant=plate.variant,state=plate.state})<240 then
                        state.mode,state.navReason,walk="plate","visible_unpressed_floor_switch",step
                        return true
                    end
                    state.skipped[key]=true
                end
            else
                local origin=room:GetGridIndex(p.Position)
                local attempt=state.plateAttempts[key]
                if nav.retryPlate(attempt,origin,state.tick) or (ctx and ctx.session.task) then
                    local step,ok,method=nav.platePath(observed,p.Position,target,p.Size)
                    attempt=attempt or {}
                    state.plateAttempts[key]=attempt
                    if method~="engine_path" and not attempt.snapshot then
                        plateGeometry(room,p,plate.index)
                        attempt.snapshot=true
                    end
                    if ok then
                        -- Keep recomputing the next walking command while the destination is reachable.
                        attempt.tick,attempt.origin=state.tick-15,origin
                        focus(key,"plate",{index=plate.index,variant=plate.variant,state=plate.state,method=method})
                        state.mode,state.navReason,walk="plate",method,step
                        return true
                    end
                    attempt.tick,attempt.origin=state.tick,origin
                    if ctx and closedExits(room) then
                        ctx.target=target
                        if handleBreach(ctx) then return true end
                    end
                end
            end
        end
    end
    return false
end

-- After a failed return, an ordinary fireplace may close the only gap.
-- Only interact with a nearby, aligned flame between Isaac and the visible exit.
local function clearReturnFire(room,p,info)
    local slot=info.entrySlot
    if not state.plateExit or not slot or not info.blocked[slot] or not info.links[slot]
        or room:GetType()~=RoomType.ROOM_DEFAULT or not p:HasWeaponType(WeaponType.WEAPON_TEARS) then return end
    local door=room:GetDoor(slot)
    if not door or not onScreen(door.Position) or not door:IsOpen() or door:IsLocked() then return end
    local distance=(p.Position-door.Position):LengthSquared()
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        if e.Type==EntityType.ENTITY_FIREPLACE and e.Variant==0 and visible(e) and e.HitPoints>0
            and (e.Position-door.Position):LengthSquared()<distance then
            local dx,dy=math.abs(e.Position.X-p.Position.X),math.abs(e.Position.Y-p.Position.Y)
            if math.min(dx,dy)<=12 and math.max(dx,dy)<=80 and math.max(dx,dy)>=18 then
                if state.fireTicks>=60 then return end
                walk,shot,state.mode=nil,nav.axis(p.Position,e.Position),"return_fire"
                if not state.fireTarget then
                    log("return_fire",{slot=slot,direction=shot})
                end
                state.fireTarget,state.fireTicks=e.Index,state.fireTicks+1
                return
            end
        end
    end
    if state.fireTarget then
        state.fireTarget=nil
        -- Recheck the physical path once after the obstruction changes.
        info.blocked[slot],state.focus=nil,nil
        log("return_recheck",{slot=slot})
    end
end

-- In scrolling rooms walk to visible unvisited cells to bring more into view.
local function explore(room,p)
    local current=room:GetGridIndex(p.Position)
    state.covered[current]=true
    local candidates={}
    for i=0,room:GetGridSize()-1 do
        local pos=room:GetGridPosition(i)
        if not state.covered[i] and room:IsPositionInRoom(pos,9)
            and room:GetGridCollisionAtPos(pos)==GridCollisionClass.COLLISION_NONE then
            candidates[#candidates+1]={i=i,pos=pos,d=(p.Position-pos):LengthSquared()}
        end
    end
    table.sort(candidates,function(a,b) return a.d<b.d end)
    local selected=false
    for _,c in ipairs(candidates) do
        local step,ok=nav.path(room,p.Position,c.pos)
        if ok and step then
            if state.exploreGoal~=c.i then
                state.exploreGoal,state.exploreSince,state.exploreDistance=c.i,state.tick,c.d
            elseif c.d+16<state.exploreDistance then
                state.exploreSince,state.exploreDistance=state.tick,c.d
            end
            if state.tick-state.exploreSince<90 then walk,selected=step,true; break end
            state.covered[c.i]=true
        end
    end
    if not selected then state.graph[state.id].needsSurvey=false end
    state.mode="explore"
end

mod:AddCallback(ModCallbacks.MC_POST_UPDATE,function()
    if not state then return end
    state.tick=state.tick+1
    local p,room=Isaac.GetPlayer(0),game:GetRoom()
    if state.killed or p:IsDead() then finish("death",state.killed and "player_killed" or "player_dead"); return end
    local before=state.hp
    local hp,n=syncHealth(p),p:GetCollectibleCount()
    if state.loot and hp<before and n==state.nItems then abandonLoot(state.loot,"damage_during_approach") end
    state.loot=nil
    if n~=state.nItems then
        state.progress=state.tick
        if state.focus and state.focus:match("^pedestal:") then state.skipped[state.focus]=true end
    end
    state.nItems=n
    walk,shot,bomb=nil,nil,false
    local liveBomb=false
    local hazards,threats,fires={},{},{}
    local targets,projectiles,pickups={},{},{}
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        if visible(e) then
            if state.lootRevision and e.Type==EntityType.ENTITY_FIREPLACE and litFire(e) then
                fires[room:GetGridIndex(e.Position)]=e
            end
            if e:IsActiveEnemy(false) and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
                targets[#targets+1]=e
                if state.combatDistance and e.Type==EntityType.ENTITY_TICKING_SPIDER then threats[#threats+1]=e end
                local previous=state.hpSeen[e.Index]
                if previous and e.HitPoints<previous then state.progress=state.tick end
                state.hpSeen[e.Index]=e.HitPoints
            elseif e.Type==EntityType.ENTITY_PROJECTILE and not e:ToProjectile():HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
                projectiles[#projectiles+1]=e
            elseif e.Type==EntityType.ENTITY_BOMB and (state.usesBreach or state.clearRevision or state.combatDistance) then
                liveBomb=true
                if state.combatDistance then threats[#threats+1]=e end
                if state.clearRevision then hazards[#hazards+1]=e end
            elseif e.Type==EntityType.ENTITY_PICKUP then
                local rank,hidden=desirability(p,e)
                if rank then pickups[#pickups+1]={priority=rank,hidden=hidden,distance=(e.Position-p.Position):LengthSquared(),entity=e} end
            end
        end
    end
    if state.pair and state.pair.record_motion==true and #targets>0 and p.ShotSpeed==1
        and p:HasWeaponType(WeaponType.WEAPON_TEARS) then
        local visibleTargets={}
        for _,enemy in ipairs(targets) do
            visibleTargets[#visibleTargets+1]={id=enemy.Index,npc=enemy.Type,variant=enemy.Variant,
                x=enemy.Position.X,y=enemy.Position.Y,vx=enemy.Velocity.X,vy=enemy.Velocity.Y}
        end
        local level=game:GetLevel()
        Isaac.DebugString("ISAAC_MOTION "..json.encode({event="motion",tick=state.tick,
            numeric_seed=state.pair.seed & 0xffffffff,stage=level:GetStage(),room=level:GetCurrentRoomIndex(),
            x=p.Position.X,y=p.Position.Y,targets=visibleTargets}))
    end
    local observed=observedRoom(room)
    local info=state.graph[state.id]
    local travel=observed
    if info.survey then
        local cell=room:GetGridIndex(p.Position)
        if cell~=state.surveyCell or state.tick%30==0 then
            nav.observe(room,onScreen,info.survey)
            state.surveyCell=cell
        end
        travel=nav.remembered(room,onScreen,info.survey)
    end
    seeDoors(room,p)
    local ctx=state.usesBreach and breachContext(room,observed,p,liveBomb) or nil
    if ctx and ctx.session.spent and not ctx.session.plateObserved then
        local index=ctx.session.plate
        if onScreen(room:GetGridPosition(index)) then
            local grid=room:GetGridEntity(index)
            if grid and grid:GetType()==GridEntityType.GRID_PRESSURE_PLATE and grid.State~=0 then
                ctx.session.plateObserved=true
                log("plate_breach_switch",{plate=index,plate_state=grid.State,clear=room:IsClear(),hp=hp})
            end
        end
    end
    local plates
    if #hazards==0 then state.hazardSince=nil end
    if (not room:IsClear() and #targets>0) or #projectiles>0 then
        local rejected,queries,changed,aimChanged,contactChanged,poopCell,decision
        walk,shot,state.mode,rejected,queries,changed,aimChanged,contactChanged,poopCell,decision=
            fight.decide(observed,p,targets,projectiles,nil,state.choose)
        if decision then
            if decision.choice~=state.poopChoice or decision.cell~=state.choiceCell then log("poop_decision",decision) end
            state.poopChoice,state.choiceCell=decision.choice,decision.cell
        else
            state.poopChoice,state.choiceCell=nil,nil
        end
        if poopCell and poopCell~=state.poopTarget then log("poop_aim",{cell=poopCell,direction=shot}) end
        state.poopTarget=poopCell
        if contactChanged then state.contactOverrides=state.contactOverrides+1 end
        if not walk and not shot and #projectiles==0 and state.mode~="dodge" then explore(observed,p) end
        local evading=false
        if #threats>0 then
            local move,changed=search.keepDistance(observed,p,targets,projectiles,threats,walk,fight.clearShot)
            if changed then
                if not state.combatEvading then
                    log("combat_evade",{count=#threats,previous=walk or "stay",walk=move or "stay"})
                end
                walk,state.mode,evading=move,"combat_evade",true
            end
        end
        state.combatEvading=evading
        if state.leadRevision and p:HasWeaponType(WeaponType.WEAPON_TEARS) then
            local lead
            if state.pair and state.pair.compare_motion==true then
                state.shadow=state.shadow or {weights=motionWeights,queries=0}
                local model=state.predictor or state.shadow
                local before=model.queries
                local history,base=fight.lead(observed,p,targets,state.motion,state.tick,shot)
                if model.weights.context then
                    model.scene={bullets=projectiles,hazards=hazards,fires=fires,items=pickups,
                        walk=walk,mode=state.mode,log=log,frame=game:GetFrameCount()}
                end
                local _,trained=fight.lead(observed,p,targets,state.motion,state.tick,shot,model)
                model.scene=nil
                state.motion=history
                if state.predictor then lead=trained else lead=base end
                if model.queries>before or base or trained then
                    log("shadow",{queries=model.queries-before,control=base and base.direction or "-",
                        first=trained and trained.direction or "-"})
                end
            else
                state.motion,lead=fight.lead(observed,p,targets,state.motion,state.tick,shot,state.predictor)
            end
            if lead then
                shot=lead.direction
                log("lead_aim",lead)
            end
        end
    elseif ctx and ctx.session.task and ctx.session.task.phase=="retreat" and handleBreach(ctx) then
        -- Keep retreating even when the rock disappears before the bomb entity is gone.
    elseif room:IsClear() and #hazards>0 and (not state.hazardSince or state.tick-state.hazardSince<90) then
        walk=nav.clearRoomStep(observed,p.Position,p.Size,hazards)
        state.mode=walk and "clear_evade" or "clear_wait"
        if not state.hazardSince then
            state.hazardSince=state.tick
            log("clear_hazard",{count=#hazards,walk=walk or "stay"})
        end
    elseif not room:IsClear() then
        plates=pressurePlates(room)
        if not pressPlate(room,observed,p,plates,ctx) and not traverse(room,travel,p,true) then explore(travel,p) end
    else
        local safe=guardFloor(observed,fires)
        local safeTravel=guardFloor(travel,fires)
        if not collect(safe,p,pickups,fires) and not useTrap(room,safe,p) and not traverse(room,safeTravel,p) then
            explore(safeTravel,p)
            clearReturnFire(room,p,info)
        end
    end
    if state.tick%150==0 then
        local doors={}
        for slot=0,7 do
            local d=room:GetDoor(slot)
            if d and onScreen(d.Position) then
                doors[#doors+1]={slot=slot,type=d.TargetRoomType,open=d:IsOpen(),locked=d:IsLocked(),
                    visited=info.links[slot]~=nil,blocked=info.blocked[slot] or false}
            end
        end
        plates=plates or pressurePlates(room)
        log("progress",{mode=state.mode,x=p.Position.X,y=p.Position.Y,enemies=#targets,
            clear=room:IsClear(),wall_aim_ticks=state.aimRevision and state.wallAimTicks or nil,nav_reason=state.navReason,walk=walk or "stay",cell=room:GetGridIndex(p.Position),
            visible_doors=#doors>0 and doors or json.EMPTY_ARRAY,plates=#plates>0 and plates or json.EMPTY_ARRAY,
            hp=hp,keys=p:GetNumKeys(),bombs=p:GetNumBombs(),coins=p:GetNumCoins(),items=n,
            idle_ticks=state.tick-state.progress,hp_loss=state.hpLoss,contact_overrides=state.contactOverrides})
    end
    if state.tick-state.progress>=5400 then finish("stalled","5400_ticks_without_new_room_damage_kill_or_item") end
end)

mod:AddCallback(ModCallbacks.MC_POST_NPC_DEATH,function(_,npc)
    if not state then return end
    if visible(npc) then state.progress=state.tick end
    if npc.Type~=EntityType.ENTITY_MOM or npc.Variant~=0 then return end
    local level=game:GetLevel()
    local xl=(level:GetCurses() & LevelCurse.CURSE_OF_LABYRINTH)~=0
    if (level:GetStage()==LevelStage.STAGE3_2 or level:GetStage()==LevelStage.STAGE3_1 and xl)
        and level:GetStageType()<=StageType.STAGETYPE_AFTERBIRTH and not level:IsAscent()
        and game:GetRoom():GetType()==RoomType.ROOM_BOSS then finish("mom","boss_death") end
end)
mod:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL,function()
    -- Let the engine finish the lethal hit before sampling the final health balance.
    if state then state.killed=true end
end,EntityType.ENTITY_PLAYER)
mod:AddCallback(ModCallbacks.MC_POST_GAME_END,function(_,died) finish(died and "death" or "other_ending","game_end") end)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT,function() finish("exit","game_exit") end)
mod:AddCallback(ModCallbacks.MC_INPUT_ACTION,function(_,entity,hook,action)
    if not state or not entity or not entity:ToPlayer() then return end
    local chosen
    if state.usesBreach and action==A.ACTION_BOMB then chosen=bomb==true
    elseif action>=0 and action<=7 then chosen=action==moves[walk] or action==shots[shot]
    else return end
    if hook==InputHook.GET_ACTION_VALUE then return chosen and 1.0 or 0.0 end
    return chosen
end)
