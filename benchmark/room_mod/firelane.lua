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
    local aim, distance, nearest = nil, math.huge, math.huge
    local blockedAim, blockedCell, blockedDistance = nil, nil, math.huge
    for _, enemy in ipairs(enemies) do
        nearest = math.min(nearest, (enemy.Position - point):Length())
        local shot, along, blocked, cell = clearShot(room, point, enemy, reach, considerPoop)
        if shot and along < distance then aim, distance = shot, along end
        if blocked and along < blockedDistance then blockedAim, blockedCell, blockedDistance = blocked, cell, along end
    end
    return aim, nearest, blockedAim, blockedCell
end

-- A candidate waypoint is useful only if it opens a firing line at a safe distance.
local function firingSpot(room, spot, target, enemies, reach)
    local shot, _, blocked = clearShot(room, spot, target, reach, room.PlainPoopAt)
    if not shot and not blocked then return false end
    for _, enemy in ipairs(enemies) do
        if (enemy.Position - spot):LengthSquared() < 64 * 64 then return false end
    end
    return true
end

local function route(room, player, enemies, reach)
    local pos = player.Position
    local start = room:GetGridIndex(pos)
    local width, size = room:GetGridWidth(), room:GetGridSize()
    local queue, seen, head = {{index=start}}, {[start]=true}, 1
    while head <= #queue do
        local node = queue[head]
        head = head + 1
        local center = room:GetGridPosition(node.index)
        for _, enemy in ipairs(enemies) do
            -- The final few units may be off the cell centre for a moving enemy.
            local spots = {center, Vector(center.X, enemy.Position.Y), Vector(enemy.Position.X, center.Y)}
            for _, spot in ipairs(spots) do
                if room:GetGridIndex(spot) == node.index and walkable(room, spot)
                    and firingSpot(room, spot, enemy, enemies, reach) then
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
                    return axis(delta.X, delta.Y)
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
                    queue[#queue + 1] = {index=index, first=node.first or nextCenter}
                end
            end
        end
    end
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
    local shot, nearest, blocked, blockedCell = lane(room, player.Position, enemies, reach, room.PlainPoopAt)
    local evade, rejected, queries = dodge(room, player, projectiles, threatGate)
    local walk, mode = evade, "dodge"
    if not evade then
        if shot and nearest >= 64 then
            mode = "aligned"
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
        return walk, blocked, mode, rejected, queries, changed, aimChanged, contactChanged, blockedCell
    end
    if contactChanged ~= nil then return walk, shot, mode, rejected, queries, changed, aimChanged, contactChanged end
    if shortSearch then return walk, shot, mode, rejected, queries, changed or false, aimChanged end
    return walk, shot, mode, rejected, queries
end

return policy
