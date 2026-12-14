-- Cardinal tears, grounded Isaac. Geometry is queried in the current room only.
local policy = {id = "firelane-v1"}
local steps = {
    {1, 0, "right"}, {-1, 0, "left"}, {0, 1, "down"}, {0, -1, "up"},
}

local function axis(dx, dy)
    if math.abs(dx) + math.abs(dy) < 2 then return nil end
    if math.abs(dx) >= math.abs(dy) then return dx > 0 and "right" or "left" end
    return dy > 0 and "down" or "up"
end

local function clearShot(room, from, target, reach, considerPoop)
    local dx, dy = target.Position.X - from.X, target.Position.Y - from.Y
    local horizontal = math.abs(dx) >= math.abs(dy)
    local along = horizontal and math.abs(dx) or math.abs(dy)
    local across = horizontal and math.abs(dy) or math.abs(dx)
    if along < 1 or along > reach or across > math.max(4, math.min(12, target.Size)) then return end
    local endpoint = horizontal and Vector(target.Position.X, from.Y) or Vector(from.X, target.Position.Y)
    local clear, hit = room:CheckLine(from, endpoint, 3, 0, false, false)
    if clear then return axis(dx, dy), along end
    -- Some wall enemies occupy floor or pits, but a line to their centre
    -- ends inside the wall. Check just inside the near face of the target circle.
    if room.WallAim and across<target.Size and room:IsVisiblePoint(endpoint)
        and room:IsVisiblePoint(target.Position) then
        local terrain=room:GetGridCollisionAtPos(target.Position)
        local exposed=terrain==GridCollisionClass.COLLISION_NONE or terrain==GridCollisionClass.COLLISION_PIT
        local inset=math.sqrt(target.Size*target.Size-across*across)-0.5
        if exposed and inset>0 and along>inset then
            local edge=endpoint-(endpoint-from)*(inset/along)
            if room:IsPositionInRoom(edge,0) and room:CheckLine(from,edge,3,0,false,false) then
                return axis(dx,dy), along, nil, nil, true
            end
        end
    end
    if considerPoop and hit then
        -- A projectile hit can be reported in the empty cell immediately before
        -- the obstacle's grid cell. Never look past an occupied first cell.
        local step = (endpoint - from) * (1 / along)
        local impact = hit + step * 0.1
        local cell = room:PlainPoopAt(impact)
        if not cell and room:GetGridCollisionAtPos(impact) == GridCollisionClass.COLLISION_NONE
            and (endpoint - impact):Dot(step) >= 20 then
            cell = room:PlainPoopAt(impact + step * 20)
        end
        if cell then return nil, along, axis(dx, dy), cell end
    end
end

local function walkable(room, point)
    return room:IsPositionInRoom(point, 9)
        and room:GetGridCollisionAtPos(point) == GridCollisionClass.COLLISION_NONE
end

local function lane(room, point, enemies, reach, considerPoop)
    local aim, distance, nearest, wallTarget = nil, math.huge, math.huge, nil
    local blockedAim, blockedCell, blockedTarget, blockedDistance = nil, nil, nil, math.huge
    for _, enemy in ipairs(enemies) do
        nearest = math.min(nearest, (enemy.Position - point):Length())
        local shot, along, blocked, cell, edge = clearShot(room, point, enemy, reach, considerPoop)
        if shot and along < distance then aim, distance, wallTarget = shot, along, edge and enemy or nil end
        if blocked and along < blockedDistance then blockedAim, blockedCell, blockedTarget, blockedDistance = blocked, cell, enemy, along end
    end
    if wallTarget and room.RecordWallAim then room:RecordWallAim(wallTarget,aim) end
    return aim, nearest, blockedAim, blockedCell, blockedTarget
end

-- A candidate waypoint is useful only if it opens a firing line at a safe distance.
local function firingSpot(room, spot, target, enemies, reach)
    local shot, _, blocked, cell = clearShot(room, spot, target, reach, room.PlainPoopAt)
    if not shot and not blocked then return false end
    for _, enemy in ipairs(enemies) do
        if (enemy.Position - spot):LengthSquared() < 64 * 64 then return false end
    end
    return shot or blocked, cell
end

