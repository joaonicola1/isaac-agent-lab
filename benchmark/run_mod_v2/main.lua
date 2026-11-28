local mod = RegisterMod("Isaac Agent Natural Run v2",1)
local game,json = Game(),require("json")
local fight,nav=include("run_firelane"),include("run_nav")
local loot=include("run_chests")
local state,walk,shot,bomb
local A=ButtonAction
local moves={left=A.ACTION_LEFT,right=A.ACTION_RIGHT,up=A.ACTION_UP,down=A.ACTION_DOWN}
local shots={left=A.ACTION_SHOOTLEFT,right=A.ACTION_SHOOTRIGHT,up=A.ACTION_SHOOTUP,down=A.ACTION_SHOOTDOWN}
local outward={Vector(-1,0),Vector(0,-1),Vector(1,0),Vector(0,1)}
local doorRanks={[RoomType.ROOM_TREASURE]=1,[RoomType.ROOM_DEFAULT]=2,[RoomType.ROOM_BOSS]=3}

local function log(event,data)
    local level=game:GetLevel()
    data.v,data.event,data.tick="run-v2-chests",event,state.tick
    data.loot_revision=loot.revision
    data.stage,data.stage_type,data.room_id=level:GetStage(),level:GetStageType(),level:GetCurrentRoomIndex()
    Isaac.DebugString("ISAAC_RUN "..json.encode(data))
end

local function finish(outcome,reason)
    if state then
        log("end",{outcome=outcome,reason=reason,mode=state.mode})
        state,walk,shot,bomb=nil,nil,nil,nil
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
        CheckLine=function(_,a,b,...) return onScreen(a) and onScreen(b) and room:CheckLine(a,b,...) end,
        PlainRock=function(_,i)
            if not onScreen(room:GetGridPosition(i)) then return false end
            local g=room:GetGridEntity(i)
            return g and g:GetType()==GridEntityType.GRID_ROCK and g.CollisionClass~=GridCollisionClass.COLLISION_NONE
        end,
        HazardAt=function(_,i)
            local g=room:GetGridEntity(i)
            if not g then return false end
            local t=g:GetType()
            return t==GridEntityType.GRID_SPIKES or t==GridEntityType.GRID_SPIKES_ONOFF or t==GridEntityType.GRID_SPIDERWEB
        end,
        BlastUnsafe=function(_,p)
            for i=0,room:GetGridSize()-1 do
                local where=room:GetGridPosition(i)
                if onScreen(where) and (where-p):LengthSquared()<=120*120 then
                    local g=room:GetGridEntity(i)
                    if g then
                        local t=g:GetType()
                        if t==GridEntityType.GRID_TNT or t==GridEntityType.GRID_ROCK_BOMB
                            or t==GridEntityType.GRID_ROCK_SPIDER then return true end
                    end
                end
            end
            return false
        end,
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
    local info=state.graph[id] or {doors={},links={},blocked={}}
    state.graph[id]=info
    if fresh then state.progress=state.tick end
    if pending and pending.from~=id then
        state.graph[pending.from].links[pending.slot]=id
        local back,distance=nil,100
        for slot=0,7 do
            local door=room:GetDoor(slot)
            if door and onScreen(door.Position) then
                local d=(door.Position-Isaac.GetPlayer(0).Position):Length()
                if d<distance then back,distance=slot,d end
            end
        end
        if back then info.links[back]=pending.from end
    end
    state.id,state.pending,state.focus,state.hpSeen=id,nil,nil,{}
    state.skipped,state.covered,state.pedestals={},{},{}
    info.bombSpent=info.bombSpent or {}
    state.loot={skipped={},spent=info.bombSpent}
    walk,shot,bomb=nil,nil,false
    log("room",{room_type=room:GetType(),new_room=fresh})
end

local function clearHealth(player) return player:GetHearts()+player:GetSoulHearts() end

-- A purchase, key deduction or disappearing sprite alone does not prove an opening.
local function balance(p)
    return {keys=p:GetNumKeys(),bombs=p:GetNumBombs(),coins=p:GetNumCoins(),hp=clearHealth(p),items=p:GetCollectibleCount()}
end

local function inspectChest(pickup)
    if not state or not state.loot then return end
    local task=state.loot.task
    if not task or task.index~=pickup.Index or task.variant~=pickup.Variant or not visible(pickup) then return end
    local sprite=pickup:GetSprite()
    if pickup.SubType~=ChestSubType.CHEST_OPENED and not sprite:IsPlaying("Open") and not sprite:IsFinished("Open") then return end
    local p=Isaac.GetPlayer(0)
    log("chest_opened",{chest_index=task.index,chest_variant=task.variant,keys_before=task.keys,
        keys_after=p:GetNumKeys(),subtype=pickup.SubType,animation=sprite:GetAnimation()})
    state.loot.watch={index=task.index,pos=pickup.Position,since=state.tick,baseline=state.loot.visiblePickups or {},drops={}}
    state.loot.skipped[task.key]=true
    state.loot.task=nil
