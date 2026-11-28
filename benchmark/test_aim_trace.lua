-- From the project root: lua benchmark/test_aim_trace.lua
local trace=dofile("benchmark/room_mod/aim_trace.lua")
local s=trace.new()
local function decision(t,line,dodge) trace.decision(s,t,line,dodge) end
decision(1,false,true) -- No initial line to lose.
decision(2,true,true)
decision(3,false,false) -- Adjacent previous dodge.
trace.hit(s,3) -- Already airborne; no recovered sight line yet.
decision(4,true,false)
decision(5,false,true) -- Adjacent current dodge.
decision(6,true,false)
decision(7,false,true)
trace.hit(s,7) -- Overlapping hit latencies refer to one physical notification.
decision(8,true,false)
decision(9,false,false) -- Unassociated loss.
decision(10,true,true)
decision(11,false,false) -- Both recovery and hit are censored.
local data=trace.finish(s,12,{})
assert(data.decision_ticks==11 and data.line_ticks==5 and data.tear_hits==2)
assert(#data.episodes==4)
local e=data.episodes
assert(e[1].loss_tick==3 and e[1].hit_tick==3 and e[1].recovery_tick==4)
assert(e[2].loss_tick==5 and e[2].recovery_tick==6 and e[2].hit_tick==7)
assert(e[3].hit_id==e[2].hit_id and e[3].hit_tick==7 and e[3].recovery_tick==8)
assert(e[4].loss_tick==11 and not e[4].hit_tick and not e[4].recovery_tick and e[4].stop_tick==12)
local empty={}
assert(trace.finish(trace.new(),0,empty).episodes==empty)

-- Load the real pilot and dispatch the registered damage callback around two
-- post-update decisions and a terminal room clear. Only the firelane decisions are stubbed.
EntityType={ENTITY_PLAYER=1,ENTITY_TEAR=2,ENTITY_PROJECTILE=9}
EntityFlag={FLAG_FRIENDLY=1}
DamageFlag={DAMAGE_EXPLOSION=4,DAMAGE_LASER=8,DAMAGE_FAKE=16,DAMAGE_FIRE=32,DAMAGE_ACID=64,DAMAGE_POISON_BURN=128}
CallbackPriority={LATE=100}
ButtonAction={}
GridEntityType={}
ModCallbacks={MC_EXECUTE_CMD=1,MC_POST_GAME_STARTED=2,MC_INPUT_ACTION=3,MC_POST_UPDATE=4,MC_ENTITY_TAKE_DMG=5}
local hooks,emitted={},{}
function RegisterMod()
    return {
        AddCallback=function(_,id,cb) hooks[id]=cb end,
        AddPriorityCallback=function(_,id,priority,cb) assert(priority==CallbackPriority.LATE); hooks[id]=cb end,
    }
end
local decisions=0
function include(module)
    if module=="aim_trace" then return trace end
    if module=="firelane" then
        return {id="firelane-v1",decide=function()
            decisions=decisions+1
            if decisions==1 then return "up","right","dodge",0,0 end
            return nil,nil,"search",0,0
        end}
    end
    return {id=module}
end
package.loaded.json={EMPTY_ARRAY={},encode=function(t) emitted[#emitted+1]=t; return "{}" end}
local room={clear=false,GetGridSize=function() return 0 end,GetAliveEnemiesCount=function() return 1 end}
function room:IsClear() return self.clear end
local level={GetCurrentRoomDesc=function() return {Data={Variant=73,Name="test"}} end,
    GetStage=function() return 1 end,GetStageType=function() return 0 end}
local player={Type=1,Index=4,InitSeed=7,GetPlayerType=function() return 0 end,
    GetHearts=function() return 6 end,GetSoulHearts=function() return 0 end,IsDead=function() return false end}
function Game() return {GetRoom=function() return room end,GetLevel=function() return level end,
    GetSeeds=function() return {GetStartSeedString=function() return "test" end} end} end
Isaac={GetPlayer=function() return player end,GetTime=function() return 0 end,
    DebugString=function() end,ExecuteCommand=function() end,GetRoomEntities=function() return {} end}
dofile("benchmark/room_mod/main.lua")
local damage=hooks[ModCallbacks.MC_ENTITY_TAKE_DMG]
local target={IsActiveEnemy=function() return true end,HasEntityFlags=function() return false end}
local tear={Type=2,SpawnerEntity=player}
local source={Entity=tear}
assert(damage(nil,target,3,0,source)==nil) -- Outside combat.
hooks[ModCallbacks.MC_EXECUTE_CMD](nil,"isaacpilot","73")
local step=hooks[ModCallbacks.MC_POST_UPDATE]
for _=1,13 do step() end -- eight initial ticks, three arrival ticks, two decisions
assert(decisions==2)
assert(damage(nil,target,3,0,source)==nil)
assert(damage(nil,target,3,DamageFlag.DAMAGE_EXPLOSION,source)==nil)
assert(damage(nil,target,0,0,source)==nil)
assert(damage(nil,target,3,0,{Type=2})==nil)
assert(damage(nil,target,3,0,{Entity=player})==nil)
assert(damage(nil,target,3,0,{Entity={Type=2,Parent=player,SpawnerEntity={Type=3}}})==nil)
assert(damage(nil,target,3,0,{Entity={Type=2,SpawnerType=1,Parent=player}})==nil)
room.clear=true
step()
local final=emitted[#emitted]
assert(final.event=="end" and final.ticks==3 and final.aim_trace.decision_ticks==2)
assert(final.aim_trace.line_ticks==1 and final.aim_trace.tear_hits==2)
assert(#final.aim_trace.episodes==1 and final.aim_trace.episodes[1].hit_tick==2)
assert(not final.aim_trace.episodes[1].recovery_tick)
print("OK: loss attribution, hits, censoring, overlap and registered damage callback through combat end")