-- First eligible enemy hit, from the present tick. The drift term estimates
-- one lost opportunity when crossing a narrow line with sideways momentum.
local function firstHit(room, player, target, spot, cell, travel, turns, approachHorizontal, speed)
    local dx, dy = target.Position.X - spot.X, target.Position.Y - spot.Y
    local horizontal = math.abs(dx) >= math.abs(dy)
    local along = horizontal and math.abs(dx) or math.abs(dy)
    local across = horizontal and math.abs(dy) or math.abs(dx)
    local tearSpeed = math.max(1, 10 * (player.ShotSpeed or 1))
    local flight = math.max(1, math.ceil((along - target.Size) / tearSpeed))
    local interval = math.max(1, math.ceil((player.MaxFireDelay or 10) + 1))
    local aimFlight, width, obstacleWait = flight, math.min(12, target.Size) - across, 0
    if cell then
        local center = room:GetGridPosition(cell)
        local toCenter = horizontal and math.abs(center.X-spot.X) or math.abs(center.Y-spot.Y)
        local offCenter = horizontal and math.abs(center.Y-spot.Y) or math.abs(center.X-spot.X)
        aimFlight = math.max(1, math.ceil((toCenter - 20) / tearSpeed))
        width = 20 - offCenter
        obstacleWait = math.max(3 * interval, 2 * interval + aimFlight)
    end
    local lateral = horizontal and math.abs(player.Velocity.Y) or math.abs(player.Velocity.X)
    if approachHorizontal ~= nil then lateral = approachHorizontal ~= horizontal and speed or 0 end
    local settle = 0.5 * lateral * aimFlight > math.max(0, width) and interval + 4 or 0
    local ready = math.max(travel + 4*turns + settle, math.ceil(math.max(0, player.FireDelay or 0)))
    return {cost=ready + obstacleWait + flight, travel=travel, flight=flight, turns=turns,
            settle=settle, obstacle_wait=obstacleWait}
end

local function route(room, player, enemies, reach, compare, currentCell, currentTarget)
    local pos = player.Position
    local start = room:GetGridIndex(pos)
    local width, size = room:GetGridWidth(), room:GetGridSize()
    local queue, seen, head = {{index=start, depth=0, turns=0}}, {[start]=true}, 1
    local bestOpen, bestBreak, firstOpen
    local moveSpeed = math.max(1, 5 * (player.MoveSpeed or 1))
    if currentCell then
        bestBreak = room.FirstHitPoop and firstHit(room, player, currentTarget, pos, currentCell, 0, 0, nil, moveSpeed)
            or {cost=0, travel=0}
        bestBreak.cell = currentCell
    end
    local origin = room:GetGridPosition(start)
    while head <= #queue do
        if compare and head > 48 then
            if bestBreak or bestOpen then break end
            -- No obstacle decision in the local window. Continue the existing BFS
            -- from its current frontier until the original policy finds its first lane.
            compare = false
        end
        local node = queue[head]
        if bestOpen and node.depth > 0 and node.depth * 40 / moveSpeed >= bestOpen.cost then break end
        head = head + 1
        local center = room:GetGridPosition(node.index)
        for _, enemy in ipairs(enemies) do
            -- The final few units may be off the cell centre for a moving enemy.
            local spots = {center, Vector(center.X, enemy.Position.Y), Vector(enemy.Position.X, center.Y)}
            for _, spot in ipairs(spots) do
                if room:GetGridIndex(spot) == node.index and walkable(room, spot) then
                    local aim, cell = firingSpot(room, spot, enemy, enemies, reach)
                    if aim then
                        local waypoint = node.first or spot
                        if node.first then
                            -- Centre on the corridor before turning around a corner.
                            local home = room:GetGridPosition(start)
                            if waypoint.X ~= home.X and math.abs(pos.Y - home.Y) > 6 then
                                waypoint = Vector(pos.X, home.Y)
                            elseif waypoint.Y ~= home.Y and math.abs(pos.X - home.X) > 6 then
                                waypoint = Vector(home.X, pos.Y)
                            end
                        end
                        local delta = waypoint - pos
                        local direction = axis(delta.X, delta.Y)
                        if not compare or (not cell and not bestBreak and not room.FirstHitPoop) then return direction end
                        local distance = math.abs(delta.X) + math.abs(delta.Y)
                        if node.first then
                            distance = math.abs(origin.X-pos.X) + math.abs(origin.Y-pos.Y)
                                + node.depth*40 + math.abs(spot.X-center.X) + math.abs(spot.Y-center.Y)
                        end
                        local travel = math.ceil(distance / moveSpeed)
                        local scored = {travel=travel, cost=travel}
                        if room.FirstHitPoop then
                            local last, turns = node.horizontal, node.turns
                            local from = node.first and center or pos
                            local sx, sy = spot.X-from.X, spot.Y-from.Y
                            if math.max(math.abs(sx), math.abs(sy)) > 2 then
                                local horiz = math.abs(sx) >= math.abs(sy)
                                if last ~= nil and last ~= horiz then turns = turns + 1 end
                                last = horiz
                            end
                            scored = firstHit(room, player, enemy, spot, cell, travel, turns, last, moveSpeed)
                        end
                        scored.walk, scored.cell = direction, cell
                        if not cell and not firstOpen then firstOpen = scored end
                        if cell then
                            if not bestBreak or scored.cost < bestBreak.cost then bestBreak = scored end
                        elseif not bestOpen or scored.cost < bestOpen.cost then
                            bestOpen = scored
                        end
                    end
                end
            end
        end
        for _, step in ipairs(steps) do
            local index = node.index + step[1] + step[2] * width
            if index >= 0 and index < size and not seen[index]
                and math.abs(index % width - node.index % width) <= 1 then
                local nextCenter = room:GetGridPosition(index)
                if walkable(room, nextCenter) and room:CheckLine(center, nextCenter, 0, 0, false, false) then
                    seen[index] = true
                    local horizontal = step[1] ~= 0
                    local turn = node.horizontal ~= nil and node.horizontal ~= horizontal
                    queue[#queue + 1] = {index=index, first=node.first or nextCenter, depth=node.depth+1,
                                         horizontal=horizontal, turns=node.turns+(turn and 1 or 0)}
                end
            end
        end
    end
    if not bestBreak then return firstOpen and firstOpen.walk end
    -- Three normal tear intervals, plus a six-tick margin for arrival and misses.
    local breakTicks = bestBreak.travel + math.ceil(3 * math.max(1, (player.MaxFireDelay or 10) + 1)) + 6
    if room.FirstHitPoop then breakTicks = bestBreak.cost end
    local detour = bestOpen and bestOpen.cost <= breakTicks
    local details = {cell=bestBreak.cell, break_ticks=breakTicks, direct_ticks=bestOpen and bestOpen.cost,
        choice=detour and "detour" or "break",
        reason=detour and "short_detour" or (bestOpen and "costly_detour" or "no_lane_in_budget")}
    if room.FirstHitPoop then
        details.cost_target = "first_enemy_hit"
        details.break_walk, details.break_flight, details.break_wait = bestBreak.travel, bestBreak.flight, bestBreak.obstacle_wait
        if bestOpen then
            details.direct_walk, details.direct_turns = bestOpen.travel, bestOpen.turns
            details.direct_settle, details.direct_flight = bestOpen.settle, bestOpen.flight
        end
    end
    if detour then return bestOpen.walk, details end
    return bestBreak.walk, details
