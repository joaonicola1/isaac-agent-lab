-- From project root: lua benchmark/test_run_chests.lua
local loot=dofile("benchmark/run_mod_v2/run_chests.lua")
local nav=dofile("benchmark/run_mod_v2/run_nav.lua")
local vec={}
vec.__index=vec
function Vector(x,y) return setmetatable({X=x,Y=y},vec) end
function vec.__sub(a,b) return Vector(a.X-b.X,a.Y-b.Y) end
function vec:LengthSquared() return self.X*self.X+self.Y*self.Y end
GridCollisionClass={COLLISION_NONE=0}
PickupVariant={PICKUP_CHEST=50,PICKUP_LOCKEDCHEST=60}
ChestSubType={CHEST_CLOSED=1,CHEST_OPENED=0}
TrinketType={TRINKET_PAPER_CLIP=5,TRINKET_SHORT_FUSE=133}
BombVariant={BOMB_NORMAL=0}
CollectibleType={COLLECTIBLE_MR_MEGA=1,COLLECTIBLE_BOMBER_BOY=2,COLLECTIBLE_ROCKET_IN_A_JAR=3,
    COLLECTIBLE_SCATTER_BOMBS=4,COLLECTIBLE_FAST_BOMBS=5,COLLECTIBLE_REMOTE_DETONATOR=6}

local room={width=9,height=7,cells={},unsafe=false}
function room:GetGridWidth() return self.width end
function room:GetGridSize() return self.width*self.height end
function room:GetGridIndex(p) return math.floor(p.X/40)+self.width*math.floor(p.Y/40) end
function room:GetGridPosition(i) return Vector(20+(i%self.width)*40,20+math.floor(i/self.width)*40) end
function room:IsPositionInRoom(p) return p.X>=0 and p.Y>=0 and p.X<self.width*40 and p.Y<self.height*40 end
function room:GetGridCollisionAtPos(p) return self.cells[self:GetGridIndex(p)] and 1 or 0 end
function room:CheckLine(a,b)
    for n=0,8 do
        local p=Vector(a.X+(b.X-a.X)*n/8,a.Y+(b.Y-a.Y)*n/8)
        if self:GetGridCollisionAtPos(p)~=0 then return false end
    end
    return true
end
function room:PlainRock(i) return self.cells[i]=="rock" end
function room:HazardAt(i) return self.cells[i]=="hazard" end
function room:BlastUnsafe() return self.unsafe end
local function id(x,y) return x+room.width*y end
local player={keys=1,bombs=1,MoveSpeed=1,Position=room:GetGridPosition(id(4,3)),Velocity=Vector(0,0)}
function player:GetNumKeys() return self.keys end
function player:GetNumBombs() return self.bombs end
function player:HasGoldenKey() return self.golden or false end
function player:HasGoldenBomb() return false end
function player:HasTrinket(id) return id==self.trinket end
function player:GetBombVariant() error("must not call unstable native bomb-variant API") end
function player:GetBombFlags() error("must not query native bomb flags for this policy") end
function player:GetEffects() return {HasCollectibleEffect=function(_,id) return player.effect==id end} end
function player:HasCollectible(i) return i==self.item end
local chest={Price=0,Index=123,Variant=60,SubType=1,Position=room:GetGridPosition(id(6,3))}
local events={}
local function start()
    return {room=room,nav=nav,player=player,chests={chest},bombs={},tick=0,clear=true,canBomb=true,
        session={spent={},skipped={}},log=function(e) events[#events+1]=e end}
end
local ctx=start()
local ok,direction,bomb,mode=loot.tick(ctx)
assert(ok and direction=="right" and not bomb and mode=="chest_approach","walk directly to accessible golden chest")
player.keys=0
assert(not loot.eligible(chest,player),"cannot open locked chest without key")
player.golden=true
assert(loot.eligible(chest,player),"golden key is valid")
player.golden=false
chest.Variant=50
assert(loot.eligible(chest,player),"ordinary chest requires no key")
chest.Variant=51
assert(not loot.eligible(chest,player),"ignore stone/spiked/mimic variants")
chest.Variant=60
player.keys=1
local rock=id(5,3)
for y=0,6 do room.cells[id(5,y)]="wall" end
assert(not loot.tick(start()),"indestructible wall must not spend a bomb")
room.cells[rock]="rock"
player.item=1
assert(not loot.tick(start()),"nonstandard bomb")
player.item=nil
player.effect=1
assert(not loot.tick(start()),"temporary bomb modifier")
player.effect=nil
player.trinket=TrinketType.TRINKET_SHORT_FUSE
assert(not loot.tick(start()),"short fuse makes the precomputed retreat unreliable")
player.trinket=nil
room.unsafe=true
assert(not loot.tick(start()),"nearby explosive hazard")
room.unsafe=false
local old=room.cells
room.cells=setmetatable({[id(3,3)]="wall",[id(4,4)]="wall",[id(4,2)]="wall"},{__index=old})
assert(not loot.tick(start()),"refuse without escape route")
room.cells=old
ctx=start()
ok,direction,bomb,mode=loot.tick(ctx)
assert(ok and bomb and mode=="chest_bomb","press once for a rock whose removal connects both sides")
local escape=ctx.session.task.plan.escape
player.bombs=0
ctx.tick=1
ctx.bombs={true}
ok,direction,bomb,mode=loot.tick(ctx)
assert(ok and direction and not bomb and mode=="chest_retreat","retreat while virtual bomb is present")
player.Position=escape
ctx.tick=46
room.cells[rock]=nil
ctx.bombs={}
ok,direction,bomb,mode=loot.tick(ctx)
assert(ok and direction and not bomb and mode=="chest_approach","recheck path and approach after explosion")
chest.SubType=0
assert(not loot.tick(ctx) and events[#events]=="chest_opened","opened state verified")
chest.SubType=1
room.cells[rock]="rock"
ctx.session.skipped={}
player.bombs=1
assert(not loot.tick(ctx),"persist expenditure across room revisits")
print("OK: direct access, required key, free chest, danger, single-rock connectivity, escape, verified opening, single spend")
