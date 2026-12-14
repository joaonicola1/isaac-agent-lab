local nav = {}
local axes = {{1,0},{-1,0},{0,1},{0,-1}}

function nav.axis(a,b)
    local dx,dy = b.X-a.X,b.Y-a.Y
    if math.max(math.abs(dx),math.abs(dy)) < 2 then return nil end
    if math.abs(dx) >= math.abs(dy) then return dx > 0 and "right" or "left" end
    return dy > 0 and "down" or "up"
end

-- Only the currently visible collision grid is supplied by the caller.
function nav.path(room, pos, target)
    local origin, goal = room:GetGridIndex(pos),room:GetGridIndex(target)
    if origin == goal then return nav.axis(pos,target),true end
    local w,n = room:GetGridWidth(),room:GetGridSize()
    local queue,first,head = {origin},{[origin]=origin},1
    while head <= #queue do
        local current = queue[head]
        head=head+1
        for _,d in ipairs(axes) do
            local i = current+d[1]+d[2]*w
            if i>=0 and i<n and math.abs(i%w-current%w)<=1 and first[i]==nil then
                local center=room:GetGridPosition(i)
                if room:IsPositionInRoom(center,9) and room:GetGridCollisionAtPos(center)==GridCollisionClass.COLLISION_NONE
                    and room:CheckLine(room:GetGridPosition(current),center,0,0,false,false) then
                    first[i]=current==origin and i or first[current]
                    if i==goal then
                        local step,home=room:GetGridPosition(first[i]),room:GetGridPosition(origin)
                        if step.X~=home.X and math.abs(pos.Y-home.Y)>6 then step=Vector(pos.X,home.Y)
                        elseif step.Y~=home.Y and math.abs(pos.X-home.X)>6 then step=Vector(home.X,pos.Y) end
                        return nav.axis(pos,step),true
                    end
                    queue[#queue+1]=i
                end
            end
        end
    end
    return nil,false
end

-- Search previously walked edges. A door only gets an edge after crossing it.
function nav.frontier(graph,start)
    local q,seen,head={{room=start}}, {[start]=true},1
    local survey,deferred
    while head<=#q do
        local node=q[head]
        head=head+1
        local info,best,bestRank=graph[node.room],nil,math.huge
        if info then
            if info.deferUntil and not deferred then deferred=node.first end
            if survey==nil and info.needsSurvey then survey=node.first or false end
            for slot=0,7 do
                local rank,to=info.doors[slot],info.links[slot]
                if rank and not info.blocked[slot] then
                    if not to and rank<bestRank then best,bestRank=slot,rank end
                    if to and not seen[to] then
                        seen[to]=true
                        q[#q+1]={room=to,first=node.first or slot}
                    end
                end
            end
        end
        if best~=nil then return node.first or best,"unvisited_door" end
    end
    if survey~=nil then return survey or nil,"survey_large_room" end
    -- A deferred room is lower priority than normal routes, survey and local recovery.
    return nil,"known_frontiers_exhausted",deferred
end

-- A scrolling room can be observed from several camera positions. Store only
-- cells and cardinal edges actually seen together, never ask for off-screen collisions.
function nav.observe(room,visible,memory)
    local width=room:GetGridWidth()
    for i=0,room:GetGridSize()-1 do
        local pos=room:GetGridPosition(i)
        if visible(pos) then
            local free=room:IsPositionInRoom(pos,9) and room:GetGridCollisionAtPos(pos)==GridCollisionClass.COLLISION_NONE
            memory.cells[i]=free
            for _,j in ipairs({i+1,i+width}) do
                if j<room:GetGridSize() and (j~=i+1 or j%width~=0) then
                    local other=room:GetGridPosition(j)
                    if visible(other) then
                        memory.edges[i..":"..j]=free and room:IsPositionInRoom(other,9) and
                            room:GetGridCollisionAtPos(other)==GridCollisionClass.COLLISION_NONE and room:CheckLine(pos,other,0,0,false,false)
                    end
                end
            end
        end
    end
end

function nav.remembered(room,visible,memory)
    return {
        GetGridWidth=function() return room:GetGridWidth() end,GetGridSize=function() return room:GetGridSize() end,
        GetGridPosition=function(_,i) return room:GetGridPosition(i) end,GetGridIndex=function(_,p) return room:GetGridIndex(p) end,
        IsPositionInRoom=function(_,p,m)
            if visible(p) then return room:IsPositionInRoom(p,m) end
            return memory.cells[room:GetGridIndex(p)]==true
        end,
        GetGridCollisionAtPos=function(_,p)
            if visible(p) then return room:GetGridCollisionAtPos(p) end
            return memory.cells[room:GetGridIndex(p)] and GridCollisionClass.COLLISION_NONE or GridCollisionClass.COLLISION_SOLID
        end,
        CheckLine=function(_,a,b,...)
            if visible(a) and visible(b) then return room:CheckLine(a,b,...) end
            local i,j=room:GetGridIndex(a),room:GetGridIndex(b)
            return memory.edges[math.min(i,j)..":"..math.max(i,j)]==true
        end
    }
end

-- CheckLine also applies the engine's pathfinding weights. A fallback can
-- verify a body-width strip against the physically visible collision grid.
local function floorStrip(room,a,b,radius)
    local dx,dy=b.X-a.X,b.Y-a.Y
    local count=math.max(1,math.ceil(math.max(math.abs(dx),math.abs(dy))/8))
    for i=0,count do
        local x,y=a.X+dx*i/count,a.Y+dy*i/count
        for _,d in ipairs({{0,0},{-radius,0},{radius,0},{0,-radius},{0,radius}}) do
            local p=Vector(x+d[1],y+d[2])
            if not room:IsPositionInRoom(p,0) or room:GetGridCollisionAtPos(p)~=GridCollisionClass.COLLISION_NONE then
                return false
            end
        end
    end
    return true
end

-- An empty pedestal can still push the player even when the floor grid
-- accepts a route through it. Only replace a stalled, visible final approach.
function nav.trapStep(room,pos,target,radius,tick,memory,step)
    local dx,dy=target.X-pos.X,target.Y-pos.Y
    local distance=math.max(math.abs(dx),math.abs(dy))
    if distance<18 or distance>200 then return step,nil end
    if not memory or memory.last~=tick-1 or memory.goal~=room:GetGridIndex(target) then
        memory={goal=room:GetGridIndex(target),x=pos.X,y=pos.Y,since=tick,tries=0}
    end
    local m=memory
    m.last=tick
    if not m.via and (math.abs(pos.X-m.x)>22 or math.abs(pos.Y-m.y)>22) then
        m.x,m.y,m.since=pos.X,pos.Y,tick
    end
    local started
    if not m.via and tick-m.since>=45 and m.tries<2 then
        m.since,m.tries=tick,m.tries+1
        local horizontal=math.abs(dx)>math.abs(dy)
        for _,side in ipairs({1,-1}) do
            local offset=(m.side or 1)*side*48
            local a=horizontal and Vector(pos.X,pos.Y+offset) or Vector(pos.X+offset,pos.Y)
            local b=horizontal and Vector(target.X,a.Y) or Vector(a.X,target.Y)
            if floorStrip(room,pos,a,radius) and floorStrip(room,a,b,radius)
                and floorStrip(room,b,target,radius) then
                m.via,m.nextPoint,m.expires=a,b,tick+120
                m.side=offset>0 and -1 or 1
                started={attempt=m.tries,via_x=a.X,via_y=a.Y,x=pos.X,y=pos.Y,goal=m.goal}
                break
            end
        end
    end
    if m.via then
        if math.max(math.abs(pos.X-m.via.X),math.abs(pos.Y-m.via.Y))<=7 then
            m.via,m.nextPoint=m.nextPoint,nil
        end
        if m.via and tick<m.expires and floorStrip(room,pos,m.via,radius) then
            return nav.axis(pos,m.via),m,started
        end
        m.via,m.nextPoint,m.x,m.y,m.since=nil,nil,pos.X,pos.Y,tick
    end
    return step,m
end

-- In a cleared room, keep a visible hazard between Isaac and loot from
-- pulling the character back towards it. Scores are in game coordinates.
function nav.clearRoomStep(room,pos,radius,hazards)
    local function separation(point)
        local best=math.huge
        for _,h in ipairs(hazards) do
            local dx,dy=point.X-h.Position.X,point.Y-h.Position.Y
            local vx,vy=h.Velocity.X,h.Velocity.Y
            local t=math.max(0,math.min(4,(dx*vx+dy*vy)/math.max(0.01,vx*vx+vy*vy)))
            best=math.min(best,(dx-t*vx)^2+(dy-t*vy)^2)
        end
        return best
    end
    local current=separation(pos)
    if current>=144^2 then return nil end
    local best,walk=current,nil
    for _,d in ipairs(axes) do
        for _,length in ipairs({40,16}) do
            local nextPos=Vector(pos.X+d[1]*length,pos.Y+d[2]*length)
            if floorStrip(room,pos,nextPos,radius) then
                local score=separation(nextPos)
                if score>best then best,walk=score,nav.axis(pos,nextPos) end
                break
            end
        end
    end
    return walk
end

function nav.visibleFloorPath(room,from,target,radius)
    local ground=setmetatable({CheckLine=function(_,a,b) return floorStrip(room,a,b,radius) end},{__index=room})
    return nav.path(ground,from,target)
end

function nav.platePath(room,from,target,radius)
    local step,ok=nav.path(room,from,target)
    if ok then return step,true,"engine_path" end
    step,ok=nav.visibleFloorPath(room,from,target,radius)
    if ok then return step,true,"visible_ground" end
    return nil,false,"unreachable"
end

function nav.retryPlate(previous,origin,tick)
    return not previous or origin~=previous.origin or tick-previous.tick>=15
end

return nav
