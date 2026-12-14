"""Contextual residual on top of the frozen motion prior."""

import json
import math
from pathlib import Path

from . import cycle, motion

SIZE = 22
ZERO = [0.0] * SIZE
LUA = Path(__file__).with_name("room.lua")


def export(beta):
    cycle.require(len(beta) == SIZE and all(map(math.isfinite, beta)), "invalid context")
    source = motion.export(motion.fit(cycle.base_rows())).replace("return {", "local weights={", 1)
    return (
        source
        + "local coefficients={"
        + ",".join(map(str, beta))
        + "}\n"
        + LUA.read_text(encoding="utf8")
    )


def gain(x, base, beta):
    delta = sum(k * v for k, v in zip(beta, x, strict=True))
    return min(1.5, max(0, base + min(0.4, max(-0.4, delta))))


def job(index, beta):
    plan = cycle.plan(index, export(beta))
    seeds = [350001 + 4 * index + n // 2 for n in range(8)]
    # Keep moving enemies in validation. Rotate projectile and obstacle rooms in training.
    second = (1007, 76, 2)[index % 3]
    plan["cases"] = [349, 349, second, second, 349, 349, 1007, 1007]
    plan.update(
        development_seeds=seeds, train=seeds[:4:2], validation=seeds[4::2], schema="room-v1"
    )
    return plan


def extract(path, beta, queries):
    frames = {}
    trace = path.with_name(path.stem + "-motion.jsonl")
    for line in trace.read_text().splitlines():
        f = json.loads(line)
        if f["event"] == "motion":
            frames[f["tick"]] = f
    records = [
        json.loads(line.split("ISAAC_RUN ", 1)[1])
        for line in path.read_text().splitlines()
        if "ISAAC_RUN " in line
    ]
    events = [r for r in records if r["event"] == "room_query"]
    cycle.require(len(events) == queries, "missing room queries")
    rows = []
    for r in events:
        x = r["features"]
        cycle.require(
            len(x) == SIZE and all(-1.00001 <= v <= 1.00001 for v in x), "invalid features"
        )
        cycle.require(
            abs(gain(x, r["base"], beta) - r["gain"]) < 0.00001, "context inference mismatch"
        )
        axis = r["axis"]
        t = r["frame"]
        horizon = math.floor(r["flight"] + 0.5)
        cycle.require(axis in ("x", "y") and 1 <= horizon <= 15, "invalid horizon")
        for k in range(t, t + horizon + 1):
            f = frames.get(k)
            if not f or f["room"] != r["room_id"] or f["stage"] != r["stage"]:
                break
            matches = [
                e for e in f["targets"] if all(e[a] == r[a] for a in ("id", "npc", "variant"))
            ]
            if len(matches) != 1:
                break
            target = matches[0]
            if k == t:
                cycle.require(abs(target[axis] - r["origin"]) < 0.01, "observation clock mismatch")
        else:
            rows.append(
                {
                    "x": x,
                    "base": r["base"],
                    "travel": r["side"] * horizon,
                    "actual": target[axis] - r["origin"],
                    "frame": t,
                    "run": path.stem,
                    "seed": frames[t]["numeric_seed"],
                }
            )
    return rows


def initial():
    # Normal equations for ridge regression on the residual displacement.
    return {
        "n": 0,
        "matrix": [[10000.0 if i == j else 0.0 for j in range(SIZE + 1)] for i in range(SIZE)],
    }


def update(state, rows):
    for r in rows:
        u = [v * r["travel"] for v in r["x"]]
        u.append(r["actual"] - r["base"] * r["travel"])
        for i, row in enumerate(state["matrix"]):
            for j, elem in enumerate(u):
                row[j] += u[i] * elem
        state["n"] += 1
    a = [row[:] for row in state["matrix"]]
    for i in range(SIZE):
        cycle.require(a[i][i] > 0, "non-positive pivot")
        a[i] = [e / a[i][i] for e in a[i]]
        for j in range(SIZE):
            if j != i:
                a[j] = [v - a[j][i] * b for v, b in zip(a[j], a[i], strict=True)]
    return [round(row[-1], 9) for row in a]


def score(rows, beta):
    if not rows:
        return None
    errors = [r["travel"] * gain(r["x"], r["base"], beta) - r["actual"] for r in rows]
    return {
        "mae": sum(map(abs, errors)) / len(errors),
        "rmse": math.sqrt(sum(e * e for e in errors) / len(errors)),
    }


def select(rows, incumbent, proposal):
    old, new = score(rows, incumbent), score(rows, proposal)
    accept = (
        len(rows) >= 16
        and len({r["seed"] for r in rows}) == 2
        and new["mae"] < old["mae"]
        and new["rmse"] <= old["rmse"]
    )
    return old, new, accept


def prepare(root, index, beta):
    folder = root / f"batch-{index:04d}"
    plan = job(index, beta)
    folder.mkdir()
    cycle.write(folder / "job.json", plan)
    (folder / "played.lua").write_bytes(export(beta).encode())
    return folder


def finalize(folder, index, beta, state, seen):
    plan = job(index, beta)
    cycle.require(json.loads((folder / "job.json").read_text()) == plan, "changed job")
    cycle.require((folder / "played.lua").read_text() == export(beta), "changed model")
    cycle.require(
        (folder / "engine-ok").read_text().strip() == plan["model"]
        and not (folder / "invalid.txt").exists(),
        "engine audit failed",
    )
    rows, train, held, keys = [], [], [], set()
    first_spawn, first_group = None, None
    for i, seed in enumerate(plan["development_seeds"]):
        path = folder / f"S{i + 1}-V3.log"
        stats, spawn, group, _, key = cycle.read_run(
            path, seed, plan["cases"][i], i + 1 in plan["enabled"]
        )
        cycle.require(key not in seen and key not in keys, "replayed trajectory")
        keys.add(key)
        examples = extract(path, beta, stats["lookups"])
        stats.update(pair=i // 2 + 1, seed=seed, examples=len(examples))
        if i % 2:
            for member in [rows[-1], stats]:
                member.update(
                    same_spawn=int(first_spawn == spawn), same_lineup=int(first_group == group)
                )
        else:
            first_spawn, first_group = spawn, group
        rows.append(stats)
        (train if seed in plan["train"] else held).extend(examples)
    game = cycle.summarize(
        [{k: str(v) if v is not None else "" for k, v in row.items()} for row in rows]
    )
    cycle.require(game["shadow"]["lookups"] > 0, "no predictions recorded")
    proposal = update(state, train)
    old, new, keep = select(held, beta, proposal)
    keep = keep and bool(train)
    result = {
        "job": plan,
        "game": game,
        "new_train": len(train),
        "validation": len(held),
        "total_train": state["n"],
        "before": old,
        "after": new,
        "advance_experiment": keep,
        "default_changed": False,
        "beta": proposal if keep else beta,
        "fingerprints": sorted(keys),
    }
    cycle.write(folder / "combats.json", rows)
    cycle.write(folder / "train.json", train)
    cycle.write(folder / "validation.json", held)
    cycle.write(folder / "state.json", state)
    (folder / "refit.lua").write_bytes(export(proposal).encode())
    result["hashes"] = {
        name: cycle.digest((folder / name).read_bytes())
        for name in ("state.json", "train.json", "validation.json", "combats.json", "refit.lua")
    }
    (folder / "report.md").write_text(report(result), encoding="utf8")
    cycle.write(folder / "result.tmp", result)
    (folder / "result.tmp").replace(folder / "result.json")
    return result


def report(r):
    g = r["game"]

    def metrics(m):
        return f"{m['mae']:.4f} / {m['rmse']:.4f}" if m else "sem amostras"

    lines = [
        f"# Contexto de combate · lote {r['job']['index'] + 1}",
        "",
        f"Seeds de treino {r['job']['train']} e validação {r['job']['validation']}.",
        "Oito combates de diagnóstico no motor, música e efeitos em zero.",
        "",
        "| Mira | Salas limpas | Acertos | Dano em corações | Mediana em ticks |",
        "| --- | ---: | ---: | ---: | ---: |",
    ]
    for k, label in [("linear", "Linear"), ("learned", "Experimental")]:
        a = g[k]
        lines.append(
            f"| {label} | {a['clears']}/4 | {a['hits']}/{a['tears']} | {a['loss'] / 2:g} | {a['median_ticks']} |"
        )
    lines.extend(
        [
            "",
            f"Mesmo grupo inicial em {g['same_lineup']}/4 pares e mesma geração em {g['same_spawn']}/4.",
            f"{g['shadow']['lookups']} consultas, {g['shadow']['changed']} decisões divergentes.",
            f"{r['new_train']} novos exemplos, {r['total_train']} acumulados e {r['validation']} para validação.",
            f"Erro absoluto médio / raiz do erro quadrático médio antes {metrics(r['before'])} e depois {metrics(r['after'])}.",
            "Ajuste aceito para o próximo lote."
            if r["advance_experiment"]
            else "Mantidos os pesos experimentais anteriores.",
            "A política padrão continua inalterada.",
        ]
    )
    return "\n".join(lines) + "\n"
