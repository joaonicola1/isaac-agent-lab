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
graph[20].needsSurvey=true
local returnSlot,reason=nav.frontier(graph,21)
assert(returnSlot==0 and reason=="survey_large_room","leave the looted dead end to survey a visited scrolling room")
assert(nav.frontier(graph,20)==nil,"scout locally on return instead of re-entering the looted room")

-- A deferred revisit is only a fallback. A blocked link cannot route to it.
graph[20].deferUntil=48
assert(select(3,nav.frontier(graph,21))==nil,"finish survey before deferred visits")
graph[20].needsSurvey=false
assert(select(3,nav.frontier(graph,21))==0,"first known edge may be slot zero")
graph[21].doors[2]=2
assert(select(3,nav.frontier(graph,21))==nil,"discover normal exits first")
graph[21].doors[2]=nil
graph[21].blocked[0]=true
assert(select(3,nav.frontier(graph,21))==nil,"ignore unreachable return targets")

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
room.walls={}
local memory={cells={},edges={}}
local left=function(p) return p.X<90 end
local right=function(p) return p.X>=60 end
nav.observe(room,left,memory)
nav.observe(room,right,memory)
local remembered=nav.remembered(room,right,memory)
step,ok=nav.path(remembered,Vector(100,20),Vector(20,20))
assert(ok and step=="left","walk back to a previously observed off-screen door via known edges")
print("OK: exhausted large-room frontier and remembered visible geometry")

-- Replay the approach below an empty pedestal. Its collision is absent
-- from the floor grid, but the body cannot move through its footprint.
local arena={limit=600}
function arena:GetGridWidth() return 15 end
function arena:GetGridSize() return 135 end
function arena:GetGridPosition(i) return Vector(40+40*(i%15),120+40*math.floor(i/15)) end
function arena:GetGridIndex(p) return math.floor((p.X-20)/40)+15*math.floor((p.Y-100)/40) end
function arena:IsPositionInRoom(p) return p.X>=40 and p.X<=self.limit and p.Y>=120 and p.Y<=440 end
function arena:GetGridCollisionAtPos() return 0 end
function arena:CheckLine() return true end
local goal=Vector(320,240)
local function approach(x,y,enabled,pedestal)
    local memory,attempts=nil,0
    for tick=1,180 do
        local p=Vector(x,y)
        local step,reachable=nav.path(arena,p,goal)
        assert(reachable)
        if enabled then
            local event
            step,memory,event=nav.trapStep(arena,p,goal,10,tick,memory,step)
            if event then
                assert(tick>=46 and event.via_x<=arena.limit-10)
                attempts=attempts+1
            end
        end
        if not step then return true,attempts end
        if step=="left" then x=x-4 elseif step=="right" then x=x+4
        elseif step=="up" then y=y-4 else y=y+4 end
        if pedestal and math.abs(x-320)<24 and y<380 and y>330 then y=380 end
    end
    return false,attempts
end
for _,limit in ipairs({600,350}) do
    arena.limit=limit
    for _,x in ipairs({312,320,328}) do
        for _,y in ipairs({380,383}) do
            assert(not approach(x,y,false,true))
            local arrived,attempts=approach(x,y,true,true)
            assert(arrived and attempts==1,"walk around pedestal using a visible side")
            arrived,attempts=approach(x,y,true,false)
            assert(arrived and attempts==0,"preserve an unobstructed route")
        end
    end
end
print("OK: 12 stalled approaches, 12 detours and 12 unobstructed controls")

arena.limit=600
local memory,attempts=nil,0
for tick=1,420 do
    local direction,route,event=nav.trapStep(arena,Vector(320,380),goal,10,tick,memory,"up")
    if event then
        attempts=attempts+1
        assert(direction==(attempts==1 and "right" or "left"))
    end
    if tick==420 then assert(direction=="up") end
    memory=route
end
assert(attempts==2,"stop overriding after two stalled detours")
function arena:GetGridCollisionAtPos(p) return math.abs(p.X-320)>20 and 1 or 0 end
memory=nil
for tick=1,100 do
    local direction,route,event=nav.trapStep(arena,Vector(320,380),goal,10,tick,memory,"up")
    assert(direction=="up" and not event,"do not turn into pits or solid blocks")
    memory=route
end
