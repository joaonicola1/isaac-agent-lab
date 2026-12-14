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

player.Velocity=Vector(0,0)
local near={entity(50,0,-5,0)}
local function compareAim(projectiles)
    local v1move,v1shot=policy.decide(room,player,{target},projectiles,nil,search.choose)
    local v2move,v2shot,_,_,_,_,aimChanged=policy.decide(room,player,{target},projectiles,nil,search.chooseWithAim)
    assert(v1shot==v2shot and aimChanged==(v1move~=v2move),"same aim command, exact aim-change counter")
    return v1move,v2move,aimChanged
end
local v1,v2,different=compareAim(near)
assert((v1=="up" or v1=="down") and v2=="left" and different,"several safe dodges: retreat along the valid firing axis")
room.block=function(p) return p.X<109 end
v1,v2,different=compareAim(near)
assert(v1==v2 and not different,"reject the lane-preserving retreat when the path is blocked")
room.block=nil
-- Identical best line duration in the two symmetric safe dodges: deterministic V1 tie.
function room:CheckLine(from,to,mode)
    return mode~=3 or from.X>=119
end
v1,v2,different=compareAim(near)
assert(v1==v2 and not different,"a wall blocking the future tear must participate in the line test")
function room:CheckLine() return true end
local unavoidable={entity(8,0,-6,0),entity(-8,0,6,0)}
v1,v2,different=compareAim(unavoidable)
assert(v1==v2 and not different,"no fully safe path: exact V1 fallback")
v1,v2,different=compareAim({})
assert(v1==v2 and not different,"no dodge: retain ordinary navigation")
print("OK: safe reference, stay, crossfire, blocked path, contact danger, shot, swept motion, inertia")
print("OK: maintain a firing lane among safe dodges; preserve V1 for ties, obstacles and unavoidable hits")

-- Approaching body on the right, free corridor on the left. No projectile gate.
local body=entity(28,0,-4,0)
body.Size,body.CollisionDamage=10,1
local function contactChoice(projectiles)
    return search.chooseWithContact(room,player,{body},projectiles,nil,nil,nil,false)
end
local move,change,aimChanged,contactChanged=contactChoice({})
assert(move=="left" and change and not aimChanged and contactChanged,"evade an approaching body without a projectile")
body.CollisionDamage=0
move,change,aimChanged,contactChanged=contactChoice({})
assert(not move and not change and not contactChanged,"harmless enemy must not trigger fallback")
body.CollisionDamage=1
room.block=function(p) return p.X>130 or math.abs(p.Y-120)>10 end
-- Left is the only unblocked escape but runs into a projectile which is safe at rest.
move,change,aimChanged,contactChanged=contactChoice({entity(-27,0,0,0)})
assert(not move and not contactChanged,"refuse to enter unsafe projectile clearance")
room.block=nil
-- Direct integration: a fast approaching enemy is aligned far enough away for
-- normal firelane to hold position, but contact now lies inside six predicted ticks.
body.Position,body.Velocity=Vector(188,120),Vector(-10,0)
local intent=table.pack(policy.decide(room,player,{body},{},nil,search.chooseWithContact))
assert(intent.n==8 and intent[1] and intent[1]~="right" and intent[2]=="right" and intent[3]=="dodge" and intent[8])
body.Velocity=Vector(10,0)
intent=table.pack(policy.decide(room,player,{body},{},nil,search.chooseWithContact))
assert(intent[1]==nil and intent[3]=="aligned" and not intent[8],"preserve V2 when body is departing")
print("OK: imminent contact, harmless enemy, projectile-protected escape, V2 fallback and independent counter")

do
    local h=entity(80,0,0,0)
    h.CollisionDamage=1
    local function avoid(ref,projectiles)
        return search.keepDistance(room,player,{h},projectiles or {},{h},ref,policy.clearShot)
    end
    local way,changed=avoid(nil)
    assert(way=="left" and changed,"move away while keeping the firing lane")
    assert(avoid("left")=="left","already pulling back")
    assert(avoid(nil,{entity(-27,0,0,0)})~="left","do not trade distance for a projectile hit")
    room.block=function(p) return p.X<109 end
    assert(avoid(nil)~="left","no escape through walls")
    room.block=nil
    room.GetGridIndex=function(_,pos) return pos.X end
    room.HazardAt=function(_,x) return x<108 end
    assert(avoid(nil)~="left" and avoid("left")~="left","avoid exposed spikes on walkable floor")
    room.HazardAt=nil
    h.Position=Vector(300,120)
    assert(avoid("up")=="up","leave distant threats to regular combat")
    print("OK: distance respects walls, incoming projectiles and existing escapes")
end
