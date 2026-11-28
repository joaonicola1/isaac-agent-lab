"""Política de combate v0. Entrada restrita à observação espacial atual."""
from math import hypot


def direction(x, y):
    if x == y == 0:
        return "idle"
    if abs(x) >= abs(y):
        return "right" if x > 0 else "left"
    return "down" if y > 0 else "up"


def decide(player, entities):
    targets = []
    threats = []
    for entity in entities:
        dx, dy = entity["x"] - player["x"], entity["y"] - player["y"]
        distance = hypot(dx, dy)
        if entity["kind"] == "enemy":
            targets.append((distance, dx, dy))
            continue
        vx, vy = entity["vx"] - player["vx"], entity["vy"] - player["vy"]
        speed_sq = vx * vx + vy * vy
        if speed_sq == 0:
            continue
        t = -(dx * vx + dy * vy) / speed_sq
        miss = hypot(dx + t * vx, dy + t * vy)
        if 0 <= t <= 12 and miss <= 24:
            threats.append((t, miss, dx, dy, vx, vy))

    move, shoot = "idle", "idle"
    if targets:
        distance, dx, dy = min(targets)
        shoot = direction(dx, dy)
        if distance < 80:
            move = direction(-dx, -dy)
    if threats:
        _, _, dx, dy, vx, vy = min(threats)
        # Lado da trajetória que aumenta a separação transversal.
        side = -1 if -dx * vy + dy * vx > 0 else 1
        move = direction(-vy * side, vx * side)
    return {"move": move, "shoot": shoot}
