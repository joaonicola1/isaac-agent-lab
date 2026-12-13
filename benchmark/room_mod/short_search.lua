-- Replan every game update. A candidate represents holding one input for nine ticks.
-- The response to input and the clearance buffer are hypotheses, not fitted physics.
local search = {id = "firelane-short-search-v1", aimId = "firelane-short-search-aim-v2"}
local horizon, retention, buffer = 9, 0.72, 5
local actions = {
    {nil,0,0}, {"left",-1,0}, {"right",1,0}, {"up",0,-1}, {"down",0,1},
}

-- Closest distance anywhere in a relative-motion segment, including the endpoints.
local function segmentDistance(x, y, dx, dy)
    local speed2 = dx*dx + dy*dy
    local t = speed2 > 0 and math.max(0, math.min(1, -(x*dx + y*dy)/speed2)) or 0
    x, y = x + t*dx, y + t*dy
    return math.sqrt(x*x + y*y)
end

local function fits(room, from, to, radius)
    if not room:IsPositionInRoom(to, radius) or not room:CheckLine(from,to,0,0,false,false) then return false end
    local x,y = to.X,to.Y
    local empty = GridCollisionClass.COLLISION_NONE
    return room:GetGridCollisionAtPos(to)==empty
        and room:GetGridCollisionAtPos(Vector(x-radius,y))==empty
        and room:GetGridCollisionAtPos(Vector(x+radius,y))==empty
        and room:GetGridCollisionAtPos(Vector(x,y-radius))==empty
        and room:GetGridCollisionAtPos(Vector(x,y+radius))==empty
end

local function clearance(body, pos, stepX, stepY, tick, radius)
    local vx,vy = 0,0
    if body.Velocity then vx,vy = body.Velocity.X,body.Velocity.Y end
    return segmentDistance(body.Position.X+vx*(tick-1)-pos.X,body.Position.Y+vy*(tick-1)-pos.Y,
        vx-stepX,vy-stepY) - radius - (body.Size or 4)
end

local function score(room, player, enemies, projectiles, action, speed, radius, recordPath)
    local pos = player.Position
    local vx,vy = player.Velocity.X,player.Velocity.Y
    local worst, exposure, projectileWorst, blocked = math.huge,0,math.huge,false
    local path = recordPath and {} or nil
    local aimSafe = true
    for tick=1,horizon do
        vx = retention*vx + (1-retention)*speed*action[2]
        vy = retention*vy + (1-retention)*speed*action[3]
        local nextPos = Vector(pos.X+vx,pos.Y+vy)
        if (vx~=0 or vy~=0) and not fits(room,pos,nextPos,radius) then
            vx,vy,nextPos = 0,0,pos
            blocked = blocked or action[1]~=nil
            aimSafe = false
        end
        for _,p in ipairs(projectiles) do
            local margin = clearance(p,pos,vx,vy,tick,radius)
            worst,projectileWorst = math.min(worst,margin),math.min(projectileWorst,margin)
            exposure = exposure + math.max(0,buffer-margin)
        end
        -- Avoid steering into a visible contact-damaging enemy during the first few ticks.
        if tick<=4 or recordPath then
            for _,enemy in ipairs(enemies) do
                if (enemy.CollisionDamage or 0)>0 then
                    local margin = clearance(enemy,pos,vx,vy,tick,radius)
                    if margin<=0 then aimSafe=false end
                    if tick<=4 then
                        worst = math.min(worst,margin)
                        exposure = exposure + math.max(0,-margin)
                    end
                end
            end
        end
        pos=nextPos
        if path then path[tick]=pos end
    end
    return {worst=worst, exposure=exposure, projectileWorst=projectileWorst, blocked=blocked,
        path=path, aimSafe=aimSafe and projectileWorst>buffer}
end

local function nearProjectile(player,projectiles,radius,maxSpeed)
    for _,p in ipairs(projectiles) do
        local dist = segmentDistance(p.Position.X-player.Position.X,p.Position.Y-player.Position.Y,
            p.Velocity.X*horizon,p.Velocity.Y*horizon)
        if dist<=radius+(p.Size or 4)+buffer+maxSpeed*horizon then return true end
    end
    return false
end

-- Output is the movement action and whether it differs from the reference (nil = stay).
local function chooseMovement(room,player,enemies,projectiles,reference,cache)
    local speed = 5*(player.MoveSpeed or 1)
    local radius = player.Size or 10
    if not nearProjectile(player,projectiles,radius,math.max(speed,player.Velocity:Length())) then return reference,false end
    local baseline=actions[1]
    for _,a in ipairs(actions) do if a[1]==reference then baseline=a; break end end
    local best = score(room,player,enemies,projectiles,baseline,speed,radius,cache~=nil)
    if cache then cache[baseline]=best end
    if best.projectileWorst>=buffer then return reference,false end
    local choice=reference
    for _,a in ipairs(actions) do
        if a~=baseline then
            local trial=score(room,player,enemies,projectiles,a,speed,radius,cache~=nil)
            if cache then cache[a]=trial end
            -- Keep the reference on ties; compare exposure when the worst clearance is similar.
            if not trial.blocked and (trial.worst>best.worst+0.5 or
                (trial.worst>=best.worst and trial.exposure<best.exposure-1)) then
                best,choice=trial,a[1]
            end
        end
    end
    return choice,choice~=reference
end

function search.choose(room,player,enemies,projectiles,reference)
    return chooseMovement(room,player,enemies,projectiles,reference,nil)
end

-- Rank the uninterrupted prefix first, then other ticks with any valid firing lane.
-- Target motion is a constant-velocity projection from this observation only.
local function lineRank(room,path,enemies,reach,clearShot)
    local prefix,total=0,0
    for tick,pos in ipairs(path) do
        for _,enemy in ipairs(enemies) do
            local target=enemy
            if enemy.Velocity then
                target={Position=enemy.Position+enemy.Velocity*tick, Size=enemy.Size}
            end
            if clearShot(room,pos,target,reach) then
                total=total+1
                if prefix==tick-1 then prefix=tick end
                break
            end
        end
    end
    return prefix*(horizon+1)+total
end

function search.chooseWithAim(room,player,enemies,projectiles,reference,shot,clearShot,referenceDodge)
    if not shot or not clearShot then
        local move,changed=search.choose(room,player,enemies,projectiles,reference)
        return move,changed,false
    end
    local cache={}
    local original,changed=chooseMovement(room,player,enemies,projectiles,reference,cache)
    if not next(cache) or (not changed and not referenceDodge) then return original,changed,false end
    local speed,radius,reach=5*(player.MoveSpeed or 1),player.Size or 10,math.max(32,player.TearRange-12)
    local best,bestRank,bestMargin=original,0,-math.huge
    for _,a in ipairs(actions) do
        local trial=cache[a] or score(room,player,enemies,projectiles,a,speed,radius,true)
        if trial.aimSafe then
            local rank=lineRank(room,trial.path,enemies,reach,clearShot)
            -- Retain V1 on equal aim. Among alternatives, use its worst-clearance metric.
            if rank>0 and (rank>bestRank or (rank==bestRank and
                (a[1]==original or (best~=original and trial.worst>bestMargin)))) then
                best,bestRank,bestMargin=a[1],rank,trial.worst
            end
        end
    end
    return best,best~=reference,best~=original
end

return search