end
mod:AddCallback(ModCallbacks.MC_POST_PICKUP_UPDATE,function(_,pickup) inspectChest(pickup) end,PickupVariant.PICKUP_CHEST)
mod:AddCallback(ModCallbacks.MC_POST_PICKUP_UPDATE,function(_,pickup) inspectChest(pickup) end,PickupVariant.PICKUP_LOCKEDCHEST)

mod:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION,function(_,pickup,collider)
    if not state or not state.loot or not collider:ToPlayer() then return end
    local task,watch=state.loot.task,state.loot.watch
    if task and task.index==pickup.Index and task.variant==pickup.Variant and not task.contact then
        task.contact=true
        log("chest_contact",{chest_index=task.index,chest_variant=task.variant})
    end
    if watch and watch.drops[pickup.Index] and not watch.contact then
        watch.contact={id=pickup.Index,at=state.tick,before=balance(collider:ToPlayer())}
        log("chest_reward_contact",{chest_index=watch.index,pickup_index=pickup.Index,
            variant=pickup.Variant,subtype=pickup.SubType})
    end
end)

local function trackDrops(p,pickups)
    local watch=state.loot.watch
    local seen={}
    for _,e in ipairs(pickups) do
        seen[e.Index]=true
        if watch and state.tick-watch.since<=30 and not watch.baseline[e.Index] and not watch.drops[e.Index]
            and (e.Position-watch.pos):LengthSquared()<=85*85 then
            watch.drops[e.Index]=true
            log("chest_nearby_drop",{chest_index=watch.index,pickup_index=e.Index,variant=e.Variant,subtype=e.SubType})
        end
    end
    state.loot.visiblePickups=seen
    if watch and watch.contact and state.tick>watch.contact.at then
        local after=balance(p)
        for kind,n in pairs(after) do
            if n~=watch.contact.before[kind] then
                log("chest_reward_balance",{chest_index=watch.index,pickup_index=watch.contact.id,
                    resource=kind,before=watch.contact.before[kind],after=n})
            end
        end
        watch.contact=nil
    end
end

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED,function(_,continued)
    finish("exit","new_game")
    local p=Isaac.GetPlayer(0)
    if continued or game:GetNumPlayers()~=1 or p:GetPlayerType()~=PlayerType.PLAYER_ISAAC
        or game.Difficulty~=Difficulty.DIFFICULTY_NORMAL or game.Challenge~=Challenge.CHALLENGE_NULL then return end
    state={tick=0,progress=0,mode="start",nItems=p:GetCollectibleCount(),hp=clearHealth(p)}
    log("start",{combat_policy=fight.id})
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

local function desirability(p,e)
    local pickup=e:ToPickup()
    if not pickup or pickup.Price~=0 then return end
    local v=pickup.Variant
    if v==PickupVariant.PICKUP_COLLECTIBLE and pickup.SubType>0 then return 1 end
    if v==PickupVariant.PICKUP_HEART then
        if pickup.SubType==HeartSubType.HEART_SOUL or pickup.SubType==HeartSubType.HEART_HALF_SOUL
            or pickup.SubType==HeartSubType.HEART_BLACK or p:GetHearts()<p:GetMaxHearts() then return 2 end
    end
    if v==PickupVariant.PICKUP_KEY or v==PickupVariant.PICKUP_BOMB or v==PickupVariant.PICKUP_COIN then return 3 end
end

local function collect(room,p,candidates)
    table.sort(candidates,function(a,b)
        if a.priority~=b.priority then return a.priority<b.priority end
        return a.distance<b.distance
    end)
    for _,candidate in ipairs(candidates) do
        local e=candidate.entity
        -- One choice per pedestal per visit prevents swapping active items forever.
        local pedestal=e.Variant==PickupVariant.PICKUP_COLLECTIBLE
        local key=pedestal and ("pedestal:"..room:GetGridIndex(e.Position)) or ("pickup:"..e.Index)
        if pedestal and state.pedestals[key] and state.pedestals[key]~=e.SubType then state.skipped[key]=true end
        if not state.skipped[key] then
            local step,reachable=nav.path(room,p.Position,e.Position)
            if reachable then
                local age=focus(key,pedestal and "pedestal" or nil,{item_id=e.SubType})
                if age<180 then
                    state.mode=pedestal and "pedestal" or "pickup"
                    if pedestal then state.pedestals[key]=e.SubType end
                    walk=step
                    return true
                end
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
                    state.mode,walk="trapdoor",step
                    focus("trap:"..i)
                    return true
                end
            end
        end
    end
    return false
end

