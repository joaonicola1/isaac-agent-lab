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
        if not self:IsPositionInRoom(p,0) or self:GetGridCollisionAtPos(p) ~= 0 then return false,p end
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

-- A stationary enemy surrounded on all four sides. The player starts off-axis.
room.rocks = {}
target.Position = Vector(180,100)
local blockedCell = room:GetGridIndex(Vector(140,100))
for _,v in pairs(directions) do room.rocks[room:GetGridIndex(target.Position+v*40)] = "poop" end
player.Position = Vector(60,100)
walk,shot,mode = decide()
assert(shot == nil and mode ~= "clear_poop", "opt-out must preserve the old firing policy")
function room:PlainPoopAt(point)
    local i = self:GetGridIndex(point)
    if self.rocks[i] == "poop" then return i end
end
player.Position = Vector(60,140)
for _=1,100 do
    walk,shot,mode = decide()
    if mode == "clear_poop" then break end
    assert(walk, "align with a reachable firing lane into an enclosed enemy")
    player.Position = player.Position + directions[walk]*4
end
assert(mode == "clear_poop" and shot == "right" and not walk)
player.Position = Vector(60,100)
local search = dofile("benchmark/room_mod/short_search.lua")
local cell
walk,shot,mode,_,_,_,_,_,cell = policy.decide(room, player, {target}, {}, nil, search.chooseWithContact)
assert(cell == blockedCell and shot == "right" and mode == "clear_poop")
walk,shot,mode = decide({hostile})
assert(mode == "dodge" and walk and not shot, "a dodge preempts the obstacle shot")
local openEnemy = {Position=Vector(60,20),Size=12}
walk,shot,mode = policy.decide(room,player,{target,openEnemy},{})
assert(shot == "up" and mode == "aligned", "a clear enemy shot takes priority")
room.rocks[room:GetGridIndex(Vector(100,100))] = "rock"
walk,shot,mode = decide()
assert(not shot and mode ~= "clear_poop", "a non-poop first impact hides the poop behind it")
room.rocks[room:GetGridIndex(Vector(100,100))] = nil
room.rocks[blockedCell] = nil
walk,shot,mode = decide()
assert(mode == "aligned" and shot == "right", "shoot the enemy after the obstacle breaks")
print("OK: optional visible poop lane, repositioning, projectile and enemy priority, first impact, reopened shot")

-- Compare equal combat movement/tear rules. Only the obstacle decision changes.
room.rocks = {}
player.Position, player.TearRange, player.MaxFireDelay, player.MoveSpeed = Vector(60,100), 300, 10, 1
target.Position = Vector(140,100)
local blocker = room:GetGridIndex(Vector(100,100))
room.rocks[blocker] = "poop"
local before = table.pack(policy.decide(room,player,{target},{},nil,search.chooseWithContact))
assert(before[3] == "clear_poop" and before[2] == "right", "v1 still opens the direct lane")
room.ComparePoop = true
local function compare(projectiles)
    return table.pack(policy.decide(room,player,{target},projectiles or {},nil,search.chooseWithContact))
end
local intent = compare()
assert(intent[1] and not intent[2] and intent[10].reason == "short_detour")
assert(intent[10].direct_ticks <= intent[10].break_ticks)
-- Follow the replanned path to verify it does not oscillate as Isaac changes grid cells.
local reached = false
for _=1,100 do
    intent = compare()
    if intent[3] == "aligned" then reached = true; break end
    assert(intent[1] and not intent[9], "continue the cheaper walk")
    player.Position = player.Position + directions[intent[1]]*4
end
assert(reached, "arrive in a direct firing lane")
player.Position=Vector(60,100)
target.Position=Vector(260,100)
room.rocks[room:GetGridIndex(Vector(100,60))]="rock"
room.rocks[room:GetGridIndex(Vector(100,140))]="rock"
intent=compare()
assert(intent[2]=="right" and intent[10].reason=="costly_detour"
    and intent[10].direct_ticks>intent[10].break_ticks, "choose three shots over a longer reachable detour")
