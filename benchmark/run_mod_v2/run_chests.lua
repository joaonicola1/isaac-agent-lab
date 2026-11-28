-- Geometry and state machine for ordinary and golden chests in Isaac.
local loot={revision="inventory-guard-v2"}
local axes={{1,0},{-1,0},{0,1},{0,-1}}

function loot.eligible(chest,p)
    if chest.Price~=0 or chest.SubType~=ChestSubType.CHEST_CLOSED then return false end
    if chest.Variant==PickupVariant.PICKUP_CHEST then return true end
    return chest.Variant==PickupVariant.PICKUP_LOCKEDCHEST and
        (p:GetNumKeys()>0 or p:HasGoldenKey() or p:HasTrinket(TrinketType.TRINKET_PAPER_CLIP))
end

local function neighbour(room,index,axis)
    local width=room:GetGridWidth()
    local n=index+axis[1]+width*axis[2]
    if n>=0 and n<room:GetGridSize() and n%width==index%width+axis[1] then return n end
end

local function safeTile(room,index)
    if index==nil then return false end
    local pos=room:GetGridPosition(index)
    return room:IsPositionInRoom(pos,10) and room:GetGridCollisionAtPos(pos)==GridCollisionClass.COLLISION_NONE
        and not room:HazardAt(index)
end

