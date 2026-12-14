-- Replan every game update. A candidate represents holding one input for nine ticks.
-- The response to input and the clearance buffer are hypotheses, not fitted physics.
local search = {id = "firelane-short-search-v1", aimId = "firelane-short-search-aim-v2",
    contactId = "firelane-short-search-contact-v3"}
local horizon, retention, buffer = 9, 0.72, 5
local contactHorizon = 6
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

local function score(room, player, enemies, projectiles, action, speed, radius, recordPath, trackContact)
    local pos = player.Position
    local vx,vy = player.Velocity.X,player.Velocity.Y
    local worst, exposure, projectileWorst, blocked = math.huge,0,math.huge,false
    local path = recordPath and {} or nil
    local aimSafe = true
    local contact = trackContact and {margin=math.huge,overlap=0,projectileExposure=0,clipped=false} or nil
    for tick=1,horizon do
        vx = retention*vx + (1-retention)*speed*action[2]
        vy = retention*vy + (1-retention)*speed*action[3]
        local nextPos = Vector(pos.X+vx,pos.Y+vy)
        if (vx~=0 or vy~=0) and not fits(room,pos,nextPos,radius) then
            vx,vy,nextPos = 0,0,pos
            blocked = blocked or action[1]~=nil
            aimSafe = false
            if contact then contact.clipped=true end
        end
        for _,p in ipairs(projectiles) do
            local margin = clearance(p,pos,vx,vy,tick,radius)
            worst,projectileWorst = math.min(worst,margin),math.min(projectileWorst,margin)
            exposure = exposure + math.max(0,buffer-margin)
            if contact then contact.projectileExposure=contact.projectileExposure+math.max(0,buffer-margin) end
        end
        -- Avoid steering into a visible contact-damaging enemy during the first few ticks.
        if tick<=4 or recordPath then
            for _,enemy in ipairs(enemies) do
                if (enemy.CollisionDamage or 0)>0 then
                    local margin = clearance(enemy,pos,vx,vy,tick,radius)
                    if margin<=0 then aimSafe=false end
                    if contact and tick<=contactHorizon then
                        contact.margin=math.min(contact.margin,margin)
                        contact.overlap=contact.overlap+math.max(0,-margin)
                    end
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
        path=path, aimSafe=aimSafe and projectileWorst>buffer, contact=contact}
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

function search.chooseWithAim(room,player,enemies,projectiles,reference,shot,clearShot,referenceDodge,observeOverride)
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
        if observeOverride then cache[a]=trial end
        if trial.aimSafe then
            local rank=lineRank(room,trial.path,enemies,reach,clearShot)
            -- Retain V1 on equal aim. Among alternatives, use its worst-clearance metric.
            if rank>0 and (rank>bestRank or (rank==bestRank and
                (a[1]==original or (best~=original and trial.worst>bestMargin)))) then
                best,bestRank,bestMargin=a[1],rank,trial.worst
            end
        end
    end
    if observeOverride and best~=original then
        local oldTrial,newTrial
        for _,a in ipairs(actions) do
            if a[1]==original then oldTrial=cache[a] end
            if a[1]==best then newTrial=cache[a] end
        end
        -- Observe the exact evaluated paths *after* the action is selected.
        observeOverride(original,best,oldTrial,newTrial,
            lineRank(room,oldTrial.path,enemies,reach,clearShot),bestRank,clearance)
    end
    return best,best~=reference,best~=original
end

local function nearbyContact(player,enemies,speed,radius)
    local travel=math.max(speed,player.Velocity:Length())
    for _,enemy in ipairs(enemies) do
        if (enemy.CollisionDamage or 0)>0 then
            local closing=travel+(enemy.Velocity and enemy.Velocity:Length() or 0)
            local limit=radius+(enemy.Size or 4)+contactHorizon*closing
            if (enemy.Position-player.Position):LengthSquared()<=limit*limit then return true end
        end
    end
    return false
end