target.Position=Vector(180,100)
room.rocks={}
for _,v in pairs(directions) do room.rocks[room:GetGridIndex(target.Position+v*40)]="poop" end
intent=compare()
assert(intent[2]=="right" and intent[10].reason=="no_lane_in_budget" and not intent[10].direct_ticks)
intent=compare({hostile})
assert(intent[3]=="dodge" and intent[1] and not intent[2] and not intent[10], "preempt planning on imminent fire")
room.width,room.height,room.rocks=27,9,{}
player.Position,player.TearRange,target.Position=Vector(60,180),130,Vector(980,180)
room.ComparePoop=false
local original=compare()
room.ComparePoop=true
intent=compare()
assert(original[1]=="right" and intent[1]==original[1] and not intent[10],
    "keep the original search frontier when no useful lane lies within the local comparison budget")
print("OK: selective detour, reachable long detour, enclosure, unchanged v1, dodge priority")

-- The collision strings and relative spawn positions come from the archived near and sealed cases.
-- V2 and V3 see the same state. The mock ray tests grid cells rather than native sprite hitboxes.
local function archivedLayout(cells, startY)
    room.width,room.height,room.rocks=15,9,{}
    for i=0,#cells-1 do if cells:sub(i+1,i+1)~="0" then room.rocks[i]="rock" end end
    room.rocks[37]="poop"
    player.Position,player.Velocity=Vector(260,startY),Vector(0,0)
    player.TearRange,player.ShotSpeed,player.MaxFireDelay,player.FireDelay=260,1,10,0
    target.Position,target.Size=Vector(340,100),12
end
archivedLayout("444444444444444430000000000334430000030000034400000000000004400003000300004400000303000004430000030000034433000000000034444444444444444",140)
room.FirstHitPoop=false
local old=compare()[10]
room.FirstHitPoop=true
local priced=compare()[10]
assert(old.choice=="detour" and priced.cost_target=="first_enemy_hit")
assert(priced.direct_flight>0 and priced.break_flight>0 and priced.break_wait==33)
print("Archived near mock: "..priced.choice..", first enemy hit direct="..priced.direct_ticks..
      " break="..priced.break_ticks.." (walk="..priced.direct_walk..", turns="..priced.direct_turns..
      ", settle="..priced.direct_settle..", flight="..priced.direct_flight..")")
archivedLayout("444444444444444430000033300334430000030300034400000333300004400003000300004400000303000004430000030000034433000000000034444444444444444",100)
priced=compare()[10]
assert(priced.choice=="break" and not priced.direct_ticks and priced.break_walk==0)
assert(priced.break_ticks==priced.break_wait+priced.break_flight)
player.FireDelay=7
assert(compare()[10].break_ticks==priced.break_ticks+7,"stationary shooter waits for its current cooldown")
player.FireDelay,player.ShotSpeed=0,0.5
assert(compare()[10].break_flight>priced.break_flight,"slower tears take longer to reach the enemy")
player.ShotSpeed=1
local approaching={Position=player.Position+Vector(30,0),Velocity=Vector(-6,0)}
assert(compare({approaching})[3]=="dodge","the new cost cannot preempt a projectile dodge")


-- A visible enemy on floor can overlap the projectile boundary. Exercise the
-- entire controller, including whether the firing position planner accepts it.
GridCollisionClass.COLLISION_PIT=1
local arena=setmetatable({width=9,height=9,rocks={}},{__index=room})
function arena:IsVisiblePoint(p) return not self.hidden end
function arena:GetGridCollisionAtPos(p)
    if self:GetGridIndex(p)==self.targetCell then return self.terrain end
    return self.rocks[self:GetGridIndex(p)] and 3 or 0
end
function arena:CheckLine(a,b,kind)
    for i=0,100 do
        local p=a+(b-a)*(i/100)
        if self:GetGridCollisionAtPos(p)==3 or (kind==3 and (p-Vector(180,180)):Dot(self.unit)>=self.boundary) then
            return false,p
        end
    end
    return true
end
local shooter={Position=Vector(180,180),Velocity=Vector(0,0),TearRange=260}
local function aimAt(enemy)
    local _,shot=policy.decide(arena,shooter,{enemy},{})
    return shot
