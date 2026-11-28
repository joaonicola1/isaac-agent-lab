"""Lê um log do jogo ou uma captura sintética, usando a biblioteca padrão."""
import argparse
import csv
import json
import math
from pathlib import Path
from rules import decide

MARKER = "ISAAC_AGENT "
REASONS = {"mom", "death", "restart", "exit", "other_ending", "coop"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def integer(value, minimum=0):
    return type(value) is int and value >= minimum


def check_motion(obj):
    require(isinstance(obj, dict) and all(
        type(obj.get(k)) in (int, float) and math.isfinite(obj[k])
        for k in ("x", "y", "vx", "vy")), "vetor inválido")


def summarize(lines, on_action=None, wall_seconds=None):
    attempts, run = [], None
    seq = tick = ms = visit = 0
    fighting = False
    for line_number, line in enumerate(lines, 1):
        if MARKER not in line:
            continue
        try:
            e = json.loads(line.partition(MARKER)[2])
            require(isinstance(e, dict) and type(e.get("v")) is int and e["v"] == 1,
                    "versão de evento desconhecida")
            kind = e["event"]
            for key in ("seq", "tick", "ms", "visit"):
                require(integer(e.get(key)), f"{key} inválido")
            if kind == "start":
                require(e["seq"] == 1 and e["visit"] == e["tick"] == 0,
                        "início inconsistente")
                require(isinstance(e.get("seed"), str) and e["seed"].strip(), "seed ausente")
                run = {"seed": e["seed"], "result": "incomplete", "reason": "missing_end",
                       "visits": 0, "combats": 0, "clears": 0, "observations": 0,
                       "hp_lost": 0, "ticks": 0, "ms": 0, "score": None}
                attempts.append(run)
                seq = tick = ms = visit = 0
                fighting = False
            require(run is not None, "evento fora de tentativa")
            require(e["seq"] == seq + 1 and e["tick"] >= tick and e["ms"] >= ms,
                    "lacuna, duplicação ou relógio regressivo")
            require(e["visit"] == visit + int(kind == "room"), "visita inconsistente")
            if kind not in ("start", "room", "end"):
                require(visit > 0, "evento antes da primeira sala")
            seq, tick, ms, visit = (e[key] for key in ("seq", "tick", "ms", "visit"))
            run.update(ticks=tick, ms=ms)
            if kind == "room":
                run["visits"] += 1
                fighting = False
            elif kind == "combat":
                require(not fighting, "combate duplicado")
                fighting = True
                run["combats"] += 1
            elif kind == "clear":
                require(fighting, "sala limpa sem combate")
                fighting = False
                run["clears"] += 1
            elif kind == "hp_loss":
                require(integer(e.get("units"), 1), "perda de vida inválida")
                run["hp_lost"] += e["units"]
            elif kind == "obs":
                check_motion(e["player"])
                require(isinstance(e["entities"], list), "entities precisa ser uma lista")
                for entity in e["entities"]:
                    check_motion(entity)
                    require(entity.get("kind") in ("enemy", "projectile"), "entidade desconhecida")
                run["observations"] += 1
                if on_action:
                    on_action({"attempt": len(attempts), "visit": visit, "tick": tick,
                               **decide(e["player"], e["entities"])})
            elif kind == "end":
                reason = e["reason"]
                require(reason in REASONS, "resultado desconhecido")
                result = "win" if reason == "mom" else "invalid" if reason == "coop" else "loss"
                run.update(reason=reason, result=result)
                if result == "win":
                    run["score"] = 10000 - 100 * run["hp_lost"] - tick // 30
                run = None
            else:
                require(kind == "start", f"evento desconhecido: {kind}")
        except (KeyError, TypeError, ValueError, OverflowError) as exc:
            raise ValueError(f"linha {line_number}: {exc}") from exc
    require(attempts, "nenhum início ISAAC_AGENT encontrado")
    report = {"attempts": attempts, "wins": sum(a["result"] == "win" for a in attempts)}
    if wall_seconds is not None:
        require(math.isfinite(wall_seconds) and wall_seconds > 0, "duração deve ser positiva")
        require(all(a["result"] in ("win", "loss") for a in attempts),
                "janela com tentativa incompleta ou inválida")
        require(wall_seconds + 0.001 >= sum(a["ms"] for a in attempts) / 1000,
                "janela menor que a soma das tentativas")
        report["window_seconds"] = wall_seconds
        report["room_attempts_per_hour"] = 3600 * sum(a["combats"] for a in attempts) / wall_seconds
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--actions", action="store_true", help="imprime uma decisão por observação")
    parser.add_argument("--wall-seconds", type=float, help="janela medida, incluindo menus e resets")
    parser.add_argument("--csv", type=Path, help="cria um arquivo novo para evaluation/compare.py")
    args = parser.parse_args()
    def output(action):
        print(json.dumps(action))
    try:
        with args.log.open(encoding="utf-8-sig", errors="replace") as stream:
            report = summarize(stream, output if args.actions else None, args.wall_seconds)
        if args.csv:
            attempts = report["attempts"]
            require(all(a["result"] in ("win", "loss") for a in attempts),
                    "exportação contém tentativa incompleta ou inválida")
            seeds = {"".join(a["seed"].upper().split()) for a in attempts}
            require(len(seeds) == len(attempts), "seed repetida no lote")
            with args.csv.open("x", encoding="utf-8", newline="") as dest:
                writer = csv.writer(dest)
                writer.writerow(("seed", "outcome", "score"))
                for a in attempts:
                    outcome = "win" if a["result"] == "win" else a["reason"]
                    writer.writerow((a["seed"], outcome, a["score"]))
    except (ValueError, OSError) as exc:
        parser.exit(2, f"Falha: {exc}\n")
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