function search.chooseWithContact(room,player,enemies,projectiles,reference,shot,clearShot,referenceDodge)
    local v2,changed,aimChanged=search.chooseWithAim(room,player,enemies,projectiles,
        reference,shot,clearShot,referenceDodge)
    local speed,radius=5*(player.MoveSpeed or 1),player.Size or 10
    if not nearbyContact(player,enemies,speed,radius) then return v2,changed,aimChanged,false end
    local baseAction=actions[1]
    for _,a in ipairs(actions) do if a[1]==v2 then baseAction=a; break end end
    local base=score(room,player,enemies,projectiles,baseAction,speed,radius,true,true)
    if base.contact.margin>0 then return v2,changed,aimChanged,false end

    local best,bestMove,bestRank=base,v2,0
    local minProjectile=math.min(buffer,base.projectileWorst)
    local reach=math.max(32,player.TearRange-12)
    for _,a in ipairs(actions) do
        if a~=baseAction then
            local trial=score(room,player,enemies,projectiles,a,speed,radius,true,true)
            local c=trial.contact
            local protectsProjectiles=trial.projectileWorst>=minProjectile and
                (trial.projectileWorst>=buffer or c.projectileExposure<=base.contact.projectileExposure)
            local improved=c.margin>base.contact.margin+0.5 or
                (c.margin>=base.contact.margin and c.overlap<base.contact.overlap-1)
            if not c.clipped and protectsProjectiles and improved then
                local rank=0
                if trial.aimSafe and shot and clearShot then
                    rank=lineRank(room,trial.path,enemies,reach,clearShot)
                end
                -- Prefer a safe trajectory over one still in danger. Let aim break a
                -- near-tie only when both candidates are clear for the full horizon.
                local safeTie=trial.aimSafe and best.aimSafe and math.abs(c.margin-best.contact.margin)<=0.5
                local better=c.margin>best.contact.margin+0.5 or
                    (c.margin>=best.contact.margin and c.overlap<best.contact.overlap-1)
                if trial.aimSafe~=best.aimSafe then
                    better=trial.aimSafe
                elseif safeTie and rank~=bestRank then
                    better=rank>bestRank
                end
                if better then
                    best,bestMove,bestRank=trial,a[1],rank
                end
            end
        end
    end
    return bestMove,bestMove~=reference,aimChanged,bestMove~=v2
end

-- Traversable spike tiles can still cost health. Reject a new path that
-- crosses a visible hazard even if the engine reports no solid collision.
local function exposed(room,path,radius)
    if not room.HazardAt then return false end
    for _,pos in ipairs(path) do
        for _,axis in ipairs(actions) do
            local point=Vector(pos.X+axis[2]*radius,pos.Y+axis[3]*radius)
            if room:HazardAt(room:GetGridIndex(point)) then return true end
        end
    end
    return false
end

-- Compare the predicted end of each nine-tick path. Keep the original shot
-- and reject routes with a predicted collision, including moving projectiles.
function search.keepDistance(room,player,enemies,projectiles,threats,reference,clearShot)
    local speed,radius=5*(player.MoveSpeed or 1),player.Size or 10
    local function margin(pos,tick)
        local nearest=math.huge
        for _,h in ipairs(threats) do
            local v=h.Velocity
            local dx=pos.X-h.Position.X-v.X*tick
            local dy=pos.Y-h.Position.Y-v.Y*tick
            nearest=math.min(nearest,dx*dx+dy*dy)
        end
        return nearest
    end
    if margin(player.Position,0)>160^2 then return reference,false end
    local base=actions[1]
    for _,a in ipairs(actions) do if a[1]==reference then base=a end end
    local function evaluate(a)
        local path=score(room,player,enemies,projectiles,a,speed,radius,true,true)
        local distance=math.sqrt(margin(path.path[horizon],horizon))
        local rank=0
        local safe=path.aimSafe and not exposed(room,path.path,radius)
        if safe and clearShot then
            rank=lineRank(room,path.path,enemies,math.max(32,player.TearRange-12),clearShot)
        end
        -- Reward firing lanes only beyond the close-range escape zone.
        return distance,safe,rank
    end
    local best,safeBase,bestRank=evaluate(base)
    if safeBase and best>=100 then return reference,false end
    if not safeBase then best=-1 end
    local move=reference
    for _,a in ipairs(actions) do
        if a~=base then
            local distance,safe,rank=evaluate(a)
            local bothClear=best>=88 and distance>=88
            if safe and ((bothClear and rank>bestRank) or
                ((not bothClear or rank==bestRank) and distance>best)) then
                best,bestRank,move=distance,rank,a[1]
            end
        end
    end
    return move,move~=reference
end

return search
