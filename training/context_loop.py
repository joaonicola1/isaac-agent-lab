"""Run isolated context experiments with durable state and per-batch reports."""

import argparse
import json
import os
import shutil
import subprocess
import sys
from datetime import UTC, datetime
from pathlib import Path

from . import context, cycle


def atomic(path, body):
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(body, encoding="utf8")
    tmp.replace(path)


def resume(root):
    beta, state, seen, history = context.ZERO, context.initial(), set(), []
    for i, folder in enumerate(sorted(root.glob("batch-[0-9][0-9][0-9][0-9]"))):
        cycle.require(
            folder.name == f"batch-{i:04d}" and (folder / "result.json").is_file(),
            f"incomplete history at {folder}",
        )
        r = json.loads((folder / "result.json").read_text())
        cycle.require(r["job"] == context.job(i, beta), "wrong seed or controller")
        cycle.require(not seen.intersection(r["fingerprints"]), "duplicate history")
        seen.update(r["fingerprints"])
        for name in ("state.json", "train.json", "validation.json", "combats.json", "refit.lua"):
            cycle.require(
                r["hashes"][name] == cycle.digest((folder / name).read_bytes()), "changed " + name
            )
        train, held = [
            json.loads((folder / f"{kind}.json").read_text()) for kind in ("train", "validation")
        ]
        cycle.require(
            all(t["seed"] in r["job"]["train"] for t in train)
            and all(t["seed"] in r["job"]["validation"] for t in held),
            "seed contamination",
        )
        proposal = context.update(state, train)
        old, new, accept = context.select(held, beta, proposal)
        if train and accept:
            beta = proposal
        cycle.require(
            beta == r["beta"]
            and state == json.loads((folder / "state.json").read_text())
            and old == r["before"]
            and new == r["after"]
            and r["advance_experiment"] == bool(train and accept),
            "incorrect model state",
        )
        history.append(r)
    return beta, state, seen, history


def summary(history, status):
    lines = [
        "# Isaac · Treino de contexto da sala",
        "",
        status,
        "",
        f"{len(history)} lotes finalizados, {len(history) * 8} combates de diagnóstico no motor e {sum(r['advance_experiment'] for r in history)} ajustes aceitos para teste.",
        f"{sum(r['new_train'] for r in history)} exemplos de treino e {sum(r['validation'] for r in history)} de validação.",
        "As salas são preparadas. O agente padrão permanece inalterado.",
        "",
        "| Lote | Salas linear / experimental | Dano em corações | Consultas | Novos exemplos | Ajuste |",
        "| --- | ---: | ---: | ---: | ---: | --- |",
    ]
    for r in reversed(history):
        i = r["job"]["index"]
        a, b = r["game"]["linear"], r["game"]["learned"]
        choice = "aceito" if r["advance_experiment"] else "mantido anterior"
        lines.append(
            f"| [{i + 1}](batch-{i:04d}/report.md) | {a['clears']} / {b['clears']} | {a['loss'] / 2:g} / {b['loss'] / 2:g} | {r['game']['shadow']['lookups']} | {r['new_train']} | {choice} |"
        )
    return "\n".join(lines) + "\n"


def run(root, runner, limit=None, reserve_gib=14):
    root.mkdir(parents=True, exist_ok=True)
    lock = root / "active.pid"
    with lock.open("x") as f:
        f.write(str(os.getpid()))
    history = []

    def status(msg):
        stamp = datetime.now(UTC).isoformat(timespec="seconds")
        atomic(root / "index.md", summary(history, f"{stamp} · {msg}"))

    try:
        beta, state, seen, history = resume(root)
        end = len(history) + limit if limit else 1000
        while len(history) < min(1000, end):
            if (root / "STOP").exists():
                status("Pausado por solicitação.")
                return
            if shutil.disk_usage(root).free < reserve_gib * 1024**3:
                status("Pausado por espaço em disco.")
                return
            i = len(history)
            folder = context.prepare(root, i, beta)
            status(f"Lote {i + 1} em execução.")
            runner(folder)
            result = context.finalize(folder, i, beta, state, seen)
            seen.update(result["fingerprints"])
            beta = result["beta"]
            history.append(result)
            status(f"Lote {i + 1} concluído.")
            print(context.report(result), flush=True)
        status("Fim dos lotes solicitados ou do bloco de seeds.")
    except BaseException as ex:
        atomic(root / "failure.txt", f"{datetime.now(UTC).isoformat()} {ex!r}\n")
        if history or not (root / "index.md").exists():
            status("Interrompido. Confira failure.txt antes de retomar.")
        raise
    finally:
        lock.unlink()


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--root", required=True, type=Path)
    p.add_argument("--runner", required=True, type=Path)
    mode = p.add_mutually_exclusive_group(required=True)
    mode.add_argument("--loop", action="store_true")
    mode.add_argument("--cycles", type=int)
    args = p.parse_args()
    cycle.require(
        args.runner.is_file() and (args.loop or args.cycles > 0), "invalid runner or count"
    )
    run(
        args.root.resolve(),
        lambda folder: subprocess.run(
            [sys.executable, str(args.runner.resolve()), str(folder)], check=True
        ),
        args.cycles,
    )
