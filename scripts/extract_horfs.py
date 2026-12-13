"""Recorta os dois lotes d.73. Só grava campos numéricos e identificadores permitidos."""
import argparse
import json
import math
from pathlib import Path

ROOM = "16YT Q0HZ:1:0:d.73"


def point(entity):
    return [round(entity[key]) for key in ("x", "y")]


def extract(lines):
    markers, samples = [], []
    active = False
    origin = None
    for line in lines:
        if "ISAAC_BENCH " in line:
            event = json.loads(line.partition("ISAAC_BENCH ")[2])
            keys = ["event", "attempt", "wall_ms"]
            if event["event"] == "start" and not active:
                if (event["room"], event["enemies"], event["obstacles"]) != (ROOM, 4, 12):
                    raise ValueError("sala fora do protocolo")
                keys.extend(("room", "enemies", "obstacles"))
                active = True
                samples.append([])
            elif event["event"] == "end" and active and event["outcome"] in ("clear", "timeout"):
                keys.extend(("outcome", "ticks"))
                active = False
            else:
                raise ValueError("marcador inesperado")
            if any(type(event[k]) is not int for k in keys if k not in ("event", "room", "outcome")):
                raise ValueError("campo não numérico")
            marker = {key: event[key] for key in keys}
            if origin is None:
                origin = marker["wall_ms"]
            marker["wall_ms"] -= origin
            markers.append("ISAAC_BENCH " + json.dumps(marker, separators=(",", ":")))
            if len(markers) == 25:
                return "\n".join(markers) + "\n", samples[:-1]
        elif active and "ISAAC_AGENT " in line:
            e = json.loads(line.partition("ISAAC_AGENT ")[2])
            if e["event"] != "obs":
                continue
            player = e["player"]
            still = math.hypot(player["vx"], player["vy"]) < 0.1
            enemies, shots = [], []
            for entity in e["entities"]:
                if entity["kind"] == "enemy":
                    enemies.append(point(entity))
                elif entity["kind"] == "projectile":
                    shots.append(point(entity))
            samples[-1].append([*point(player), int(still), enemies, shots])
    raise ValueError("faltou o início que encerra o ciclo 12")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("anterior", type=Path)
    parser.add_argument("linha", type=Path)
    parser.add_argument("destino", type=Path)
    args = parser.parse_args()
    args.destino.mkdir(parents=True, exist_ok=True)
    for name, path in (("anterior", args.anterior), ("linha", args.linha)):
        with path.open(encoding="utf-8-sig") as stream:
            events, samples = extract(stream)
        base = args.destino / name
        base.with_suffix(".txt").write_text(events, encoding="utf-8", newline="\n")
        rows = [json.dumps(row, separators=(",", ":")) for row in samples]
        base.with_suffix(".json").write_text("[\n" + ",\n".join(rows) + "\n]\n",
                                             encoding="utf-8", newline="\n")
