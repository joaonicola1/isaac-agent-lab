-- Run from the repository root. Local S3 captures are optional checks.
local breach=dofile("benchmark/run_mod/run_breach.lua")
local nav=dofile("benchmark/run_mod/run_nav.lua")
local vec={}
vec.__index=vec
function Vector(x,y) return setmetatable({X=x,Y=y},vec) end
function vec.__sub(a,b) return Vector(a.X-b.X,a.Y-b.Y) end
function vec:LengthSquared() return self.X*self.X+self.Y*self.Y end
GridCollisionClass={COLLISION_NONE=0}
TrinketType={TRINKET_SHORT_FUSE=1}
CollectibleType={}
local room={cells={},types={},width=15,size=135}
function room:GetGridSize() return self.size end
function room:GetGridWidth() return self.width end
function room:GetGridIndex(p) return math.floor(p.X/40)+math.floor(p.Y/40)*self.width end
function room:GetGridPosition(i) return Vector(20+40*(i%self.width),20+40*math.floor(i/self.width)) end
function room:IsPositionInRoom(p)
    local i=self:GetGridIndex(p)
    return self.cells[i]~=nil
end
function room:GetGridCollisionAtPos(p) return self.cells[self:GetGridIndex(p)] end
function room:HazardAt() return false end
function room:PlainRock(i) return self.types[i]==2 and self.cells[i]==3 end
function room:BlastFeature(i) return self.types[i]==5 or self.types[i]==12 end
function room:CheckLine(a,b)
    local x,y=self:GetGridIndex(a),self:GetGridIndex(b)
    if self.cells[x]~=0 or self.cells[y]~=0 then return false end
    if not self.mask then return true end
    local bits={[-1]=1,[1]=2,[-self.width]=4,[self.width]=8}
    return self.mask[x] & bits[y-x] ~= 0
end
local path="benchmark/captures/2026-11-28-reteste-placa-67/observed_grid.json"
local file=io.open(path)
local captured=file~=nil
local origin=22
if file then
    local capture=file:read("*a"); file:close()
    local function field(key) return assert(capture:match('"'..key..'"%s*:%s*"([^"]+)"')) end
    local cells,mask=field("collision_cells"),field("ground_edges")
    room.mask={}
    for i=0,#cells-1 do
        room.cells[i]=tonumber(cells:sub(i+1,i+1),16)
        room.mask[i]=tonumber(mask:sub(i+1,i+1),16)
    end
    for i,kind in field("features"):gmatch("(%d+):(%d+):%d+:%d+") do room.types[tonumber(i)]=tonumber(kind) end
else
    for i=0,room.size-1 do room.cells[i]=0 end
    for i=8,room.size-1,15 do room.cells[i]=3 end
    room.types[68]=2
    room.cells[53],room.types[53]=3,5
    origin=69
end
local target=room:GetGridPosition(67)
local plan=assert(breach.plan(room,room:GetGridPosition(origin),target))
assert(plan.risk and plan.chain_size>0 and plan.steps>=3 and room:PlainRock(plan.rock))
print(string.format("Rock=%d drop=%d beyond=%d escape=%d steps=%d gap=%.1f chain=%d",
    plan.rock,plan.drop,plan.beyond,plan.escape,plan.steps,math.sqrt(plan.gap),plan.chain_size))
