-- Passive telemetry. A decision starts an input interval; a damage callback belongs
-- to the latest such interval. Recovery and hit at the same tick mean line first.
local trace = {}

function trace.new()
    return {decisions=0, lineTicks=0, hits=0, episodes={}, nextHitEpisode=1}
end

function trace.decision(state, tick, line, dodge)
    state.decisions = state.decisions + 1
    if line then state.lineTicks = state.lineTicks + 1 end
    if state.previousLine and not line and (state.previousDodge or dodge) then
        local episode = {loss_tick=tick}
        state.episodes[#state.episodes+1] = episode
        state.offLine = episode
    elseif line and state.offLine then
        state.offLine.recovery_tick = tick
        state.offLine = nil
    end
    state.previousLine, state.previousDodge = line, dodge
end

function trace.hit(state, tick)
    state.hits = state.hits + 1
    -- Multiple losses can precede one impact. Record its unique ID on each
    -- waiting episode; the attempt-wide hit counter advances only once.
    for i=state.nextHitEpisode,#state.episodes do
        local episode = state.episodes[i]
        episode.hit_tick, episode.hit_id = tick, state.hits
    end
    state.nextHitEpisode = #state.episodes+1
end

function trace.finish(state, stopTick, emptyArray)
    for _,episode in ipairs(state.episodes) do episode.stop_tick = stopTick end
    return {version=1, decision_ticks=state.decisions, line_ticks=state.lineTicks,
            tear_hits=state.hits, episodes=#state.episodes>0 and state.episodes or emptyArray}
end

-- MC_ENTITY_TAKE_DMG is a pre-damage callback. Count positive direct tear
-- impact notifications, not an inferred amount of HP removed from the enemy.
function trace.isPlayerTearHit(target, amount, flags, source, player)
    if amount<=0 or not target:IsActiveEnemy(false) or target:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return false
    end
    local excluded = DamageFlag.DAMAGE_EXPLOSION | DamageFlag.DAMAGE_LASER | DamageFlag.DAMAGE_FAKE
        | DamageFlag.DAMAGE_FIRE | DamageFlag.DAMAGE_ACID | DamageFlag.DAMAGE_POISON_BURN
    local tear = source and source.Entity
    if flags & excluded ~= 0 or not tear or tear.Type ~= EntityType.ENTITY_TEAR then return false end
    -- Some familiar tears have Isaac as Parent. Require the actual spawner to
    -- be the player; Parent is usable only with an explicit player SpawnerType.
    local owner = tear.SpawnerEntity
    if not owner and tear.SpawnerType == EntityType.ENTITY_PLAYER then owner = tear.Parent end
    return owner ~= nil and owner.Type == EntityType.ENTITY_PLAYER
        and owner.Index == player.Index and owner.InitSeed == player.InitSeed
end

return trace