local function component(room,start)
    local queue,dist,head={start},{[start]=0},1
    while head<=#queue do
        local index=queue[head]
        head=head+1
        for _,a in ipairs(axes) do
            local n=neighbour(room,index,a)
            if safeTile(room,n) and not dist[n] and room:CheckLine(room:GetGridPosition(index),
                room:GetGridPosition(n),0,0,false,false) then
                dist[n]=dist[index]+1
                queue[#queue+1]=n
            end
        end
    end
    return dist,queue
end

local function retreat(room,drop)
    for _,a in ipairs(axes) do
        local n=drop
        for i=1,3 do
            n=neighbour(room,n,a)
            if not safeTile(room,n) then n=nil; break end
        end
        if n and room:CheckLine(room:GetGridPosition(drop),room:GetGridPosition(n),0,0,false,false) then
            return room:GetGridPosition(n)
        end
    end
end

-- A plan must connect BOTH the player and chest components by removing one ordinary rock.
function loot.plan(room,from,target)
    local start,goal=room:GetGridIndex(from),room:GetGridIndex(target)
    if not safeTile(room,start) or not safeTile(room,goal) then return end
    local playerSide,queue=component(room,start)
    if playerSide[goal] then return end
    local chestSide=component(room,goal)
    for _,drop in ipairs(queue) do
        for _,a in ipairs(axes) do
            local rock=neighbour(room,drop,a)
            if rock and room:IsPositionInRoom(room:GetGridPosition(rock),0) and room:PlainRock(rock) then
                for _,b in ipairs(axes) do
                    local beyond=neighbour(room,rock,b)
                    if beyond and chestSide[beyond] then
                        local escape=retreat(room,drop)
                        if escape and not room:BlastUnsafe(room:GetGridPosition(drop)) then
                            return {rock=rock,drop=room:GetGridPosition(drop),escape=escape}
                        end
                    end
                end
            end
        end
    end
end

local function standardBomb(p)
    if p:GetNumBombs()==0 and not p:HasGoldenBomb() then return false end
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

local function containsBomb(bombs)
    return #bombs>0
end

local function close(a,b,tolerance) return (a-b):LengthSquared()<=tolerance*tolerance end

function loot.tick(ctx)
    local c,p,room,nav=ctx.session,ctx.player,ctx.room,ctx.nav
    local task=c.task
    local function note(kind,data)
        data=data or {}
        data.chest_index,data.chest_variant=task.index,task.variant
        ctx.log(kind,data)
    end
    local function stop(reason)
        note("chest_stop",{reason=reason})
        c.skipped[task.key]=true
        c.task=nil
    end
    if task and task.phase=="escape" then
        local plan=task.plan
        local deployed=p:GetNumBombs()<task.bombs or containsBomb(ctx.bombs)
        if deployed and not task.confirmed then
            task.confirmed=true
            note("chest_bomb_seen",{bombs_before=task.bombs,bombs_after=p:GetNumBombs()})
        end
        local elapsed=ctx.tick-task.dropped
        -- Keep retreating until the bomb is gone and the exact blocking cell has changed.
        if elapsed>=45 and not containsBomb(ctx.bombs) and not room:PlainRock(plan.rock) then
            note("chest_rock_cleared",{grid_index=plan.rock})
            task.phase,task.since="approach",ctx.tick
        elseif elapsed>120 and not containsBomb(ctx.bombs) then
            stop("rock_or_bomb_unconfirmed")
            return false
        else
            local step=not close(p.Position,plan.escape,6) and nav.path(room,p.Position,plan.escape) or nil
            return true,step,false,"chest_retreat"
        end
    end
    if not ctx.clear then return false end
    if not task then
        if containsBomb(ctx.bombs) then return false end
        local fallback
        for _,chest in ipairs(ctx.chests) do
            if loot.eligible(chest,p) then
                local key=tostring(chest.Variant)..":"..room:GetGridIndex(chest.Position)
                if not c.skipped[key] then
                    local _,reachable=nav.path(room,p.Position,chest.Position)
                    local candidate={index=chest.Index,variant=chest.Variant,key=key,since=ctx.tick,keys=p:GetNumKeys()}
                    if reachable then task=candidate; task.phase="approach"; break end
                    if not fallback and not c.spent[key] and ctx.canBomb and standardBomb(p) then
                        candidate.plan=loot.plan(room,p.Position,chest.Position)
                        if candidate.plan then candidate.phase="position"; fallback=candidate end
                    end
                end
            end
        end
        task=task or fallback
        if not task then return false end
        c.task=task
        note("chest_target",{plan=task.phase,keys=p:GetNumKeys(),bombs=p:GetNumBombs()})
    end
    local chest
    for _,e in ipairs(ctx.chests) do if e.Index==task.index and e.Variant==task.variant then chest=e; break end end
    if chest and chest.SubType==ChestSubType.CHEST_OPENED then
        note("chest_opened",{keys_before=task.keys,keys_after=p:GetNumKeys()})
        c.skipped[task.key]=true
        c.task=nil
        return false
    end
    if not chest or not loot.eligible(chest,p) then stop("gone_or_unavailable"); return false end
    if ctx.tick-task.since>300 then stop("approach_timeout"); return false end
    local step,reachable=nav.path(room,p.Position,chest.Position)
    if reachable then
        task.phase="approach"
        return true,step,false,"chest_approach"
    end
    if task.phase~="position" then stop("path_still_blocked"); return false end
    local plan=task.plan
    if not ctx.canBomb or not standardBomb(p) or containsBomb(ctx.bombs) or not room:PlainRock(plan.rock) then
        stop("plan_changed")
        return false
    end
    step,reachable=nav.path(room,p.Position,plan.drop)
    if not reachable then stop("cannot_reach_drop"); return false end
    if not close(p.Position,plan.drop,5) then return true,step,false,"chest_position" end
    if p.Velocity:LengthSquared()>0.25 then return true,nil,false,"chest_settle" end
    local safe=retreat(room,room:GetGridIndex(p.Position))
    if not safe or room:BlastUnsafe(p.Position) then stop("retreat_unavailable"); return false end
    plan.escape=safe
    task.phase,task.dropped,task.bombs="escape",ctx.tick,p:GetNumBombs()
    c.spent[task.key]=true
    note("chest_bomb_input",{grid_index=plan.rock,bombs_before=task.bombs})
    return true,nav.axis(p.Position,plan.escape),true,"chest_bomb"
end

return loot
