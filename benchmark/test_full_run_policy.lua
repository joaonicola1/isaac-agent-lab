-- From the project root: lua benchmark/test_full_run_policy.lua
local vec={}
vec.__index=vec
function Vector(x,y) return setmetatable({X=x,Y=y},vec) end
function vec.__sub(a,b) return Vector(a.X-b.X,a.Y-b.Y) end
function vec.__add(a,b) return Vector(a.X+b.X,a.Y+b.Y) end
function vec.__mul(a,s) return Vector(a.X*s,a.Y*s) end
function vec:Dot(b) return self.X*b.X+self.Y*b.Y end
function vec:LengthSquared() return self:Dot(self) end
function vec:Length() return math.sqrt(self:LengthSquared()) end

local hooks,events={},{}
ModCallbacks={MC_POST_GAME_STARTED=1,MC_POST_NEW_ROOM=2,MC_POST_UPDATE=3,MC_POST_NPC_DEATH=4,
    MC_POST_ENTITY_KILL=5,MC_POST_GAME_END=6,MC_PRE_GAME_EXIT=7,MC_INPUT_ACTION=8}
function RegisterMod() return {AddCallback=function(_,id,callback) hooks[id]=callback end} end
local initialLoad=true
function include(name)
    if name=="run_breach" and not initialLoad then return {} end
    if name=="run_settings" then return _G.testRunSettings or "driver" end
    if name=="run_firelane" then return dofile("benchmark/room_mod/firelane.lua") end
    if name=="run_short_search" then return dofile("benchmark/room_mod/short_search.lua") end
    return dofile("benchmark/run_mod/"..name..".lua")
