-- One ordinary bomb for a visible compulsory floor switch. Coordinates are Isaac world units.
local breach={id="visible-plate-breach-v4",brakeId="visible-plate-brake-v5"}
local axes={{1,0},{-1,0},{0,1},{0,-1}}

local function standardBomb(p)
    if p:GetNumBombs()<=0 then return false end
    if p.MoveSpeed<0.95 or p:HasTrinket(TrinketType.TRINKET_SHORT_FUSE) then return false end
    -- This engine's native bomb-variant query can terminate the game process.
    -- Check known equipment and temporary effects that change the planned escape.
    local effects=p:GetEffects()
    for _,id in ipairs({CollectibleType.COLLECTIBLE_MR_MEGA, CollectibleType.COLLECTIBLE_BOMBER_BOY,
        CollectibleType.COLLECTIBLE_ROCKET_IN_A_JAR, CollectibleType.COLLECTIBLE_SCATTER_BOMBS,
        CollectibleType.COLLECTIBLE_FAST_BOMBS, CollectibleType.COLLECTIBLE_REMOTE_DETONATOR,
        CollectibleType.COLLECTIBLE_BOBBY_BOMB, CollectibleType.COLLECTIBLE_BOBS_CURSE,
        CollectibleType.COLLECTIBLE_HOT_BOMBS, CollectibleType.COLLECTIBLE_BUTT_BOMBS,
        CollectibleType.COLLECTIBLE_SAD_BOMBS, CollectibleType.COLLECTIBLE_STICKY_BOMBS,
        CollectibleType.COLLECTIBLE_NANCY_BOMBS, CollectibleType.COLLECTIBLE_BLOOD_BOMBS,
        CollectibleType.COLLECTIBLE_BRIMSTONE_BOMBS, CollectibleType.COLLECTIBLE_GHOST_BOMBS}) do
        if p:HasCollectible(id) or effects:HasCollectibleEffect(id) then return false end
    end
    return true
end
local function near(a,b,r) return (a-b):LengthSquared()<=r*r end
local function neighbour(room,i,a)
    local w=room:GetGridWidth()
    local j=i+a[1]+a[2]*w
    if j>=0 and j<room:GetGridSize() and j%w==i%w+a[1] then return j end
end
local function free(room,i)
    if not i then return false end
    local pos=room:GetGridPosition(i)
    return room:IsPositionInRoom(pos,10) and room:GetGridCollisionAtPos(pos)==GridCollisionClass.COLLISION_NONE
        and not room:HazardAt(i)
end
local function edge(room,i,j)
    return free(room,j) and room:CheckLine(room:GetGridPosition(i),room:GetGridPosition(j),0,0,false,false)
