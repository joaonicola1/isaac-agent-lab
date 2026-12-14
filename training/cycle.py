"""Run an isolated eight-combat batch, validate, score and refit for the next batch."""

import argparse
import csv
import itertools
import json
import subprocess
import sys
from hashlib import sha256
from math import isfinite
from pathlib import Path

from .motion import evaluate, export, fit, samples
from .motion_report import summarize

CORPUS = Path(__file__).resolve().parents[1] / "examples/motion.csv"
ERRORS = ('Error in "', "stack traceback", "Lua Error", "invalid_weights")
ROOMS = [349, 349, 1007, 1007] * 2
ENABLED = [2, 3, 5, 8]


def require(ok, message):
    if not ok:
        raise ValueError(message)


def write(path, obj):
    with path.open("x", encoding="utf-8") as f:
        json.dump(obj, f, indent=2, allow_nan=False)


def digest(data):
    return sha256(data).hexdigest()


def base_rows():
    with CORPUS.open(encoding="utf-8") as f:
        return [
            {
                "horizon": int(r["horizon"]),
                "speed": float(r["speed"]),
                "last": float(r["last"]),
                "actual": float(r["actual"]),
            }
            for r in csv.DictReader(f)
            if r["split"] in ("train", "update")
        ]


def plan(index, candidate):
    require(0 <= index < 1000, "outside the development block")
    seeds = [340001 + 4 * index + n // 2 for n in range(8)]
    return {
        "index": index,
        "development_seeds": seeds,
        "cases": ROOMS,
        "enabled": ENABLED,
        "train": seeds[:4:2],
        "validation": seeds[4::2],
        "model": digest(candidate.encode()),
    }


def read_run(path, seed, room, learned):
    text = path.read_text(encoding="utf-8")
    require(not any(k in text for k in ERRORS), "engine error")

    def events(tag):
        return [json.loads(line.split(tag, 1)[1]) for line in text.splitlines() if tag in line]

    d, a = events("FULL_PAIR "), events("ISAAC_RUN ")
    require(not any(x["event"] in ("abort", "rejected_start") for x in d), "aborted run")

    def one(key):
        (match,) = [e for e in d if e["event"] == key]
        return match

    start, case, end = map(one, ("start", "case_start", "end"))
    require(
        all(e["numeric_seed"] == seed and e["run_id"] == path.stem for e in (start, case, end)),
        "mixed engine events",
    )
    require(
        start["music"] == start["fx"] == 0 and start["actual_seed"] == seed, "audio/seed mismatch"
    )
    require(
        case["stage"] == 1
        and case["room_variant"] == room
        and case["lead"] == learned
        and case["hp"] == 6
        and case["soul"] == 0
        and not case["room_clear"],
        "invalid start",
    )
    require(end["numeric_seed"] == seed and end["room_id"] == case["room_id"], "wrong room")
    outcome = end["reason"] if end["outcome"] == "diagnostic" else end["outcome"]
    require(
        outcome in ("death", "timeout", "clear") and end["room_clear"] == (outcome == "clear"),
        "invalid outcome",
    )
    rev = "visible-lead-ridge-v1" if learned else "visible-lead-v1"
    require(
        a[0]["event"] == "start"
        and a[-1]["event"] == "end"
        and all(e.get("lead_revision") == rev and e["run_id"] == path.stem for e in a),
        "policy mismatch",
    )
    loss = a[-1]["hp_loss"]
    require(
        loss
        == sum(e["amount"] for e in d if e["event"] == "damage")
        == sum(e["hp_before"] - e["hp_after"] for e in a if e["event"] == "damage"),
        "damage mismatch",
    )
    trace = path.with_name(path.stem + "-motion.jsonl")
    records = [json.loads(l) for l in trace.read_text().splitlines()]
    require(
        all(e["numeric_seed"] == seed and e["run_id"] == path.stem for e in records), "mixed trace"
    )
    records = [e for e in records if case["tick"] <= e["tick"] <= end["tick"]]
    frames = [e for e in records if e["event"] == "motion"]
    require(frames and all(e["room"] == case["room_id"] for e in frames), "wrong motion trace")
    require(
        all(b["tick"] > x["tick"] for x, b in itertools.pairwise(frames)), "nonmonotonic frames"
    )
    tears = {e["seed"]: e["tick"] for e in records if e["event"] == "tear"}
    require(len(tears) == sum(e["event"] == "tear" for e in records), "duplicate tear")
    hits = {
        e["source"]
        for e in records
        if e["event"] == "damage_observed"
        and e.get("source") in tears
        and tears[e["source"]] <= e["tick"]
    }
    shadow = [e for e in a if e["event"] == "shadow"]
    orders = {e["tick"]: e["direction"] for e in a if e["event"] == "lead_aim"}
    side = "first" if learned else "control"
    require(orders == {e["tick"]: e[side] for e in shadow if e[side] != "-"}, "shadow mismatch")
    lead_ticks = {t + start["tick"] + 1 for t in orders}
    led = {uid for uid, t in tears.items() if t in lead_ticks}
    stats = {
        "room": room,
        "lead": str(learned),
        "result": outcome,
        "ticks": end["tick"] - case["tick"],
        "loss": loss,
        "tears": len(tears),
        "hits": len(hits),
        "orders": len(orders),
        "queries": a[-1].get("motion_queries"),
        "predicted": len(led),
        "predicted_hits": len(led & hits),
        "lookups": sum(e["queries"] for e in shadow),
        "opportunities": len(shadow),
        "linear": sum(e["control"] != "-" for e in shadow),
        "trained": sum(e["first"] != "-" for e in shadow),
        "changed": sum(e["first"] != e["control"] for e in shadow),
    }
    lineup = sorted((t["npc"], t["variant"]) for t in frames[0]["targets"])
    fingerprint = digest(
        json.dumps([(e["x"], e["y"], e["targets"]) for e in frames], sort_keys=True).encode()
    )
    return stats, case["room_spawn_seed"], lineup, list(samples(frames)), fingerprint


def analyze(folder, job, previous, fingerprints):
    require(not (folder / "invalid.txt").exists(), "engine errors reported by watcher")
    require((folder / "played.lua").read_text() == export(fit(previous)), "wrong model played")
    require((folder / "engine-ok").read_text().strip() == job["model"], "missing engine audit")
    rows, train, held, seen = [], [], [], set()
    for i in range(0, 8, 2):
        pair = [
            read_run(
                folder / f"S{n + 1}-V3.log",
                job["development_seeds"][n],
                job["cases"][n],
                n + 1 in job["enabled"],
            )
            for n in (i, i + 1)
        ]
        require(any(x[3] for x in pair), "empty pair")
        for stats, _, _, examples, key in pair:
            require(key not in seen and key not in fingerprints, "replayed trajectory")
            seen.add(key)
            stats.update(
                pair=i // 2 + 1,
                same_spawn=int(pair[0][1] == pair[1][1]),
                same_lineup=int(pair[0][2] == pair[1][2]),
            )
            rows.append(stats)
            for e in examples:
                require(all(isfinite(e[k]) for k in ("last", "speed", "actual")), "invalid motion")
            (train if job["development_seeds"][i] in job["train"] else held).extend(examples)
    game = summarize([{k: str(v) if v is not None else "" for k, v in r.items()} for r in rows])
    require(game["learned"]["lookups"] > 0, "model was not exercised")
    before, after = fit(previous), fit(previous + train)
    old, new = evaluate(held, before), evaluate(held, after)
    keep = improves(old, new)
    result = {
        "game": game,
        "before": old,
        "after": new,
        "new_train": len(train),
        "old_train": len(previous),
        "advance_experiment": keep,
        "default_changed": False,
        "fingerprints": sorted(seen),
    }
    write(folder / "combats.json", rows)
    write(folder / "observations.json", train)
    (folder / "refit.lua").write_text(export(after), encoding="utf-8")
    return result


def improves(before, after):
    old, new = before["learned"], after["learned"]
    return new["mae"] < old["mae"] and new["rmse"] <= old["rmse"]


def cycle(root, runner):
    root.mkdir(exist_ok=True, parents=True)
    previous, fingerprints = base_rows(), set()
    generation = 0
    while (folder := root / f"batch-{generation:04d}").exists():
        require((folder / "result.json").is_file(), f"incomplete batch: {folder}")
        result = json.loads((folder / "result.json").read_text())
        require(result["job"] == plan(generation, export(fit(previous))), "altered history")
        require(
            result["data_hash"] == digest((folder / "observations.json").read_bytes()),
            "altered observations",
        )
        require(
            result["advance_experiment"] == improves(result["before"], result["after"]),
            "inconsistent decision",
        )
        if result["advance_experiment"]:
            previous.extend(json.loads((folder / "observations.json").read_text()))
        fingerprints.update(result["fingerprints"])
        generation += 1
    candidate = export(fit(previous))
    job = plan(generation, candidate)
    require(
        not any(p.name > folder.name for p in root.glob("batch-[0-9][0-9][0-9][0-9]")),
        "gap in history",
    )
    folder.mkdir()
    write(folder / "job.json", job)
    (folder / "played.lua").write_text(candidate, encoding="utf-8")
    runner(folder.resolve())
    return finalize(folder, job, previous, fingerprints)


def finalize(folder, job, previous, fingerprints):
    generation = job["index"]
    require(json.loads((folder / "job.json").read_text()) == job, "changed job")
    result = analyze(folder, job, previous, fingerprints)
    result.update(job=job, data_hash=digest((folder / "observations.json").read_bytes()))
    report = [
        f"# Lote {generation + 1}",
        "",
        "| Mira | Salas | Acertos | Dano em meios corações | Mediana em ticks |",
        "| --- | --- | --- | --- | --- |",
    ]
    for key, title in [("linear", "Atual"), ("learned", "Treinada")]:
        a = result["game"][key]
        report.append(
            f"| {title} | {a['clears']}/4 | {a['hits']}/{a['tears']} | {a['loss']} | {a['median_ticks']} |"
        )
    report.extend(
        [
            "",
            f"Novos exemplos de treino: {result['new_train']}. Validação: {result['after']['samples']}.",
            f"Erro absoluto médio de {result['before']['learned']['mae']:.3f} para {result['after']['learned']['mae']:.3f}.",
            f"Raiz do erro quadrático médio de {result['before']['learned']['rmse']:.3f} para {result['after']['learned']['rmse']:.3f}.",
            f"Mesma geração em {result['game']['same_spawn']}/4 pares. Mesmos tipos de inimigo em {result['game']['same_lineup']}/4.",
            "Retreino selecionado para o próximo experimento."
            if result["advance_experiment"]
            else "Mantida a candidata anterior.",
            "O agente padrão continua inalterado.",
        ]
    )
    (folder / "report.md").write_text("\n".join(report) + "\n", encoding="utf-8")
    write(folder / "result.tmp", result)
    (folder / "result.tmp").replace(folder / "result.json")
    print("\n".join(report), flush=True)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--runner", type=Path, required=True)
    parser.add_argument("--cycles", type=int, default=1)
    args = parser.parse_args()
    require(args.runner.is_file() and args.cycles > 0, "invalid runner or count")
    for _ in range(args.cycles):
        if (args.root / "STOP").exists():
            break
        cycle(
            args.root,
            lambda folder: subprocess.run(
                [sys.executable, str(args.runner.resolve()), str(folder)], check=True
            ),
        )