end
package.loaded.json={encode=function(value) events[#events+1]=value; return "{}" end}
RoomType={ROOM_TREASURE=4,ROOM_DEFAULT=1,ROOM_BOSS=5}
ButtonAction={ACTION_LEFT=0,ACTION_RIGHT=1,ACTION_UP=2,ACTION_DOWN=3,ACTION_SHOOTRIGHT=5}
PlayerType={PLAYER_ISAAC=0}; Difficulty={DIFFICULTY_NORMAL=0}; Challenge={CHALLENGE_NULL=0}
LevelStage={STAGE1_1=1}; EntityType={ENTITY_PLAYER=1,ENTITY_MOM=45}; EntityFlag={FLAG_FRIENDLY=1}
GridCollisionClass={COLLISION_NONE=0}; InputHook={GET_ACTION_VALUE=0}
local player={hp=6,Position=Vector(120,120),Velocity=Vector(0,0),MoveSpeed=1,TearRange=260,Size=10}
function player:GetHearts() return self.hp end
function player:GetSoulHearts() return 0 end
function player:IsDead() return self.hp==0 end
function player:GetCollectibleCount() return 0 end
function player:GetPlayerType() return 0 end
local room={GetType=function() return 1 end,IsClear=function() return false end,CheckLine=function() return true end,
    GetGridCollisionAtPos=function() return 0 end,IsPositionInRoom=function() return true end,
    GetGridWidth=function() return 15 end,GetGridSize=function() return 135 end,GetDoor=function() return nil end}
local level={stage=1,GetStageType=function() return 0 end,GetCurrentRoomIndex=function() return 84 end}
function level:GetStage() return self.stage end
local seed={GetStartSeed=function() return -7 end,GetStartSeedString=function() return "TEST SEED" end}
local enemy={Index=9,Visible=true,Color={A=1},GetSprite=function() return {Color={A=1}} end,
    Position=Vector(188,120),PositionOffset=Vector(0,0),Velocity=Vector(-10,0),CollisionDamage=1,Size=10,
    HitPoints=8,IsActiveEnemy=function() return true end,HasEntityFlags=function() return false end}
function Game() return {Difficulty=0,Challenge=0,GetNumPlayers=function() return 1 end,GetRoom=function() return room end,
    GetLevel=function() return level end,GetSeeds=function() return seed end} end
Isaac={GetPlayer=function() return player end,DebugString=function() end,GetRoomEntities=function() return {enemy} end,
    WorldToScreen=function(p) return p end,GetScreenWidth=function() return 240 end,GetScreenHeight=function() return 240 end}
dofile("benchmark/run_mod/main.lua")
initialLoad=false
assert(events[#events].module=="run_breach" and events[#events].ready)
events={}
local function start(continued) hooks[1](nil,continued) end
local step=hooks[3]
local outcomes={}
local function finish(outcome,reason) outcomes[#outcomes+1]=outcome end
start(false)
IsaacAgentPair={seed=1,run_id="S1-V2",policy="v2",finish=finish}
start(false)
IsaacAgentPair.seed=4294967289.0
start(true)
level.stage=2; start(false); level.stage=1
assert(#events==0,"reject bootstrap, mismatched seed, continue and non-Basement-I")
start(false)
assert(events[1].combat_policy=="firelane-short-search-aim-v2" and events[1].seed_number==4294967289)
local oldStop=IsaacAgentPair.stop
player.hp=4
step()
hooks[5]()
player.hp=0
step()
hooks[6](nil,true)
local ending=events[#events]
assert(ending.outcome=="death" and ending.hp==0 and ending.hp_loss==6 and ending.contact_overrides==0)
assert(#outcomes==1 and not IsaacAgentPair.stop)
player.hp=6
IsaacAgentPair={seed=-7,run_id="S1-V3",policy="v3",finish=finish}
start(false)
oldStop()
step()
IsaacAgentPair.stop()
ending=events[#events]
assert(ending.run_id=="S1-V3" and ending.combat_policy=="firelane-short-search-contact-v3")
assert(ending.contact_overrides==1 and ending.hp_loss==0 and ending.outcome=="wall_limit")
assert(#outcomes==2 and not IsaacAgentPair.stop)
print("OK: paired full-run controller, canonical fight, guard, terminal health, per-run counters and driver signal")

-- An uncleared normal room has no visible hostile entity; a standard plate is visible.
GridEntityType={GRID_PRESSURE_PLATE=20}
local plate={State=0,GetType=function() return 20 end,GetVariant=function() return 0 end}
room.GetGridSize=function() return 9 end
room.GetGridWidth=function() return 3 end
function room:GetGridPosition(i) return Vector(80+40*(i%3),80+40*math.floor(i/3)) end
function room:GetGridIndex(p) return math.floor((p.X-60)/40)+3*math.floor((p.Y-60)/40) end
-- Test the real input hook separately from the geometry helper. No pickup,
-- obstacle or enemy forces a shot in this crossing scenario.
do
    WeaponType={WEAPON_TEARS=1}
    player.ShotSpeed,player.FireDelay=1,0
    local tears=true
    function player:HasWeaponType(kind) return tears and kind==WeaponType.WEAPON_TEARS end
    enemy.Position,enemy.Velocity=Vector(200,144),Vector(0,-3)
    local function trial(revision,normal,compare)
        tears=normal
        IsaacAgentPair={seed=-7,run_id="S2-V3",policy="v3",finish=finish,
            aim_revision="visible-wall-aim-v2",lead_revision=revision,compare_motion=compare}
        start(false)
        local function right()
            return hooks[8](nil,{ToPlayer=function() return player end},0,ButtonAction.ACTION_SHOOTRIGHT)
        end
        step(); step()
        assert(right()==0)
        step()
        local firing=right()
        if firing==1 then
            assert(events[#events].event=="lead_aim" and events[#events].lead_revision==revision)
            hooks[2]()
            step()
            assert(right()==0,"no motion history after entering another room")
        end
        IsaacAgentPair.stop()
        return firing
    end
    assert(trial(nil,true)==0 and trial("unknown",true)==0)
    assert(trial("visible-lead-v1",false)==0)
    assert(trial("visible-lead-v1",true)==1)
    assert(trial("visible-lead-ridge-v1",true)==1)
    assert(events[#events].motion_queries==1)
    for _,revision in ipairs({"visible-lead-v1","visible-lead-ridge-v1"}) do
        local before=#events
        assert(trial(revision,true,true)==1)
        local comparisons=0
        for i=before+1,#events do
            if events[i].event=="shadow" then
                assert(events[i].control=="right" and events[i].first=="right" and events[i].queries==1)
                comparisons=comparisons+1
            end
        end
        assert(comparisons==1)
    end
    local function observe(flag)
        IsaacAgentPair={seed=-7,run_id="motion",policy="v3",finish=finish,record_motion=flag}
        start(false)
        local last=#events
        step()
        local count=0
        for i=last+1,#events do
            local e=events[i]
            if e.event=="motion" then
                assert(e.numeric_seed==4294967289 and e.targets[1].id==enemy.Index and e.tick==1)
                count=count+1
            end
        end
        IsaacAgentPair.stop()
        return count
    end
    assert(observe(true)==1 and observe(false)==0)
    print("OK: opt-in lead reaches input hook for normal tears only and resets on room entry")
end
room.GetGridEntity=function(_,i) if i==4 then return plate end end
Isaac.GetRoomEntities=function() return {} end
IsaacAgentPair={seed=-7,run_id="S3-V3",policy="v3",finish=finish}
start(false)
step()
assert(events[#events].event=="plate" and events[#events].index==4,"unpressed ordinary plate is approached")
plate.State=3
local openDoor={Position=Vector(200,120),TargetRoomType=1,IsOpen=function() return true end,IsLocked=function() return false end}
room.GetDoor=function(_,i) if i==2 then return openDoor end end
step()
assert(events[#events].event=="door" and events[#events].reason=="open_exit_no_visible_target",
    "physically open door can be used without declaring room clear")
print("OK: uncleared empty room uses visible switch and open exit by movement")

-- The first approach on entry has no connected floor. Later the camera/origin
-- changes; the plate must not be blacklisted for the remainder of the visit.
IsaacAgentPair.stop()
start(false)
plate.State=0
local isolated=true
room.GetDoor=function() return nil end
room.CheckLine=function() return false end
function room:GetGridCollisionAtPos(p)
    local i=self:GetGridIndex(p)
    return isolated and i~=0 and i~=4 and 3 or 0
end
player.Position=room:GetGridPosition(0)
step()
assert(events[#events].event=="plate_geometry","observe the first failed engine query")
isolated=false
player.Position=room:GetGridPosition(1)
step()
assert(events[#events].event=="plate" and events[#events].method=="visible_ground",
    "retry after moving; approach plate using actual visible passable ground")
assert(events[#events].navigation_revision=="visible-plate-retry-v3")
print("OK: plate retry after transient rejection and independent visible-collision check")

IsaacAgentPair.stop()
IsaacAgentPair.navigation_revision="visible-plate-breach-v4"
start(false)
assert(events[#events].navigation_revision=="visible-plate-breach-v4" and IsaacAgentPair.stop)
IsaacAgentPair.stop()
IsaacAgentPair.navigation_revision="visible-plate-brake-v5"
start(false)
assert(events[#events].navigation_revision=="visible-plate-brake-v5" and IsaacAgentPair.stop)
IsaacAgentPair.stop()

-- A treasure exit is still physically open after the engine rejects its first path.
local roomId,roomType,entering=84,1,false
level.GetCurrentRoomIndex=function() return roomId end
room.GetType=function() return roomType end
room.IsClear=function() return true end
room.GetGridSize=function() return 15 end
room.GetGridWidth=function() return 5 end
function room:GetGridPosition(i) return Vector(40+40*(i%5),80+40*math.floor(i/5)) end
function room:GetGridIndex(p) return math.floor((p.X-20)/40)+5*math.floor((p.Y-60)/40) end
room.GetGridCollisionAtPos=function() return 0 end
room.CheckLine=function() return not entering end
room.GetGridEntity=function() return nil end
local treasureDoor={Position=Vector(20,120),TargetRoomType=4,
    IsOpen=function() return true end,IsLocked=function() return false end}
local backDoor={Position=Vector(220,120),TargetRoomType=1,
    IsOpen=function() return true end,IsLocked=function() return false end}
room.GetDoor=function(_,i)
    if roomId==84 and i==0 then return treasureDoor end
    if roomId==82 and i==2 then return backDoor end
end
IsaacAgentPair.navigation_revision="visible-treasure-exit-retry-v6"
player.Position=Vector(60,120)
start(false)
step()
roomId,roomType,entering=82,4,true
player.Position=Vector(180,120)
hooks[2]()
player.Position=Vector(100,120)
step()
for _=1,45 do step() end
assert(hooks[8](nil,{ToPlayer=function() return player end},0,ButtonAction.ACTION_RIGHT)==1,
    "retry the visible exit via physically clear floor")
local retried=false
for _,event in ipairs(events) do
    if event.event=="door_retry" and event.reason=="open_treasure_entry" then retried=true end
end
assert(retried,"observe bounded retry after the first engine path failure")
IsaacAgentPair.stop()

-- Replay-shaped choice: two free, visible passive pedestals in room 82.
local curse=0
LevelCurse={CURSE_OF_BLIND=64}
level.GetCurses=function() return curse end
StageType={STAGETYPE_REPENTANCE=4,STAGETYPE_REPENTANCE_B=5}
PickupVariant={PICKUP_COLLECTIBLE=100}
ItemType={ITEM_ACTIVE=3}
EntityType.ENTITY_PICKUP=5
GridCollisionClass.COLLISION_SOLID=3
entering=false
local beamQuality,orbQuality=3,1  -- controlled test inputs, independent of installed balance
Isaac.GetItemConfig=function() return {GetCollectible=function(_,id)
    return {Quality=id==397 and beamQuality or orbQuality,Type=1}
end} end
local function pedestal(id,cell,index)
    local e={Index=index,SubType=id,Type=5,Variant=100,Price=0,Position=room:GetGridPosition(cell),
        PositionOffset=Vector(0,0),Visible=true,Color={A=1}}
    e.GetSprite=function() return {Color={A=1},GetAnimation=function() return "Idle" end} end
    e.ToPickup=function() return e end
    e.IsActiveEnemy=function() return false end
    return e
end
local beam,orb
local function choose(enabled,beamCell,orbCell,hide)
    IsaacAgentPair.pickup_revision=enabled and "visible-pedestal-choice-v1" or nil
    player.Position=room:GetGridPosition(5)
    beam,orb=pedestal(397,beamCell,2),pedestal(675,orbCell,3)
    if hide then
        for _,e in ipairs({beam,orb}) do
            e.SubType=nil
            setmetatable(e,{__index=function(_,k) if k=="SubType" then error("hidden identity read") end end})
        end
    end
    Isaac.GetRoomEntities=function() return {orb,beam} end
    start(false)
    step()
    local ev=events[#events]
    assert(ev.event=="pedestal")
    return ev
end
local ev=choose(false,8,6)
assert(ev.item_id==675,"original controller continues to select nearer pedestal")
ev=choose(true,8,6)
assert(ev.item_id==397 and ev.choice_reason=="visible_quality" and ev.grid==8 and ev.pickup_revision==IsaacAgentPair.pickup_revision)
assert(hooks[8](nil,{ToPlayer=function() return player end},0,ButtonAction.ACTION_RIGHT)==0,
    "take an available path around the competing pedestal")
ev=choose(true,6,8)
assert(ev.item_id==397,"reversed distance still chooses the higher quality")
beamQuality=orbQuality
ev=choose(true,8,6)
assert(ev.item_id==397 and ev.choice_reason=="starting_build_tie","starting Isaac chooses the tear benefit at equal quality")
local seen=#events
player.Position=room:GetGridPosition(6)
step()
assert(#events==seen,"nearer losing pedestal does not replace a reachable selected target")
curse=64
ev=choose(true,8,6,true)
assert(ev.item_id==nil and ev.quality==nil and ev.grid==6,"curse falls back to distance without looking up the hidden subtype")
curse=0
level.GetStageType=function() return StageType.STAGETYPE_REPENTANCE end
ev=choose(true,8,6,true)
assert(ev.item_id==nil and ev.grid==6,"unidentified alternate treasure uses only visible positions")
level.GetStageType=function() return 0 end
IsaacAgentPair.pickup_revision=nil
IsaacAgentPair.stop()
print("OK: real offer IDs, swapped distance, quality/tie, stable target, detour and concealed identity")

do
    CollectibleType={COLLECTIBLE_D6=105}
    EntityType.ENTITY_BOMB=4
    local active=105
    player.GetActiveItem=function() return active end
    Isaac.GetItemConfig=function() return {GetCollectible=function(_,id)
        return {Quality=id==105 and 4 or 1,Type=id==291 and ItemType.ITEM_ACTIVE or 1}
    end} end
    local function trial(enabled,id)
        IsaacAgentPair={seed=-7,run_id="reward",policy="v3",finish=finish,
            clear_revision=enabled and "visible-clear-room-v1" or nil,
            reward_revision=enabled and "visible-reward-v1" or nil}
        player.Position=room:GetGridPosition(6)
        local item=pedestal(id,8,4)
        Isaac.GetRoomEntities=function() return {item} end
        events={}
        start(false)
        return item
    end
    local function seenEvent(kind)
        for _,e in ipairs(events) do if e.event==kind then return e end end
    end
    trial(false,291)
    step()
    assert(seenEvent("pedestal").item_id==291)
    trial(true,291)
    step()
    assert(seenEvent("pedestal_skip").reason=="keep_d6_lower_quality_active")
    active=0
    trial(true,291)
    step()
    assert(seenEvent("pedestal").item_id==291)
    active=105
    local concealedItem=trial(true,291)
    curse=64
    concealedItem.SubType=nil
    setmetatable(concealedItem,{__index=function(_,k) if k=="SubType" then error("blind lookup") end end})
    step()
    assert(seenEvent("pedestal").item_id==nil and not seenEvent("pedestal_skip"))
    curse=0
    local check=room.CheckLine
    room.CheckLine=function() return false end
    trial(true,547)
    step()
    assert(seenEvent("pedestal_retry") and seenEvent("pedestal").item_id==547)
    local collision=room.GetGridCollisionAtPos
    room.GetGridCollisionAtPos=function() return 3 end
    trial(true,547)
    step()
    assert(not seenEvent("pedestal_skip"))
    room.CheckLine,room.GetGridCollisionAtPos=check,collision
    step()
    assert(seenEvent("pedestal").item_id==547)
    local prize=trial(true,547)
    local danger=pedestal(0,7,5)
    danger.Type,danger.Velocity=4,Vector(0,0)
    Isaac.GetRoomEntities=function() return {prize,danger} end
    step()
    assert(seenEvent("clear_hazard").walk=="left" and not seenEvent("pedestal"))
    danger.Visible=false
    step()
    assert(seenEvent("pedestal").item_id==547)
    IsaacAgentPair.stop()
    print("OK: visible hazards, return to loot, D6 trade, blind offers and transient path failure")
end

Isaac.GetRoomEntities=function() return {} end

-- Real controller inputs for a free pedestal with a visible fireplace in front.
do
    EntityType.ENTITY_FIREPLACE=33
    local priorPair,priorEntities=IsaacAgentPair,Isaac.GetRoomEntities
    local item=pedestal(14,9,501)
    local flame=pedestal(0,7,502)
    flame.Type,flame.Variant,flame.CollisionDamage=33,0,1
    Isaac.GetRoomEntities=function() return {item,flame} end
    local function begin(enabled)
        IsaacAgentPair={seed=-7,run_id="loot",policy="v3",finish=finish,
            loot_revision=enabled and "visible-loot-fire-v1" or nil}
        events={}
        player.Position=room:GetGridPosition(5)
        start(false)
        step()
    end
    local function seen(event)
        for _,e in ipairs(events) do if e.event==event then return e end end
    end
    local function revisit()
        events={}
        hooks[2]()
        step()
    end
    local function input(action) return hooks[8](nil,{ToPlayer=function() return player end},0,action) end
    begin(false)
    assert(seen("pedestal") and not seen("pedestal_fire"))
    IsaacAgentPair.stop()
    begin(true)
    assert(seen("pedestal_fire") and not seen("pedestal"))
    assert(input(ButtonAction.ACTION_SHOOTRIGHT)==1 and input(ButtonAction.ACTION_RIGHT)==0)
    for i=1,90 do step() end
    assert(seen("pedestal_skip").reason=="fire_timeout")
    revisit()
    assert(seen("pedestal_remember") and not seen("pedestal_fire") and not seen("pedestal"))
    local originalRoom=roomId
    roomId=originalRoom+1
    revisit()
    assert(seen("pedestal_fire") and not seen("pedestal_remember"),"same grid, different room")
    roomId=originalRoom
    revisit()
    assert(seen("pedestal_remember"),"the original failure persists across the round trip")
    flame.CollisionDamage=0
    revisit()
    assert(seen("pedestal") and not seen("pedestal_remember"))
    IsaacAgentPair.stop()
    flame.CollisionDamage=1
    begin(true)
    local hp=player.hp
    player.hp=hp-1
    step()
    assert(seen("pedestal_skip").reason=="damage_during_approach")
    player.hp=hp
    revisit()
    assert(seen("pedestal_remember"))
    item.SubType=24
    revisit()
    assert(seen("pedestal_fire") and not seen("pedestal_remember"))
    local oldSprite=flame.GetSprite
    flame.GetSprite=function() return {Color={A=1},GetAnimation=function() return "Dissapear3" end} end
    step()
    assert(flame.CollisionDamage==1 and seen("pedestal_resume"),"extinguished base retains collision damage")
    flame.GetSprite=oldSprite
    assert(seen("pedestal") and input(ButtonAction.ACTION_RIGHT)==1)
    IsaacAgentPair.stop()
    flame.Variant=1
    begin(true)
    assert(seen("pedestal_skip").reason=="unsupported_fire" and not seen("pedestal_fire"))
    flame.Variant=0
    level.stage=2
    revisit()
    assert(seen("pedestal_fire") and not seen("pedestal_remember"),"floor change drops old failures")
    level.stage=1
    IsaacAgentPair.stop()
    IsaacAgentPair,Isaac.GetRoomEntities=priorPair,priorEntities
    print("OK: guard fire, timeouts, revisit, damage, changed offer and safe pickup")
end

-- Synthetic floor inspired by room 59. Two open doors, one already traversed.
-- Only the harness knows the scenario and applies the chosen movement at 4 px/tick.
local v6,v7="visible-treasure-exit-retry-v6","visible-frontier-retry-v7"
local function trial(revision,id,kind,branchBehind)
    local elapsed=0
    local up={Position=Vector(120,40),TargetRoomType=1,IsOpen=function() return true end,IsLocked=function() return false end}
    local down={Position=Vector(120,200),TargetRoomType=1,IsOpen=up.IsOpen,IsLocked=up.IsLocked}
    local boss={Position=Vector(240,120),TargetRoomType=5,
        IsOpen=function() return kind~="closed" or elapsed<3 end,
        IsLocked=function() return kind=="locked" and elapsed>=3 end}
    roomId,roomType=72,1
    room.GetDoor=function(_,slot)
        if roomId==72 then
            if branchBehind and slot==2 then return boss end -- leave a frontier behind the visited exit
            if slot==1 then return up end
            return nil
        end
        if slot==3 then return down end
        if slot==2 and kind~="visited" then return boss end
        if slot==0 and kind=="alternative" and elapsed>=45 then return treasureDoor end
    end
    Isaac.GetScreenWidth=function() return kind=="hidden" and elapsed>=3 and 230 or 260 end
    room.IsClear=function() return kind~="uncleared" or elapsed<3 end
    room.CheckLine=function(_,a,b)
        return kind=="normal" or (kind=="alternative" and elapsed>=45 and b.X<=80)
    end
    room.GetGridCollisionAtPos=function(_,p) return kind=="wall" and p.X>=140 and p.X<=170 and 3 or 0 end
    player.Position=Vector(120,80)
    IsaacAgentPair.navigation_revision=revision
    events={}
    start(false)
    assert(events[1].navigation_revision==revision)
    step()
    roomId=59
    player.Position=Vector(120,160)
    hooks[2]()
    local cell=(id-260000)%9
    local shift=math.floor((id-260000)/9)
    player.Position=room:GetGridPosition(cell%3+5*math.floor(cell/3))
        +Vector(shift%2==0 and -4 or 4,shift<2 and -4 or 4)
    local directions={Vector(-4,0),Vector(4,0),Vector(0,-4),Vector(0,4)}
    local entity={ToPlayer=function() return player end}
    local reached,alternative,backtrack,returned=false,false,false,false
    for tick=1,(kind=="wall" and 145 or 120) do
        elapsed=tick
        step()
        for action=0,3 do
            if hooks[8](nil,entity,0,action)==1 then
                local pos=player.Position
                if action==1 and pos.X>=188 and math.abs(pos.Y-120)<10 then reached=true end
                if action==3 and pos.Y>=148 and math.abs(pos.X-120)<10 then returned=true end
                if kind=="wall" then error("movement into a sealed route") end
                player.Position=pos+directions[action+1]
                break
            end
        end
        if reached or returned then break end
    end
    local retries,last=0,2
    for _,e in ipairs(events) do
        if e.event=="door_retry" then
            retries=retries+1
            assert(e.slot==2 and e.reason=="open_unvisited_exit" and e.attempt==retries)
            assert(e.tick-last>=45 and retries<=2)
            last=e.tick
        elseif e.event=="door" and e.slot==0 then alternative=true
        elseif e.event=="door" and e.slot==3 then backtrack=true end
    end
    IsaacAgentPair.stop()
    if branchBehind and kind~="normal" then assert(backtrack,"also consider the visited exit") end
    return reached,retries,alternative,returned
end

for _,branchBehind in ipairs({false,true}) do
    for _,revision in ipairs({v6,v7}) do
        local exits,attempts,returns=0,0,0
        for id=260000,260035 do
            local reached,retries,_,returned=trial(revision,id,"free",branchBehind)
            if reached then exits=exits+1 end
            if returned then returns=returns+1 end
            attempts=attempts+retries
        end
        print(revision,exits.."/36 boss commands",attempts.." retries",returns.." return commands")
        assert(returns==(branchBehind and 4 or 0))
        if revision==v6 then assert(exits==0 and attempts==0)
        elseif branchBehind then
            -- Four starts already face a usable normal route. No retry should preempt it.
            assert(exits==32 and attempts==32)
        else assert(exits>=33 and attempts==exits) end
    end
end
for _,kind in ipairs({"wall","locked","closed","hidden","uncleared","visited","alternative","normal"}) do
    local reached,retries,alternative=trial(v7,260004,kind,true)
    assert(reached==(kind=="normal") and retries==(kind=="wall" and 2 or 0),kind)
    assert(alternative==(kind=="alternative"),kind)
end
print("OK: bounded visible frontier retries, eight controls")

-- Follow actual movement inputs past the first doorway. Only the fixture knows
-- the map. The agent receives the same visible doors and room callbacks as before.
local v8="visible-frontier-revisit-v8"
Isaac.GetScreenWidth=function() return 260 end
player.GetNumKeys=function() return 0 end
player.GetNumBombs=player.GetNumKeys
player.GetNumCoins=player.GetNumKeys
local function route(revision,id,kind)
    local diagnostic=id<270000
    local n=id-(diagnostic and 260000 or 270000)
    local side=diagnostic and 2 or (n%2)*2
    local length=diagnostic and 1 or 1+math.floor(n/2)%3
    local shift=math.floor(n/(diagnostic and 9 or 6))
    local offset=diagnostic and 4 or (side==2 and 6 or 3)
    local jitter=Vector(shift%2==0 and -offset or offset,shift<2 and -offset or offset)
    local positions={[0]=Vector(0,120),Vector(120,40),Vector(240,120),Vector(120,200)}
    local delta={[0]=Vector(-4,0),Vector(0,-4),Vector(4,0),Vector(0,4)}
    local buttons={[0]=0,2,1,3}
    local edges={[72]={[1]=59,[2]=73},[59]={[3]=72,[side]=60},[60]={[2-side]=59}}
    for j=1,length do edges[72+j]={[0]=71+j,[2]=j<length and 73+j or nil} end
    local visits={[72]=1}
    local fresh,revisits,retries,streak,longest=0,0,0,0,0
    local repeated={}
    roomId,roomType=72,1
    room.IsClear=function() return true end
    room.GetDoor=function(_,slot)
        local to=edges[roomId][slot]
        if not to then return nil end
        return {Position=positions[slot],TargetRoomType=to==60 and 5 or 1,
            IsOpen=function() return not (to==60 and kind=="closed" and visits[59]>1) end,
            IsLocked=function() return false end}
    end
    room.CheckLine=function() return roomId~=59 or kind=="normal" end
    room.GetGridCollisionAtPos=function(_,p)
        return roomId==59 and kind=="wall" and math.abs(p.X-120)>=60 and 3 or 0
    end
    local entity={ToPlayer=function() return player end}
    player.Position=Vector(120,80)
    IsaacAgentPair.navigation_revision=revision
    events={}
    start(false)
    assert(events[1].navigation_revision==revision)
    for tick=1,400 do
        step()
        for slot=0,3 do
            if hooks[8](nil,entity,0,buttons[slot])==1 then
                local pos=player.Position+delta[slot]
                local gap=pos-positions[slot]
                if gap:Length()<=24 then
                    local to=edges[roomId][slot]
                    assert(to and room:GetDoor(slot):IsOpen(),"invalid transition")
                    if to==59 and visits[59] then assert(visits[72+length],"premature revisit") end
                    if visits[to] then
                        revisits,streak=revisits+1,streak+1
                        longest=math.max(longest,streak)
                        local edge=roomId.."/"..to
                        repeated[edge]=(repeated[edge] or 0)+1
                        assert(repeated[edge]<3,"loop without discovery")
                    else
                        fresh,streak,repeated=fresh+1,0,{}
                    end
                    visits[to]=(visits[to] or 0)+1
                    roomId=to
                    local back=(slot+2)%4
                    player.Position=positions[back]-delta[back]*10
                    if to==59 then player.Position=player.Position+jitter end
                    hooks[2]()
                    assert(events[#events].event=="room" and events[#events].new_room==(visits[to]==1))
                else
                    assert(room:GetGridCollisionAtPos(pos)==0,"walking into the wall")
                    player.Position=pos
                end
                break
            end
        end
        if roomId==60 then break end
    end
    for _,e in ipairs(events) do
        if e.event=="door_retry" then
            retries=retries+1
            assert(e.room_id==59 and e.slot==side and visits[59]==2 and retries<=2)
        end
    end
    IsaacAgentPair.stop()
    assert(longest<=5 and visits[59]<=2)
    if kind~="normal" then assert(visits[72+length],"missed branch") end
    return roomId==60,fresh,revisits,retries,longest
end

for _,diagnostic in ipairs({true,false}) do
    local count=diagnostic and 4 or 24
    for _,revision in ipairs({v6,v7,v8}) do
        local entries,found,returns,attempts,maxStreak=0,0,0,0,0
        for i=0,count-1 do
            local id=diagnostic and 260008+i*9 or 270000+i
            local arrived,fresh,revisits,retries,longest=route(revision,id,"free")
            entries=entries+(arrived and 1 or 0)
            found,returns,attempts=found+fresh,returns+revisits,attempts+retries
            maxStreak=math.max(longest,maxStreak)
        end
        print(revision,entries.."/"..count.." boss entries",found.." new",returns.." revisits",
            attempts.." retries",maxStreak.." max consecutive revisits")
        assert(revision==v8 and entries>=(diagnostic and 4 or 22) or revision~=v8 and entries==0)
    end
end
for _,kind in ipairs({"closed","wall","normal"}) do
    local arrived,_,_,retries=route(v8,270000,kind)
    assert(arrived==(kind=="normal") and retries==(kind=="wall" and 2 or 0),kind)
end
print("OK: return once after exploring a branch, recheck visible exits and collisions")

IsaacAgentPair.navigation_revision="visible-plate-brake-v5"
local oldInclude=include
function include(name)
    if name=="run_breach" then return {id="visible-plate-breach-v4"} end
    return oldInclude(name)
end
dofile("benchmark/run_mod/main.lua")
assert(events[#events].module=="run_breach" and not events[#events].ready)
start(false)
assert(events[#events].reason=="arm_rejected" and not IsaacAgentPair.stop)
print("OK: resolve breach at load, reject invalid native module before arming")

-- Packaged V3: the native line check returns the boundary x=140. Shooting left,
-- the impacted cell is just below x=140, whereas the point on that edge is in the next cell.
testRunSettings={policy="v3",break_poop=true}
ButtonAction.ACTION_SHOOTLEFT=4
GridEntityType.GRID_POOP=14
player.Position,enemy.Position,enemy.Velocity=Vector(200,120),Vector(40,120),Vector(0,0)
local variant,alpha=0,1
local pile={CollisionClass=3,GetType=function() return GridEntityType.GRID_POOP end,
    GetVariant=function() return variant end,GetSprite=function() return {Color={A=alpha}} end}
local pileCell=room:GetGridIndex(Vector(120,120))
local impactX=140
function room:GetGridEntity(i) if i==pileCell then return pile end end
function room:GetGridCollisionAtPos(p) return self:GetGridIndex(p)==pileCell and 3 or 0 end
function room:CheckLine(a,b,kind)
    if kind==3 and a.X>=impactX and b.X<=impactX and math.abs(a.Y-120)<20 then return false,Vector(impactX,a.Y) end
    return true,b
end
room.GetDoor=function() return nil end
room.IsClear=function() return false end
Isaac.GetRoomEntities=function() return {enemy} end
dofile("benchmark/run_mod/main.lua")
start(false)
hooks[3]()
local collider={ToPlayer=function() return player end}
local function leftShot() return hooks[8](nil,collider,InputHook.GET_ACTION_VALUE,ButtonAction.ACTION_SHOOTLEFT) end
assert(leftShot()==1 and events[#events].event=="poop_aim" and events[#events].cell==pileCell)
variant=1
hooks[3]()
assert(leftShot()==0,"ignore special poop")
variant,alpha=0,0
hooks[3]()
assert(leftShot()==0,"ignore invisible poop")
alpha,impactX=1,150
hooks[3]()
assert(leftShot()==1,"look into the next cell when impact is reported in the empty cell in front")
print("OK: packaged V3, leftward first-impact boundary, normal tear input and visible ordinary poop only")

testRunSettings={policy="driver",selective_poop=true}
initialLoad=true
dofile("benchmark/run_mod/main.lua")
for _,revision in ipairs({"off","visible-plain-poop-v1","visible-selective-poop-v2","visible-first-hit-poop-v3"}) do
    IsaacAgentPair={seed=-7,run_id="obstacle-arm",policy="v3",finish=finish,obstacle_revision=revision}
    events={}
    start(false)
    assert(events[1].event=="start" and (events[1].obstacle_policy or "off")==revision)
    IsaacAgentPair.stop()
end
print("OK: driver selects each obstacle arm at run start")

-- A boss exit should only override movement after a continuous stalled approach.
do
    GridEntityType.GRID_TRAPDOOR=17
    local trap={GetType=function() return GridEntityType.GRID_TRAPDOOR end}
    room.GetType=function() return RoomType.ROOM_BOSS end
    room.IsClear=function() return true end
    room.GetGridWidth=function() return 5 end
    room.GetGridSize=function() return 25 end
    room.GetGridPosition=function(_,i) return Vector(40+40*(i%5),40+40*math.floor(i/5)) end
    room.GetGridIndex=function(_,p) return math.floor((p.X-20)/40)+5*math.floor((p.Y-20)/40) end
    room.GetGridEntity=function(_,i) if i==7 then return trap end end
    room.GetGridCollisionAtPos=function() return 0 end
    room.CheckLine=function() return true end
    Isaac.GetRoomEntities=function() return {} end
    player.Position=Vector(120,200)
    local function move(action) return hooks[8](nil,collider,InputHook.GET_ACTION_VALUE,action) end
    for _,active in ipairs({false,true}) do
        IsaacAgentPair={seed=-7,run_id="trap",policy="v3",finish=finish,
            trap_revision=active and "visible-trap-detour-v1" or nil}
        events={}
        start(false)
        for i=1,45 do hooks[3]() end
        assert(move(ButtonAction.ACTION_UP)==1)
        hooks[3]()
        if active then
            assert(events[#events].event=="trap_detour" and events[#events].attempt==1)
            assert(move(ButtonAction.ACTION_RIGHT)==1)
            hooks[2]()
            hooks[3]()
            assert(move(ButtonAction.ACTION_UP)==1,"detour must not leak across visits")
        else
            assert(move(ButtonAction.ACTION_UP)==1,"unchanged default")
        end
        IsaacAgentPair.stop()
    end
    print("OK: boss exit follows the normal input hook, opt-in only, reset on entry")
end

-- The route crosses the cell next to a pressed plate. Engine weights still
-- reject it, even when the visible spikes have retracted and the floor is free.
do
    GridEntityType.GRID_SPIKES,GridEntityType.GRID_SPIKES_ONOFF=8,9
    local spike={State=1,GetType=function() return 9 end}
    player.Position=Vector(120,120)
    room.GetType=function() return RoomType.ROOM_DEFAULT end
    room.GetDoor=function(_,slot) if slot==2 then return openDoor end end
    room.GetGridEntity=function(_,i) if i==12 then return plate elseif i==13 then return spike end end
    room.CheckLine=function() return false end
    openDoor.Position=Vector(240,120)
    local function trial(revision,pressed,retracted)
        plate.State,spike.State=pressed,retracted
        IsaacAgentPair={seed=-7,run_id="plate-return",policy="v3",finish=finish,plate_exit_revision=revision}
        events={}
        start(false)
        for i=1,35 do hooks[3]() end
        local right=hooks[8](nil,collider,InputHook.GET_ACTION_VALUE,ButtonAction.ACTION_RIGHT)
        IsaacAgentPair.stop()
        return right
    end
    local name="visible-plate-exit-v1"
    assert(trial(nil,3,1)==0 and trial("unknown",3,1)==0)
    assert(trial(name,3,1)==1)
    assert(trial(name,0,1)==0 and trial(name,3,0)==0)
    function player:GetNumKeys() return 2 end
    openDoor.TargetRoomType=RoomType.ROOM_TREASURE
    openDoor.IsLocked=function() return true end
    openDoor.IsOpen=function() return false end
    assert(trial(name,3,1)==1,"affordable visible treasure door")
    function player:GetNumKeys() return 0 end
    assert(trial(name,3,1)==0,"do not route to a locked door without keys")
    print("OK: plate path requires explicit activation, a pressed switch and retracted spikes")
end

include=oldInclude
dofile("benchmark/run_mod/main.lua")
-- Cross into a dead end while another branch remains visible behind us.
-- The initial route out fails. Check that a changed position can recover it.
do
    local left={Position=Vector(0,120),TargetRoomType=1,IsLocked=function() return false end,IsOpen=function() return true end}
    local right={Position=Vector(240,120),TargetRoomType=1,IsLocked=left.IsLocked,IsOpen=left.IsOpen}
    local branch={Position=Vector(120,40),TargetRoomType=5,IsLocked=left.IsLocked,IsOpen=left.IsOpen}
    room.GetGridEntity=function() return nil end
    room.GetDoor=function(_,slot)
        if roomId==85 then
            if slot==2 then return right elseif slot==1 then return branch end
        elseif slot==0 then return left end
    end
    local function trial(enabled,reopens,flame)
        roomId=85
        player.Position=Vector(200,120)
        IsaacAgentPair={seed=-7,run_id="return",policy="v3",finish=finish,navigation_revision=v8,
            plate_exit_revision=enabled and "visible-plate-exit-v1" or nil}
        events={}
        room.CheckLine=function() return true end
        start(false)
        hooks[3]()
        roomId=86
        player.Position=Vector(40,120)
        hooks[2]()
        player.Position=Vector(160,120)
        room.CheckLine=function() return false end
        hooks[3]()
        player.Position=Vector(120,120)
        if flame then
            EntityType.ENTITY_FIREPLACE=33
            local fire={Type=33,Index=55,Variant=flame,HitPoints=4,Visible=true,
                Color=enemy.Color,GetSprite=enemy.GetSprite,IsActiveEnemy=function() return false end,
                Position=Vector(80,120),PositionOffset=Vector(0,0)}
            Isaac.GetRoomEntities=function() return {fire} end
            hooks[3]()
            local firing=hooks[8](nil,collider,InputHook.GET_ACTION_VALUE,ButtonAction.ACTION_SHOOTLEFT)
            assert(firing==((enabled and flame==0) and 1 or 0),"only the visible ordinary flame")
            Isaac.GetRoomEntities=function() return {} end
        end
        room.CheckLine=function() return reopens end
        for t=1,145 do hooks[3]() end
        local count=0
        for _,e in ipairs(events) do
            if e.event=="door_retry" and e.reason=="open_return_path" then count=count+1 end
        end
        local move=hooks[8](nil,collider,InputHook.GET_ACTION_VALUE,ButtonAction.ACTION_LEFT)
        IsaacAgentPair.stop()
        return count,move
    end
    assert(trial(false,true,0)==0)
    assert(trial(true,true,0)==0,"recheck a cleared obstruction without waiting for a retry")
    assert(trial(true,true,1)==1,"leave other fire variants to normal navigation")
    assert(trial(false,true)==0)
    assert(trial(true,false)==2,"bound retries for a persistent block")
    local count,leftward=trial(true,true)
    assert(count==1 and leftward==1,"retry a visible return edge after a failed path")
    print("OK: known return edge, fresh path after relocation and bounded failures")
end