local function traverse(room,observed,p)
    local info=state.graph[state.id]
    for slot=0,7 do
        local d=room:GetDoor(slot)
        if d and onScreen(d.Position) then
            local rank=doorRanks[d.TargetRoomType]
            if rank and (d:IsOpen() or (d.TargetRoomType==RoomType.ROOM_TREASURE and d:IsLocked() and p:GetNumKeys()>0)) then
                info.doors[slot]=rank
            else info.doors[slot]=nil end
        end
    end
    local slot=nav.frontier(state.graph,state.id)
    if slot==nil then return false end
    local d=room:GetDoor(slot)
    if not d or not onScreen(d.Position) then return false end
    local facing=outward[slot%4+1]
    local inside=d.Position-facing*40
    local age=focus("door:"..slot,"door",{slot=slot,target_type=d.TargetRoomType})
    if age>330 then info.blocked[slot]=true; state.pending=nil; return false end
    local delta=p.Position-inside
    local offset=delta:Dot(facing)
    local across=math.abs(delta.X*facing.Y-delta.Y*facing.X)
    if offset>=-12 and across<10 then
        walk=nav.axis(p.Position,p.Position+facing*40)
        state.pending={from=state.id,slot=slot}
    else
        local step,reachable=nav.path(observed,p.Position,inside)
        if not reachable then info.blocked[slot]=true; return false end
        walk=step
    end
    state.mode="door"
    return true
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
    for _,c in ipairs(candidates) do
        local step,ok=nav.path(room,p.Position,c.pos)
        if ok then walk=step; break end
    end
    state.mode="explore"
end

mod:AddCallback(ModCallbacks.MC_POST_UPDATE,function()
    if not state then return end
    state.tick=state.tick+1
    local p,room=Isaac.GetPlayer(0),game:GetRoom()
    if p:IsDead() then finish("death","player_dead"); return end
    local hp,n=clearHealth(p),p:GetCollectibleCount()
    if hp<state.hp then log("damage",{hp_before=state.hp,hp_after=hp}) end
    if n~=state.nItems then
        state.progress=state.tick
        if state.focus and state.focus:match("^pedestal:") then state.skipped[state.focus]=true end
    end
    state.hp,state.nItems=hp,n
    walk,shot,bomb=nil,nil,false
    local targets,projectiles,pickups,chests,bombs,allPickups={},{},{},{},{},{}
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        if visible(e) then
            if e:IsActiveEnemy(false) and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
                targets[#targets+1]=e
                local previous=state.hpSeen[e.Index]
                if previous and e.HitPoints<previous then state.progress=state.tick end
                state.hpSeen[e.Index]=e.HitPoints
            elseif e.Type==EntityType.ENTITY_PROJECTILE and not e:ToProjectile():HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
                projectiles[#projectiles+1]=e
            elseif e.Type==EntityType.ENTITY_BOMB then
                bombs[#bombs+1]=e
            elseif e.Type==EntityType.ENTITY_PICKUP then
                allPickups[#allPickups+1]=e
                if e.Variant==PickupVariant.PICKUP_CHEST or e.Variant==PickupVariant.PICKUP_LOCKEDCHEST then
                    chests[#chests+1]=e:ToPickup()
                    inspectChest(e:ToPickup())
                end
                local rank=desirability(p,e)
                if rank then pickups[#pickups+1]={priority=rank,distance=(e.Position-p.Position):LengthSquared(),entity=e} end
            end
        end
    end
    local observed=observedRoom(room)
    trackDrops(p,allPickups)
    local clear=room:IsClear() and #projectiles==0
    local lootRoom=setmetatable({}, {__index=observed})
    function lootRoom:GetGridCollisionAtPos(pos)
        if observed:HazardAt(observed:GetGridIndex(pos)) then return GridCollisionClass.COLLISION_SOLID end
        return observed:GetGridCollisionAtPos(pos)
    end
    local ctx={session=state.loot,room=lootRoom,nav=nav,player=p,chests=chests,bombs=bombs,
               clear=clear,canBomb=#targets==0,tick=state.tick,log=log}
    local function tryChest()
        local handled,step,press,mode=loot.tick(ctx)
        if handled then walk,bomb,state.mode=step,press,mode end
        return handled
    end
    if state.loot.task and state.loot.task.phase=="escape" and tryChest() then
        -- Finish the in-game retreat before other objectives can take over movement.
    elseif not clear then
        walk,shot,state.mode=fight.decide(observed,p,targets,projectiles)
        if not walk and not shot and #projectiles==0 then explore(observed,p) end
    elseif not collect(observed,p,pickups) and not tryChest() and not useTrap(room,observed,p) and not traverse(room,observed,p) then
        explore(observed,p)
    end
    if state.tick%150==0 then
        log("progress",{mode=state.mode,x=p.Position.X,y=p.Position.Y,enemies=#targets,
            hp=hp,keys=p:GetNumKeys(),bombs=p:GetNumBombs(),coins=p:GetNumCoins(),items=n,
            idle_ticks=state.tick-state.progress})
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
mod:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL,function() finish("death","player_killed") end,EntityType.ENTITY_PLAYER)
mod:AddCallback(ModCallbacks.MC_POST_GAME_END,function(_,died) finish(died and "death" or "other_ending","game_end") end)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT,function() finish("exit","game_exit") end)
mod:AddCallback(ModCallbacks.MC_INPUT_ACTION,function(_,entity,hook,action)
    if not state or not entity or not entity:ToPlayer() then return end
    if (action<0 or action>7) and action~=A.ACTION_BOMB then return end
    local chosen=action==moves[walk] or action==shots[shot] or (action==A.ACTION_BOMB and bomb)
    if hook==InputHook.GET_ACTION_VALUE then return chosen and 1.0 or 0.0 end
    return chosen
end)