end

local function dodge(room, player, projectiles, threatGate)
    local earliest, incoming = 13, nil
    local rejected, queries = 0, 0
    for _, p in ipairs(projectiles) do
        local delta, vel = p.Position - player.Position, p.Velocity - player.Velocity
        local speed = vel:LengthSquared()
        if speed > 0 then
            local time = -delta:Dot(vel) / speed
            if time >= 0 and time <= 12 and time < earliest and (delta + vel * time):Length() <= 24 then
                local allowed = true
                if threatGate and time > 3 then
                    queries = queries + 1
                    allowed = threatGate(delta, vel)
                end
                if allowed then
                    earliest, incoming = time, p
                else
                    rejected = rejected + 1
                end
            end
        end
    end
    if not incoming then return nil, rejected, queries end
    local best, choice = -math.huge, nil
    for _, step in ipairs(steps) do
        local trial = player.Position + Vector(step[1] * 22, step[2] * 22)
        if walkable(room, trial) and room:CheckLine(player.Position, trial, 0, 0, false, false) then
            local offset, v = trial - incoming.Position, incoming.Velocity
            local t = math.max(0, math.min(12, offset:Dot(v) / math.max(v:LengthSquared(), 0.01)))
            local separation = (offset - v * t):LengthSquared()
            if separation > best then best, choice = separation, step[3] end
        end
    end
    return choice, rejected, queries
end