end
for direction,unit in pairs(directions) do
    local enemy={Position=shooter.Position+unit*155,Size=13}
    arena.unit,arena.boundary=unit,150
    arena.WallAim=false
    assert(not aimAt(enemy),"historical centre check must fail")
    arena.WallAim=true
    assert(aimAt(enemy)==direction,"aim at exposed target")
    arena.targetCell,arena.terrain=arena:GetGridIndex(enemy.Position),1
    assert(aimAt(enemy)==direction,"a visible enemy over a pit")
    arena.terrain=3
    assert(not aimAt(enemy),"a solid cell may not be treated as a pit")
    arena.targetCell=nil
    local cell=arena:GetGridIndex(shooter.Position+unit*120)
    arena.rocks[cell]=true
    assert(not aimAt(enemy),"rock directly before enemy")
    arena.rocks[cell]=nil
    arena.hidden=true
    assert(not aimAt(enemy),"reject offscreen endpoint")
    arena.hidden=false
    shooter.TearRange=140
    assert(not aimAt(enemy),"preserve original range")
    shooter.TearRange=260
    arena.boundary=145
    enemy.Position=enemy.Position+Vector(-unit.Y,unit.X)*11
    assert(not aimAt(enemy),"do not use the full radius for a glancing shot")
    arena.boundary=154
    assert(aimAt(enemy)==direction,"glancing shot with an exposed edge")
end
print("OK: optional wall aim in four directions, solid blockers, range, visibility and glancing contact")

local pilot={Position=Vector(180,180),Velocity=Vector(0,0),ShotSpeed=1,FireDelay=0,TearRange=240}
local field=setmetatable({width=9,height=9,rocks={}},{__index=room})
for direction,unit in pairs(directions) do
    local normal=Vector(-unit.Y,unit.X)
    local crossing={Index=9,Position=pilot.Position+unit*100+normal*30,Velocity=normal*(-3),Size=10}
    local function lead(history,tick,shot)
        return policy.lead(field,pilot,{crossing},history,tick,shot)
    end
    local one,early=lead({},1)
    assert(not early)
    local two,second=lead(one,2)
    assert(not second)
    local _,aim=lead(two,3)
    assert(aim and aim.direction==direction and aim.flight==10 and aim.miss==0)
    assert(not select(2,lead(two,3,"up")),"preserve existing shot")
    assert(not select(2,lead(two,4)),"missed observation")
    field.rocks[field:GetGridIndex(pilot.Position+unit*60)]=true
    assert(not select(2,lead(two,3)),"obstruction")
    field.rocks={}
    pilot.FireDelay=1
    assert(not select(2,lead(two,3)),"cooldown")
    pilot.FireDelay=0
    pilot.TearRange=100
    assert(not select(2,lead(two,3)),"range")
    pilot.TearRange=240
    pilot.ShotSpeed=2
    assert(not select(2,lead(two,3)),"fast tear would arrive early")
    pilot.ShotSpeed=1
    pilot.Velocity=normal*4
    assert(not select(2,lead(two,3)),"inherited lateral drift")
    pilot.Velocity=Vector(0,0)
    crossing.Velocity=normal*3
    assert(not select(2,lead(two,3)),"turn away")
    local turned=lead(one,2)
    crossing.Velocity=normal*(-3)
    assert(not select(2,lead(turned,3)),"reversal")
end
print("OK: optional lead, cooldown, movement, range, collision and visibility gaps")

local model={weights=dofile("benchmark/run_mod/run_motion.lua"),queries=0}
assert(policy.motionGain(model,1,2,1)==model.weights[1][1])
assert(policy.motionGain(model,-2,-2,1.5)==model.weights[5][2])
assert(policy.motionGain(model,5,3,15)==model.weights[9][15])
assert(model.queries==3)
local target={Index=4,Position=Vector(280,196),Velocity=Vector(0,-3),Size=10}
local function afterHistory(m,shot)
    local first=policy.lead(field,pilot,{target},{},1,nil,m)
    local second=policy.lead(field,pilot,{target},first,2,nil,m)
    return select(2,policy.lead(field,pilot,{target},second,3,shot,m))
end
assert(not afterHistory(nil))
local fake={weights={[5]={[10]=.5}},queries=0}
assert(afterHistory(fake).direction=="right" and fake.queries==1)
assert(not afterHistory(fake,"left") and fake.queries==1)
pilot.ShotSpeed=2
assert(afterHistory(fake) and fake.queries==1)
print("OK: opt-in learned lateral motion, speed fallback and shot priority")
