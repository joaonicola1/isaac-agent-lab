"""Mede ciclos completos da mesma sala em uma sessão real do Isaac.

Uso: python benchmark/room_rate.py caminho/para/log.txt

Cada linha relevante contém ISAAC_BENCH seguido de JSON. No primeiro tick de
combate, grave event=start, attempt, wall_ms e room (identificador da sala).
Ao terminar, grave event=end, attempt, wall_ms e outcome (clear/death/timeout).
Use um relógio monotônico da sessão, em milissegundos, que continue durante o
reset. A taxa usa o tempo entre o primeiro e o último início, incluindo resets.
O último início apenas fecha a janela. Para medir N ciclos, registre N+1 inícios.
"""

import argparse
from collections import Counter
import json
from pathlib import Path


MARKER = "ISAAC_BENCH "


def records(lines):
    for number, line in enumerate(lines, 1):
        if MARKER in line:
            try:
                record = json.loads(line.partition(MARKER)[2])
                if not isinstance(record, dict):
                    raise ValueError("evento precisa ser um objeto")
                for key in ("attempt", "wall_ms"):
                    if type(record.get(key)) is not int or record[key] < 0:
                        raise ValueError(f"{key} inválido")
                yield record
            except ValueError as exc:
                raise ValueError(f"linha {number}: {exc}") from exc


def measure(lines):
    start = end = None
    outcomes = Counter()
    elapsed_ms = combat_ms = 0
    for event in records(lines):
        kind = event.get("event")
        if kind == "start":
            if not isinstance(event.get("room"), str) or not event["room"].strip():
                raise ValueError("identificador da sala ausente")
            if start is not None:
                if not end or event["attempt"] != start["attempt"] + 1:
                    raise ValueError("ciclo sem fim ou numeração descontínua")
                if event["room"] != start["room"]:
                    raise ValueError("a sala mudou na mesma janela")
                if event["wall_ms"] < end["wall_ms"] or event["wall_ms"] <= start["wall_ms"]:
                    raise ValueError("relógio regressivo ou ciclo de duração zero")
                elapsed_ms += event["wall_ms"] - start["wall_ms"]
                combat_ms += end["wall_ms"] - start["wall_ms"]
                outcomes[end["outcome"]] += 1
            start, end = event, None
        elif kind == "end":
            if not start or end or event["attempt"] != start["attempt"]:
                raise ValueError("fim sem início correspondente ou duplicado")
            if event["wall_ms"] < start["wall_ms"] or event.get("outcome") not in ("clear", "death", "timeout"):
                raise ValueError("tempo ou desfecho inválido no fim de tentativa")
            end = event
        else:
            raise ValueError(f"tipo de evento inesperado: {kind}")
    if not elapsed_ms:
        raise ValueError("é preciso ao menos um ciclo entre dois inícios de combate")
    count = sum(outcomes.values())
    return {"room": start["room"], "cycles": count, "outcomes": dict(outcomes),
            "window_seconds": elapsed_ms / 1000, "combat_seconds": combat_ms / 1000,
            "reset_seconds": (elapsed_ms - combat_ms) / 1000,
            "attempts_per_hour": count * 3_600_000 / elapsed_ms}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    try:
        with args.log.open(encoding="utf-8-sig", errors="replace") as stream:
            print(json.dumps(measure(stream), ensure_ascii=False, indent=2))
    except (ValueError, OSError) as exc:
        parser.exit(2, f"Falha na medição: {exc}\n")


if __name__ == "__main__":
    main()