function policy.decide(room, player, enemies, projectiles, threatGate, shortSearch)
    local reach = math.max(32, player.TearRange - 12)
    local shot, nearest, blocked, blockedCell, blockedTarget = lane(room, player.Position, enemies, reach, room.PlainPoopAt)
    local evade, rejected, queries = dodge(room, player, projectiles, threatGate)
    local walk, mode = evade, "dodge"
    local decision
    if not evade then
        if shot and nearest >= 64 then
            mode = "aligned"
        elseif not shot and #enemies > 0 and room.ComparePoop then
            walk, decision = route(room, player, enemies, reach, true, nearest >= 64 and blockedCell or nil, blockedTarget)
            if decision and decision.choice == "break" and decision.cell == blockedCell and not walk then
                mode = "clear_poop"
            else
                mode = walk and "reposition" or "search"
            end
        elseif not shot and blocked and nearest >= 64 then
            mode = "clear_poop"
        else
            walk = #enemies > 0 and route(room, player, enemies, reach) or nil
            mode = walk and "reposition" or "search"
        end
    end
    local changed, aimChanged, contactChanged
    if shortSearch then
        local candidate
        candidate, changed, aimChanged, contactChanged = shortSearch(room, player, enemies, projectiles,
            walk, shot, clearShot, mode=="dodge")
        if changed or contactChanged then mode = "dodge" end
        if changed or contactChanged ~= nil then walk = candidate end
    end
    if mode == "clear_poop" then
        return walk, blocked, mode, rejected, queries, changed, aimChanged, contactChanged, blockedCell, decision
    end
    if decision and mode ~= "dodge" then
        return walk, shot, mode, rejected, queries, changed, aimChanged, contactChanged, nil, decision
    end
    if contactChanged ~= nil then return walk, shot, mode, rejected, queries, changed, aimChanged, contactChanged end
    if shortSearch then return walk, shot, mode, rejected, queries, changed or false, aimChanged end
    return walk, shot, mode, rejected, queries
end

-- Same speed/trend bins and rounding as training/motion.py.
function policy.motionGain(model,side,last,flight)
    local current,prior=math.abs(side),math.abs(last)
    local band=current<2 and 0 or current<5 and 1 or 2
    local trend=current<prior-.25 and 1 or current>prior+.25 and 3 or 2
    local gain=assert(model.weights[3*band+trend][math.floor(flight+.5)])
    model.queries=model.queries+1
    return gain
end

-- Only fill an unused firing input. The caller keeps the movement and dodge.
-- Retain two visible velocities per entity, never a reference to the NPC.
function policy.lead(room, player, enemies, previous, tick, currentShot, model)
    local history, best = {}, nil
    local ready = not currentShot and player.FireDelay <= 0 and player.ShotSpeed > 0
    for _, enemy in ipairs(enemies) do
        local prior = previous[enemy.Index]
        if prior and prior.tick ~= tick - 1 then prior = nil end
        local v = enemy.Velocity
        history[enemy.Index] = {tick=tick, vx=v.X, vy=v.Y,
            oldX=prior and prior.vx, oldY=prior and prior.vy}
        if ready and prior and prior.oldX then
            local delta = enemy.Position - player.Position
            local horizontal = math.abs(delta.X) >= math.abs(delta.Y)
            local along = horizontal and delta.X or delta.Y
            local across = horizontal and delta.Y or delta.X
            local side = horizontal and v.Y or v.X
            local last = horizontal and prior.vy or prior.vx
            local older = horizontal and prior.oldY or prior.oldX
            local sign = along < 0 and -1 or 1
            local speed = 10 * player.ShotSpeed
            local closing = speed - sign * (horizontal and v.X or v.Y)
            if math.abs(side) >= 0.5 and side * last > 0 and side * older > 0
                and side * across < 0 and closing > 0 then
                local flight = math.abs(along) / closing
                local drift = 0.5 * (horizontal and player.Velocity.Y or player.Velocity.X)
                local offset = drift * flight
                local gain = 1
                if model and player.ShotSpeed==1 and flight>=1 and flight<=15 then
                    gain = policy.motionGain(model,side,last,flight)
                    if model.weights.context and model.scene then
                        gain = model.weights.context(model.scene,room,player,enemies,enemy,
                            horizontal,side,last,flight,gain)
                    end
                end
                local lateral = side * flight * gain
                local miss = math.abs(across + lateral - offset)
                local distance = speed * flight * sign
                local path = horizontal and Vector(distance, offset) or Vector(offset, distance)
                local endpoint = player.Position + path
                local predicted = enemy.Position + v * flight
                if gain ~= 1 then
                    predicted = horizontal and Vector(predicted.X,enemy.Position.Y+lateral)
                        or Vector(enemy.Position.X+lateral,predicted.Y)
                end
                if flight >= 1 and flight <= 15 and (not best or flight < best.flight)
                    and miss <= math.min(10, enemy.Size) and miss < math.abs(across - offset)
                    and path:Length() <= player.TearRange - 12
                    and room:IsPositionInRoom(predicted, 0) and room:IsPositionInRoom(endpoint, 0)
                    and room:CheckLine(player.Position, endpoint, 3, 0, false, false) then
                    best = {direction=axis(delta.X, delta.Y), flight=flight, miss=miss, enemy=enemy.Type}
                end
            end
        end
    end
    return history, best
end

policy.clearShot=clearShot
return policy
