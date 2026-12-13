-- From the project root: lua benchmark/test_firelane.lua
local vec = {}
vec.__index = vec
function Vector(x, y) return setmetatable({X=x,Y=y}, vec) end
function vec.__sub(a,b) return Vector(a.X-b.X,a.Y-b.Y) end
function vec.__add(a,b) return Vector(a.X+b.X,a.Y+b.Y) end
function vec.__mul(a,s) return Vector(a.X*s,a.Y*s) end
function vec:Dot(b) return self.X*b.X+self.Y*b.Y end
function vec:LengthSquared() return self:Dot(self) end
function vec:Length() return math.sqrt(self:LengthSquared()) end
GridCollisionClass = {COLLISION_NONE=0}

local room = {rocks={}, width=7, height=5}
function room:GetGridWidth() return self.width end
function room:GetGridSize() return self.width * self.height end
function room:GetGridIndex(p) return math.floor(p.X/40)+self.width*math.floor(p.Y/40) end
function room:GetGridPosition(i) return Vector(i%self.width*40+20,math.floor(i/self.width)*40+20) end
function room:IsPositionInRoom(p, margin)
    return p.X >= margin and p.Y >= margin and p.X < 40*self.width-margin and p.Y < 40*self.height-margin
end
function room:GetGridCollisionAtPos(p) return self.rocks[self:GetGridIndex(p)] and 1 or 0 end
function room:CheckLine(a,b)
    for i=0,100 do
        local p = a+(b-a)*(i/100)
        if not self:IsPositionInRoom(p,0) or self:GetGridCollisionAtPos(p) ~= 0 then return false end
    end
    return true
end

local policy = dofile("benchmark/room_mod/firelane.lua")
local player = {Position=Vector(60,100),Velocity=Vector(0,0),TearRange=240}
local target = {Position=Vector(220,100), Size=12}
local function decide(projectiles) return policy.decide(room, player, {target}, projectiles or {}) end
local walk, shot, mode = decide()
assert(walk == nil and shot == "right" and mode == "aligned")
local hostile = {Position=Vector(100,100), Velocity=Vector(-6,0)}
walk, shot, mode = decide({hostile})
assert((walk=="up" or walk=="down") and shot=="right" and mode=="dodge")
local gate = dofile("benchmark/room_mod/threat_gate.lua")
assert(gate.isThreat(Vector(0,20), Vector(0,-8)))
assert(not gate.isThreat(Vector(20,23), Vector(-3,0)))
local grazing = {Position=Vector(80,123), Velocity=Vector(-3,0)}
walk, shot, mode = decide({grazing})
assert(walk and shot == "right" and mode == "dodge")
local rejected, queries
walk, shot, mode, rejected, queries = policy.decide(room, player, {target}, {grazing}, gate.isThreat)
assert(not walk and shot == "right" and mode == "aligned" and rejected == 1 and queries == 1)
walk, shot, mode, rejected, queries = policy.decide(room, player, {target}, {grazing}, function() return true end)
assert(walk and mode == "dodge" and rejected == 0 and queries == 1)
walk, shot, mode, rejected, queries = decide({grazing})
assert(walk and mode == "dodge" and rejected == 0 and queries == 0)
local imminent = {Position=Vector(68,100), Velocity=Vector(-4,0)}
walk, shot, mode, rejected, queries = policy.decide(room, player, {target}, {imminent}, function() return false end)
assert(walk and shot == "right" and mode == "dodge" and rejected == 0 and queries == 0)
player.TearRange = 130
walk, shot, mode = decide()
assert(walk == "right" and not shot and mode=="reposition")
player.TearRange = 240
room.rocks[room:GetGridIndex(Vector(100,100))]=true
local directions = {up=Vector(0,-1),down=Vector(0,1),left=Vector(-1,0),right=Vector(1,0)}
local arrived = false
for i=1,150 do
    walk, shot, mode = decide()
    if i == 1 then assert((walk == "up" or walk == "down") and not shot) end
    if mode == "aligned" then arrived = true; break end
    assert(walk and mode == "reposition", "no route around rock")
    local nextPos = player.Position+directions[walk]*4
    assert(room:CheckLine(player.Position,nextPos), "walking into rock")
    player.Position = nextPos
end
assert(arrived, "failed to reach a clear shooting lane")
player.Position = Vector(20,20)
room.rocks[1],room.rocks[room.width]=true,true
walk,shot,mode=decide()
assert(not walk and not shot and mode=="search","must not walk through disconnected cells")
print("OK: aligned, dodge with shot, limited range, obstacle detour, disconnected room")
