"""Rebuild a frozen motion model and fit its successor from a filtered corpus."""
import csv
import json
from pathlib import Path
from .motion import fit, export, evaluate


def compare(path):
    groups = {k: [] for k in ("train", "holdout", "update", "future")}
    mapping = {}
    with path.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            split, group = row["split"], row["group"]
            if mapping.setdefault(group, split) != split:
                raise ValueError("one seed group spans multiple splits")
            if split not in groups or not group:
                raise ValueError("unknown split or missing seed group")
            h = int(row["horizon"])
            if not 1 <= h <= 15:
                raise ValueError("horizon outside 1..15")
            groups[split].append(dict(horizon=h, **{k: float(row[k]) for k in ("speed","last","actual")}))
    if not all(groups.values()):
        raise ValueError("all four splits required")
    frozen = fit(groups["train"])
    updated = fit(groups["train"] + groups["update"])
    metrics = {
        "counts": {k: len(v) for k,v in groups.items()},
        "initial_holdout": evaluate(groups["holdout"], frozen),
        "new_traces_before_update": evaluate(groups["update"] + groups["future"], frozen),
        "future_before_update": evaluate(groups["future"], frozen),
        "future_after_update": evaluate(groups["future"], updated),
    }
    return export(frozen), export(updated), metrics


if __name__ == "__main__":
    import argparse
    root = Path(__file__).resolve().parents[1]
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--candidate", type=Path, help="new Lua file, never overwrite the live model")
    args = p.parse_args()
    frozen, updated, metrics = compare(root/"examples/motion.csv")
    if frozen != (root/"benchmark/run_mod/run_motion.lua").read_text(encoding="utf-8"):
        raise SystemExit("frozen model differs")
    print(json.dumps(metrics, indent=2))
    if args.candidate:
        args.candidate.parent.mkdir(parents=True, exist_ok=True)
        with args.candidate.open("x", encoding="utf-8") as out:
            out.write(updated)