end
local function component(room,origin)
    local queue,seen,head={origin},{[origin]=true},1
    while head<=#queue do
        local i=queue[head]; head=head+1
        for _,a in ipairs(axes) do
            local j=neighbour(room,i,a)
            if not seen[j] and edge(room,i,j) then seen[j]=true; queue[#queue+1]=j end
        end
    end
    return seen,queue
end
-- Conservative proximity model. Real reactions depend on the game and the shape of each explosion.
local function chain(room,origin,hazards)
    local sources,seen,head={origin},{},1
    while head<=#sources do
        local p=sources[head]; head=head+1
        for _,i in ipairs(hazards) do
            local q=room:GetGridPosition(i)
            if not seen[i] and near(p,q,120) then seen[i]=true; sources[#sources+1]=q end
        end
    end
    return sources,seen
end
local function retreat(room,drop,hazards)
    local sources=chain(room,room:GetGridPosition(drop),hazards)
    local best
    for _,a in ipairs(axes) do
        local i=drop
        for count=1,4 do
            local j=neighbour(room,i,a)
            if not edge(room,i,j) then break end
            i=j
            if count>=3 then
                local pos=room:GetGridPosition(i)
                local gap=math.huge
                for _,p in ipairs(sources) do gap=math.min(gap,(pos-p):LengthSquared()) end
                if not best or gap>best.gap then
                    best={drop=drop,escape=i,gap=gap,chain_size=#sources-1,steps=count}
                end
            end
        end
    end
    return best
end
function breach.plan(room,from,target)
    local start,goal=room:GetGridIndex(from),room:GetGridIndex(target)
    if not free(room,start) or not free(room,goal) then return end
    local side,queue=component(room,start)
    if side[goal] then return end
    local island=component(room,goal)
    local hazards={}
    for i=0,room:GetGridSize()-1 do
        if room:BlastFeature(i) then hazards[#hazards+1]=i end
    end
    local best
    for _,drop in ipairs(queue) do
        for _,a in ipairs(axes) do
            local rock=neighbour(room,drop,a)
            if rock and room:PlainRock(rock) then
                for _,b in ipairs(axes) do
                    local beyond=neighbour(room,rock,b)
                    if island[beyond] then
                        local candidate=retreat(room,drop,hazards)
                        if candidate then
                            candidate.rock,candidate.beyond=rock,beyond
                            candidate.risk=candidate.chain_size>0
                            if not best or (best.risk and not candidate.risk) or
                                (best.risk==candidate.risk and (candidate.gap>best.gap or
                                (candidate.gap==best.gap and candidate.chain_size<best.chain_size))) then
                                best=candidate
                            end
                        end
                        break
                    end
                end
            end
        end
    end
    return best
end
-- Check the settled position as well as the grid-centre plan. 44 is the
-- original maximum placement distance (40-unit adjacency plus V4's 4-unit tolerance).
local function validDrop(room,pos,plan)
    local center,rock,refuge=room:GetGridPosition(plan.drop),room:GetGridPosition(plan.rock),room:GetGridPosition(plan.escape)
    if room:GetGridIndex(pos)~=plan.drop or room:GetGridCollisionAtPos(pos)~=GridCollisionClass.COLLISION_NONE
        or not near(pos,rock,44) then return false end
    local first=room:GetGridPosition(plan.drop+(plan.escape-plan.drop)//plan.steps)
    if not room:CheckLine(pos,first,0,0,false,false) then return false end
    local hazards={}
    for i=0,room:GetGridSize()-1 do
        if room:BlastFeature(i) then hazards[#hazards+1]=i end
    end
    local _,expected=chain(room,center,hazards)
    local sources,actual=chain(room,pos,hazards)
    for i in pairs(actual) do if not expected[i] then return false end end
    for _,source in ipairs(sources) do
        if (refuge-source):LengthSquared()<plan.gap then return false end
    end
    return true
end

local function brakeAtDrop(c,t,drop)
    local p,r=c.player,c.room
    if r:GetGridIndex(p.Position)~=t.plan.drop or not near(p.Position,drop,16) then
        t.braking=false
    elseif not t.braking and near(p.Position,drop,t.recenter and 3 or 12) then
        t.braking=true
    end
    if not t.braking then return "position" end
    if p.Velocity:LengthSquared()>0.25 then return "settle" end
    if validDrop(r,p.Position,t.plan) then return "ready" end
    -- Nudge toward the centre, then coast again. Keep the narrow capture
    -- radius for this correction so the same off-centre stop cannot re-latch.
    t.braking,t.recenter=false,true
    return "position"
end
-- Called only for a room with closed exits, a raised ordinary plate, and no visible hostiles.
function breach.tick(c)
    local s,p,r=c.session,c.player,c.room
    local t=s.task
    if t and t.phase=="retreat" then
        local elapsed=c.tick-t.at
        if not t.confirmed and (p:GetNumBombs()<t.inventory or c.liveBomb) then
            t.confirmed=true
            c.note("plate_bomb_seen",{remaining=p:GetNumBombs(),live=c.liveBomb})
        end
        if elapsed>=45 and not c.liveBomb and t.confirmed and free(r,t.plan.rock) then
            c.note("plate_breach_open",{rock=t.plan.rock,plate=t.plate})
            s.task=nil
            return false
        end
        if elapsed>120 and not c.liveBomb then
            c.note("plate_breach_stop",{reason="rock_or_spend_unconfirmed",rock=t.plan.rock})
            s.task=nil
            return false
        end
        local pos=r:GetGridPosition(t.plan.escape)
        return true,not near(p.Position,pos,5) and c.nav.axis(p.Position,pos) or nil,false,"plate_retreat"
    end
    if s.spent or c.hp<6 or c.liveBomb or not standardBomb(p) then return false end
    if not t then
        local plan=breach.plan(r,p.Position,c.target)
        if not plan then return false end
        t={plan=plan,phase="position",plate=r:GetGridIndex(c.target),at=c.tick}
        s.task=t
        c.note("plate_breach_plan",{rock=plan.rock,drop=plan.drop,beyond=plan.beyond,escape=plan.escape,plate=t.plate,
            risk=plan.risk and "chain_risk_accepted" or "ordinary_rock",chain_size=plan.chain_size,
            refuge_margin=math.sqrt(plan.gap),straight_steps=plan.steps})
    end
    local plan=t.plan
    if c.tick-t.at>240 or not r:PlainRock(plan.rock) then
        s.task=nil
        return false
    end
    local drop=r:GetGridPosition(plan.drop)
    local step,ok=c.nav.path(r,p.Position,drop)
    if not ok then s.task=nil; return false end
    if c.brake then
        local phase=brakeAtDrop(c,t,drop)
        if phase=="position" then return true,step,false,"plate_bomb_position" end
        if phase=="settle" then return true,nil,false,"plate_bomb_settle" end
    else
        if not near(p.Position,drop,4) then return true,step,false,"plate_bomb_position" end
        if p.Velocity:LengthSquared()>0.25 then return true,nil,false,"plate_bomb_settle" end
    end
    -- Recheck current geometry and resources on the sole frame requesting the normal input.
    local current=breach.plan(r,p.Position,c.target)
    if not current or current.drop~=plan.drop or current.rock~=plan.rock or current.escape~=plan.escape then s.task=nil; return false end
    s.spent,s.plate=true,t.plate
    t.phase,t.at,t.inventory="retreat",c.tick,p:GetNumBombs()
    local data={plate=t.plate,rock=plan.rock,drop=plan.drop,escape=plan.escape,bombs_before=t.inventory}
    if c.brake then
        data.x,data.y,data.speed=p.Position.X,p.Position.Y,math.sqrt(p.Velocity:LengthSquared())
        data.rock_distance=math.sqrt((p.Position-r:GetGridPosition(plan.rock)):LengthSquared())
    end
    c.note("plate_bomb_input",data)
    return true,c.nav.axis(p.Position,r:GetGridPosition(plan.escape)),true,"plate_bomb_input"
end
return breach