local player={Position=room:GetGridPosition(plan.drop),Velocity=Vector(0,0),MoveSpeed=1,bombs=1}
function player:GetNumBombs() return self.bombs end
function player:HasGoldenBomb() return false end
function player:HasTrinket() return false end
function player:HasCollectible() return false end
function player:GetEffects() return {HasCollectibleEffect=function() return false end} end
local events={}
local ctx={room=room,nav=nav,player=player,target=target,hp=5,session={},tick=10,liveBomb=false,
    note=function(e) events[#events+1]=e end}
-- S3 offsets were approximately -7 to +9 around the target. This
-- illustrative inertia model reproduces crossing the centre in both directions.
-- It is a controller regression, not a fit to the game's friction coefficients.
local center=room:GetGridPosition(plan.drop)
local function movingTrial(brake)
    local sim={room=room,nav=nav,player=player,target=target,hp=6,session={},liveBomb=false,brake=brake,
        note=function() end}
    local y,v=-8.7,4.8
    local xOffset=captured and 0.3 or -0.3
    local inputs,stops,crossed,maxY,minY=0,0,false,-math.huge,math.huge
    for tick=1,100 do
        sim.tick=tick
        player.Position,player.Velocity=Vector(center.X+xOffset,center.Y+y),Vector(0,v)
        local _,walk,pressed,phase=breach.tick(sim)
        if pressed then
            assert(math.abs(v)<=0.5 and room:GetGridIndex(player.Position)==plan.drop and phase=="plate_bomb_input")
            inputs=inputs+1
            sim.liveBomb=true
        end
        if inputs==0 then
            if phase=="plate_bomb_settle" then stops=stops+1 end
            local input=walk=="up" and -1 or walk=="down" and 1 or 0
            v=math.min(8,math.max(-8,v*(input==0 and 0.75 or 0.8)+6*input))
            crossed=crossed or y*(y+v)<0
            y=y+v
            minY,maxY=math.min(y,minY),math.max(y,maxY)
        end
    end
    return inputs,stops,crossed,minY,maxY
end
local old,_,crossed,low,high=movingTrial(false)
assert(old==0 and crossed and low < -6 and high > 6,"V4 misses the release band repeatedly")
local count,stops,brakedAcross=movingTrial(true)
assert(count==1 and stops>1 and brakedAcross,"V5 coasts across centre, settles and deploys exactly once")
-- The recorded positions are held fixed here. This checks pose eligibility;
-- the synthetic trial above separately checks the response to changed commands.
local posePath="benchmark/captures/2026-11-28-placa-bomba-carga/position.csv"
local function firstEligibleSample(brake)
    local csv=assert(io.open(posePath))
    csv:read("*l")
    local data={room=room,nav=nav,player=player,target=target,hp=6,session={},liveBomb=false,brake=brake,note=function() end}
    local started=false
    for row in csv:lines() do
        local frame,x,y,vx,vy,dist=row:match("^([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),([^,]+)")
        started=started or tonumber(dist)<20
        if started then
            data.tick=tonumber(frame)
            player.Position,player.Velocity=Vector(center.X+tonumber(x)-440,center.Y+tonumber(y)-280),Vector(tonumber(vx),tonumber(vy))
            local _,_,pulse=breach.tick(data)
            if pulse then
                csv:close()
                return data.tick,tonumber(dist),math.sqrt(player.Velocity:LengthSquared())
            end
        end
    end
    csv:close()
end
local poses=captured and io.open(posePath)
if poses then
    poses:close()
    assert(not firstEligibleSample(false),"no recorded sample meets V4's coincident conditions")
    local frame,dist,speed=firstEligibleSample(true)
    assert(frame and dist>4 and dist<16 and speed<=0.5,"V5 admits a verified off-centre pose recorded by Isaac")
    print(string.format("Recorded S3 pose eligible in V5: frame=%d centre distance=%.3f speed=%.3f",frame,dist,speed))
end
-- A settled position can be in the correct cell but too far from the rock.
player.Position,player.Velocity=Vector(center.X+9,center.Y),Vector(0,0)
local safety={room=room,nav=nav,player=player,target=target,hp=6,session={},liveBomb=false,brake=true,tick=1,
    note=function() end}
local _,align,pressed=breach.tick(safety)
assert(align=="left" and not pressed and not safety.session.spent,"recenter when actual rock range fails")
local originalCheck=room.CheckLine
room.CheckLine=function(self,a,b)
    if a==player.Position then return false end
    return originalCheck(self,a,b)
end
player.Position=Vector(center.X,center.Y+2)
_,align,pressed=breach.tick(safety)
assert(not pressed and not safety.session.spent,"recheck the actual first retreat segment")
room.CheckLine=originalCheck
player.Position,player.Velocity=center,Vector(0,0)
print("OK: V4 reproduces oscillation; V5 brakes, checks actual rock and escape, emits one input")
assert(not breach.tick(ctx) and not ctx.session.spent,"risk requires three full hearts")
ctx.hp=6
local active,walk,bomb=breach.tick(ctx)
assert(active and walk and bomb and ctx.session.spent,"emit one ordinary bomb input")
player.bombs=0; ctx.tick=11; ctx.liveBomb=true
active,walk,bomb=breach.tick(ctx)
assert(active and walk and not bomb and events[#events]=="plate_bomb_seen")
player.Position=room:GetGridPosition(plan.escape)
ctx.tick=65; ctx.liveBomb=false; room.cells[plan.rock]=0; room.types[plan.rock]=nil; room.mask=nil
assert(not breach.tick(ctx) and events[#events]=="plate_breach_open")
local _,connected=nav.path(room,player.Position,target)
assert(connected,"removing the selected rock connects Isaac to plate 67")
player.bombs=1
assert(not breach.tick(ctx),"never request a second bomb in this room")

-- A safe opening, no opening, insufficient room to retreat, and already walkable.
room.cells,room.types={},{}
for i=16,118 do
    if i%15>0 and i%15<14 then room.cells[i]=0 end
end
for i=22,112,15 do room.cells[i]=3 end
room.types[67]=2
local from=room:GetGridPosition(66)
target=room:GetGridPosition(68)
assert(not breach.plan(room,from,target).risk,"prefer ordinary isolated rock")
room.types[67]=nil
assert(not breach.plan(room,from,target),"indestructible barrier")
room.types[67]=2
room.cells[51],room.cells[81],room.cells[65]=3,3,3
assert(not breach.plan(room,from,target),"accessible drop but no retreat")
room.cells[67]=0
assert(not breach.plan(room,from,target),"do not spend when the plate is accessible")
print("OK: accepted chain risk, verified one-rock opening, expenditure, retreat, safe/blocked cases")
