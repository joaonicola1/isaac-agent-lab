-- Pesos do candidato selecionado no lote 10 da avaliação sintética noturna.
local gate = {id = "firelane-threat-ab-v1"}
local weights = {
    -0.07385682616730672, -0.035391875511751256,
    0.1880727343714179, 0.02582297342635835,
    0.603830708358265, 0.5461599782720432, -4.938019373289856,
    -2.337525262900245, -2.600494110389628,
    -2.2814531755542036, 1.1499906866303118,
}
local bias = -0.34218312502473336

local function normalize(value, scale)
    return math.max(-1, math.min(1, value / scale))
end

function gate.score(delta, velocity)
    local dx, dy = normalize(delta.X, 48), normalize(delta.Y, 48)
    local vx, vy = normalize(velocity.X, 8), normalize(velocity.Y, 8)
    local ax, ay = math.abs(vx), math.abs(vy)
    local features = {
        dx, dy, vx, vy, ax, ay, dx * vx + dy * vy,
        dx * vx, dy * vy, math.abs(dx) + math.abs(dy), ax + ay,
    }
    local score = bias
    for i, weight in ipairs(weights) do score = score + weight * features[i] end
    return score
end

function gate.isThreat(delta, velocity)
    return gate.score(delta, velocity) >= 0
end

return gate
