"""Compara uma captura de sala com outras usando as observações de combate.

Uso: python benchmark/room_pressure.py captura/room.log [outra/room.log ...]

Usa o mesmo recorte de room_rate: cada novo início fecha um ciclo. A taxa de
limpezas inclui os resets. A pressão conta amostras observadas entre start e
end na ordem do log, com a cadência usada pela telemetria. O pico é o maior
número simultâneo visível numa amostra. Só as novas capturas registram grade.
"""

import argparse
from collections import Counter
import json
from pathlib import Path

from room_rate import MARKER, measure


AGENT = "ISAAC_AGENT "


def analyze(lines):
    lines = list(lines)
    report = measure(lines)
    n = report["cycles"]
    active = None
    counts = Counter()
    grids = []
    for line in lines:
        if MARKER in line:
            event = json.loads(line.partition(MARKER)[2])
            if event["event"] == "start":
                if len(grids) == n:
                    break
                active = event["attempt"]
                grid = event.get("grid")
                if grid is not None:
                    if not isinstance(grid, dict) or not all(type(v) is int and v >= 0 for v in grid.values()):
                        raise ValueError("grade contém contagem inválida")
                    if sum(grid.values()) != event.get("obstacles"):
                        raise ValueError("contagem de obstáculos difere da soma da grade")
                grids.append(grid)
            else:
                active = None
        elif active is not None and AGENT in line:
            event = json.loads(line.partition(AGENT)[2])
            if event["event"] == "obs":
                counts[sum(e["kind"] == "projectile" for e in event["entities"])] += 1

    samples = sum(counts.values())
    if not samples:
        raise ValueError("nenhuma observação nos combates medidos")
    with_projectile = samples - counts[0]
    obstacles = [sum(g.values()) for g in grids if g is not None]
    if obstacles and len(obstacles) != n:
        raise ValueError("grade ausente em parte das tentativas")
    report.update(
        clears_per_hour=3600 * report["outcomes"].get("clear", 0) / report["window_seconds"],
        observations=samples, projectile_observations=with_projectile,
        projectile_observations_pct=100 * with_projectile / samples,
        sampled_peak_projectiles=max(counts),
        mean_projectiles_per_observation=sum(size * freq for size, freq in counts.items()) / samples,
        obstacles_min_max=[min(obstacles), max(obstacles)] if obstacles else None,
    )
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("logs", nargs="+", type=Path)
    args = parser.parse_args()
    try:
        for path in args.logs:
            with path.open(encoding="utf-8-sig", errors="replace") as stream:
                print(json.dumps(analyze(stream), indent=2, ensure_ascii=False))
    except (ValueError, KeyError, TypeError, OSError) as exc:
        parser.exit(2, f"Falha na análise de {path}: {exc}\n")


if __name__ == "__main__":
    main()
