local mod = RegisterMod("Isaac Agent Natural Run",1)
local game,json = Game(),require("json")
local fight,nav=include("run_firelane"),include("run_nav")
local setting=include("run_settings")
local search=setting~="original" and include("run_short_search") or nil
local state,walk,shot
local A=ButtonAction
local moves={left=A.ACTION_LEFT,right=A.ACTION_RIGHT,up=A.ACTION_UP,down=A.ACTION_DOWN}
local shots={left=A.ACTION_SHOOTLEFT,right=A.ACTION_SHOOTRIGHT,up=A.ACTION_SHOOTUP,down=A.ACTION_SHOOTDOWN}
local outward={Vector(-1,0),Vector(0,-1),Vector(1,0),Vector(0,1)}
local doorRanks={[RoomType.ROOM_TREASURE]=1,[RoomType.ROOM_DEFAULT]=2,[RoomType.ROOM_BOSS]=3}

local function log(event,data)
    local level=game:GetLevel()
    data.v,data.event,data.tick="run-v1",event,state.tick
    data.combat_policy,data.run_id=state.policyId,state.runId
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
        log("end",{outcome=outcome,reason=reason,mode=state.mode,hp=hp,hp_loss=state.hpLoss,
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
        CheckLine=function(_,a,b,...) return onScreen(a) and onScreen(b) and room:CheckLine(a,b,...) end,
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
    local policyId,choose=fight.id,nil
    if selected=="v2" then policyId,choose=search.aimId,search.chooseWithAim
    elseif selected=="v3" then policyId,choose=search.contactId,search.chooseWithContact end
    state={tick=0,progress=0,mode="start",nItems=p:GetCollectibleCount(),hp=health(p),
        hpLoss=0,contactOverrides=0,policyId=policyId,choose=choose,notify=pair and pair.finish,
        runId=pair and pair.run_id,pair=pair}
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
    if state.killed or p:IsDead() then finish("death",state.killed and "player_killed" or "player_dead"); return end
    local hp,n=syncHealth(p),p:GetCollectibleCount()
    if n~=state.nItems then
        state.progress=state.tick
        if state.focus and state.focus:match("^pedestal:") then state.skipped[state.focus]=true end
    end
    state.nItems=n
    walk,shot=nil,nil
    local targets,projectiles,pickups={},{},{}
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        if visible(e) then
            if e:IsActiveEnemy(false) and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
                targets[#targets+1]=e
                local previous=state.hpSeen[e.Index]
                if previous and e.HitPoints<previous then state.progress=state.tick end
                state.hpSeen[e.Index]=e.HitPoints
            elseif e.Type==EntityType.ENTITY_PROJECTILE and not e:ToProjectile():HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
                projectiles[#projectiles+1]=e
            elseif e.Type==EntityType.ENTITY_PICKUP then
                local rank=desirability(p,e)
                if rank then pickups[#pickups+1]={priority=rank,distance=(e.Position-p.Position):LengthSquared(),entity=e} end
            end
        end
    end
    local observed=observedRoom(room)
    if not room:IsClear() or #projectiles>0 then
        local rejected,queries,changed,aimChanged,contactChanged
        walk,shot,state.mode,rejected,queries,changed,aimChanged,contactChanged=
            fight.decide(observed,p,targets,projectiles,nil,state.choose)
        if contactChanged then state.contactOverrides=state.contactOverrides+1 end
        if not walk and not shot and #projectiles==0 and state.mode~="dodge" then explore(observed,p) end
    elseif not collect(observed,p,pickups) and not useTrap(room,observed,p) and not traverse(room,observed,p) then
        explore(observed,p)
    end
    if state.tick%150==0 then
        log("progress",{mode=state.mode,x=p.Position.X,y=p.Position.Y,enemies=#targets,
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
    if not state or not entity or not entity:ToPlayer() or action<0 or action>7 then return end
    local chosen=action==moves[walk] or action==shots[shot]
    if hook==InputHook.GET_ACTION_VALUE then return chosen and 1.0 or 0.0 end
    return chosen
end)
