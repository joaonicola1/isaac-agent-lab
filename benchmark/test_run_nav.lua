-- From the project root: lua benchmark/test_run_nav.lua
local nav=dofile("benchmark/run_mod/run_nav.lua")
local graph={
    [20]={doors={[0]=2,[2]=1},links={},blocked={}},
}
assert(nav.frontier(graph,20)==2,"prefer a visible unvisited treasure room")
graph[20].links[2]=21
graph[21]={doors={[0]=2},links={[0]=20},blocked={}}
assert(nav.frontier(graph,21)==0,"walk back out of a dead end")
assert(nav.frontier(graph,20)==0,"explore the remaining door instead of ping-pong")
graph[20].blocked[0]=true
assert(nav.frontier(graph,20)==nil,"terminate exhausted graph search, including slot zero")

function Vector(x,y) return {X=x,Y=y} end
GridCollisionClass={COLLISION_NONE=0}
local room={walls={[1]=true}}
function room:GetGridWidth() return 3 end
function room:GetGridSize() return 9 end
function room:GetGridIndex(p) return math.floor(p.X/40)+math.floor(p.Y/40)*3 end
function room:GetGridPosition(i) return Vector(i%3*40+20,math.floor(i/3)*40+20) end
function room:IsPositionInRoom(p) return p.X>=0 and p.Y>=0 and p.X<120 and p.Y<120 end
function room:GetGridCollisionAtPos(p) return self.walls[self:GetGridIndex(p)] and 1 or 0 end
function room:CheckLine() return true end
local step,ok=nav.path(room,Vector(20,20),Vector(100,20))
assert(step=="down" and ok,"first step must detour around the obstructing rock")
room.walls[3]=true
step,ok=nav.path(room,Vector(20,20),Vector(100,20))
assert(not ok and step==nil,"unreachable pickup")
step,ok=nav.path(room,Vector(20,20),Vector(30,20))
assert(ok and step=="right","approach a pedestal within the destination tile")
print("OK: treasure priority, backtracking, blocked doors, reachable approach and grid detour")
