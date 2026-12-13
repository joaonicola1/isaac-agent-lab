-- Optional per-decision evidence for the d.75 investigation; no action outputs.
local diag={}

local function round(n) return math.floor(n*100+0.5)/100 end
local function id(e) return tostring(e.Index)..":"..tostring(e.InitSeed) end

local function motion(e)
    return {x=round(e.Position.X),y=round(e.Position.Y),vx=round(e.Velocity.X),
        vy=round(e.Velocity.Y),radius=round(e.Size)}
end

function diag.seen(firstSeen,entities,tick)
    for _,e in ipairs(entities) do
        local key=id(e)
        if firstSeen[key]==nil then firstSeen[key]=tick end
    end
end

local function body(e,seen)
    local out=motion(e)
    out.id,out.type,out.variant=id(e),e.Type,e.Variant
    out.first_seen_tick=seen[out.id]
    return out
end

local function nearest(player,entities,seen,emptyArray)
    if #entities==0 then return emptyArray end
    local sorted,result={},{}
    for i,e in ipairs(entities) do
        sorted[i]={entity=e,dist=(e.Position-player.Position):LengthSquared()}
    end
    table.sort(sorted,function(a,b)
        if a.dist==b.dist then return a.entity.Index<b.entity.Index end
        return a.dist<b.dist
    end)
    for i=1,math.min(4,#sorted) do result[i]=body(sorted[i].entity,seen) end
    return result
end

local function pathEvidence(room,player,enemies,projectiles,move,trial,rank,clearance)
    local radius,previous=player.Size,player.Position
    local evidence={move=move or "stay",line_rank=rank,aim_safe=trial.aimSafe,blocked=trial.blocked,
        edge_near=false,grid_near=false}
    local projectileMin,contactMin=math.huge,math.huge
    local probe=radius+12
    for tick,pos in ipairs(trial.path) do
        local dx,dy=pos.X-previous.X,pos.Y-previous.Y
        for _,p in ipairs(projectiles) do
            local margin=clearance(p,previous,dx,dy,tick,radius)
            if margin<projectileMin then
                projectileMin=margin
                evidence.projectile_id,evidence.projectile_tick=id(p),tick
            end
        end
        for _,enemy in ipairs(enemies) do
            if enemy.CollisionDamage>0 then
                local margin=clearance(enemy,previous,dx,dy,tick,radius)
                if margin<contactMin then
                    contactMin=margin
                    evidence.contact_id,evidence.contact_tick=id(enemy),tick
                end
            end
        end
        if not room:IsPositionInRoom(pos,probe) then evidence.edge_near=true end
        if not evidence.grid_near then
            for _,p in ipairs({Vector(pos.X+probe,pos.Y),Vector(pos.X-probe,pos.Y),
                Vector(pos.X,pos.Y+probe),Vector(pos.X,pos.Y-probe)}) do
                if room:IsPositionInRoom(p,0) and room:GetGridCollisionAtPos(p)~=GridCollisionClass.COLLISION_NONE then
                    evidence.grid_near=true
                    break
                end
            end
        end
        previous=pos
    end
    evidence.end_x,evidence.end_y=round(previous.X),round(previous.Y)
    if projectileMin<math.huge then evidence.projectile_clearance=round(projectileMin) end
    if contactMin<math.huge then evidence.contact_clearance=round(contactMin) end
    return evidence
end

function diag.override(room,player,enemies,projectiles,firstSeen,emptyArray,reference,shot,
    v1move,v2move,v1trial,v2trial,v1rank,v2rank,clearance)
    return {player=motion(player),reference=reference or "stay",shot=shot,
        v1=pathEvidence(room,player,enemies,projectiles,v1move,v1trial,v1rank,clearance),
        v2=pathEvidence(room,player,enemies,projectiles,v2move,v2trial,v2rank,clearance),
        projectiles=nearest(player,projectiles,firstSeen,emptyArray),projectile_count=#projectiles,
        enemies=nearest(player,enemies,firstSeen,emptyArray),enemy_count=#enemies}
end

function diag.damage(player,amount,flags,ref,seen)
    local e=ref and ref.Entity
    local source={kind="unavailable",type=ref and ref.Type,variant=ref and ref.Variant}
    if e then
        source=body(e,seen)
        if e.Type==EntityType.ENTITY_PROJECTILE then source.kind="projectile"
        elseif e:ToNPC() then source.kind="npc"
        else source.kind="other" end
        source.spawner_type=e.SpawnerType
    end
    return {player=motion(player),source=source,amount=amount,flags=flags}
end

return diag
