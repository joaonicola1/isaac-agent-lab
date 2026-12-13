-- From the project root: lua benchmark/test_short_search.lua
local vec={}
vec.__index=vec
function Vector(x,y) return setmetatable({X=x,Y=y},vec) end
function vec.__sub(a,b) return Vector(a.X-b.X,a.Y-b.Y) end
function vec.__add(a,b) return Vector(a.X+b.X,a.Y+b.Y) end
function vec.__mul(a,s) return Vector(a.X*s,a.Y*s) end
function vec:Dot(b) return self.X*b.X+self.Y*b.Y end
function vec:LengthSquared() return self:Dot(self) end
function vec:Length() return math.sqrt(self:LengthSquared()) end
GridCollisionClass={COLLISION_NONE=0}
local room={}
function room:IsPositionInRoom(p,m) return p.X>=m and p.Y>=m and p.X<240-m and p.Y<240-m end
function room:GetGridCollisionAtPos(p) return self.block and self.block(p) and 1 or 0 end
function room:CheckLine() return true end
local player={Position=Vector(120,120),Velocity=Vector(0,0),MoveSpeed=1,Size=10,TearRange=260}
local function entity(dx,dy,vx,vy)
    return {Position=player.Position+Vector(dx,dy),Velocity=Vector(vx,vy),Size=4}
end
local search=dofile("benchmark/room_mod/short_search.lua")
local policy=dofile("benchmark/room_mod/firelane.lua")
local function choose(projectiles,reference,enemies)
    return search.choose(room,player,enemies or {},projectiles,reference)
end

local action,changed=choose({entity(100,0,5,0)},"down")
assert(action=="down" and not changed,"a departing distant projectile must not change navigation")
local ring={entity(20,0,0,0),entity(-20,0,0,0),entity(0,20,0,0),entity(0,-20,0,0)}
action,changed=choose(ring,"right")
assert(not action and changed,"stay is a valid intervention")
action,changed=choose(ring,nil)
assert(not action and not changed,"already safe at rest")
local cross={entity(36,0,-7,0),entity(0,28,0,-3)}
action,changed=choose({cross[1]},"down")
assert(action=="down" and not changed,"the second projectile must affect the comparison")
action,changed=choose(cross,"down")
assert(action=="up" or action=="left" or action=="right","avoid the second projectile")
assert(changed)
local headOn={entity(36,0,-7,0)}
room.block=function(p) return p.Y<109 end
action,changed=choose(headOn,nil)
assert(action=="down" and changed,"reject a blocked escape to the top")
room.block=nil
local enemy=entity(0,-18,0,0)
enemy.Size,enemy.CollisionDamage=10,1
action,changed=choose(headOn,"up",{enemy})
assert(action=="down" and changed,"avoid immediate contact damage on a projectile dodge")

local target=entity(105,0,0,0)
target.Size=12
local a,s,m,r,q,c=policy.decide(room,player,{target},{},nil,search.choose)
assert(a==nil and s=="right" and m=="aligned" and r==0 and q==0 and not c)
-- A one-tick fast crossing has safe endpoints and an unsafe interior.
action,changed=choose({entity(100,0,-60,0)},nil)
assert(changed and (action=="up" or action=="down"),"use swept distances")
player.Velocity=Vector(0,4)
action,changed=choose({entity(0,24,0,0)},"down")
assert(changed and action~="down","carry initial velocity into the rollout")
print("OK: safe reference, stay, crossfire, blocked path, contact danger, shot, swept motion, inertia")
