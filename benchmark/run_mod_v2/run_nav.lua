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
    while head<=#q do
        local node=q[head]
        head=head+1
        local info,best,bestRank=graph[node.room],nil,math.huge
        if info then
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
        if best~=nil then return node.first or best end
    end
end

return nav
