-- From the project root: lua benchmark/test_aim_diag.lua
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
EntityType={ENTITY_PROJECTILE=9}
local room={}
function room:IsPositionInRoom(p,m) return p.X>=m and p.Y>=m and p.X<240-m and p.Y<240-m end
function room:GetGridCollisionAtPos() return 0 end
function room:CheckLine() return true end
local player={Position=Vector(120,120),Velocity=Vector(0,0),Size=10,MoveSpeed=1,TearRange=260}
local function entity(id,t,x,y,vx,vy)
    return {Index=id,InitSeed=id*10,Type=t,Variant=0,Position=Vector(x,y),Velocity=Vector(vx,vy),
            Size=4,CollisionDamage=1,ToNPC=function() return t~=9 end}
end
local diag=dofile("benchmark/room_mod/aim_diag.lua")
local search=dofile("benchmark/room_mod/short_search.lua")
local policy=dofile("benchmark/room_mod/firelane.lua")
local p,e=entity(17,9,170,120,-5,0),entity(21,50,225,120,0,0)
e.Size=12
local seen={}
diag.seen(seen,{p},4)
diag.seen(seen,{p,e},9)
local recorded
local function instrument(r,pl,en,proj,reference,shot,clearShot,refDodge)
    local function observe(...)
        recorded=diag.override(r,pl,en,proj,seen,{},reference,shot,...)
    end
    return search.chooseWithAim(r,pl,en,proj,reference,shot,clearShot,refDodge,observe)
end
local function get(f,projs)
    return table.pack(policy.decide(room,player,{e},projs,nil,f))
end
local before,after=get(search.chooseWithAim,{p}),get(instrument,{p})
assert(before.n==after.n)
for i=1,before.n do assert(before[i]==after[i],"diagnostic changed control") end
assert(recorded and recorded.v2.move=="left" and recorded.v1.move~=recorded.v2.move)
assert(recorded.v2.line_rank>recorded.v1.line_rank and recorded.v2.projectile_clearance>5)
assert(recorded.v2.projectile_id=="17:170" and recorded.v2.contact_id=="21:210")
assert(recorded.projectiles[1].first_seen_tick==4 and recorded.enemies[1].first_seen_tick==9)
assert(not recorded.v2.blocked and recorded.v2.aim_safe and not recorded.v2.edge_near)
recorded=nil
get(instrument,{})
assert(not recorded,"regular decisions must not produce override records")
local hit=diag.damage(player,1,0,{Entity=p},seen)
assert(hit.source.kind=="projectile" and hit.source.id=="17:170" and hit.source.first_seen_tick==4)
assert(diag.damage(player,1,2,{Entity=e},seen).source.kind=="npc")
assert(diag.damage(player,1,2,nil,seen).source.kind=="unavailable")
print("OK: real V2 override, unchanged choices, path margins, observation age and source classification")
