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
function include(name)
    if name=="run_settings" then return "driver" end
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
    GetGridCollisionAtPos=function() return 0 end,IsPositionInRoom=function() return true end}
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
