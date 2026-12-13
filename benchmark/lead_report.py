"""Recalculate the moving-target pilot from filtered per-room counts."""

import csv
from collections import defaultdict
from pathlib import Path
from statistics import median


def load_pairs(source):
    pairs = defaultdict(dict)
    for row in csv.DictReader(source):
        values = {k: int(v) if v else None for k, v in row.items()
                  if k not in ("initial", "result")}
        values.update(result=row["result"], initial=row["initial"])
        arm = values["lead"]
        pair = pairs[values["seed"]]
        if arm not in (0, 1) or arm in pair:
            raise ValueError("invalid or duplicate arm")
        if values["result"] not in ("clear", "timeout", "death"):
            raise ValueError("invalid outcome")
        shots, hits = values["tears"], values["hits"]
        predicted, direct = values["predicted"], values["predicted_hits"]
        if not (0 <= direct <= predicted <= shots and 0 <= hits - direct <= shots - predicted
                and 0 <= values["confirmed_hp"] <= hits and values["orders"] >= predicted
                and (arm or values["orders"] == 0)):
            raise ValueError("inconsistent shot counts")
        pair[arm] = values
    if not pairs or any(len(p) != 2 or p[0]["room"] != p[1]["room"] for p in pairs.values()):
        raise ValueError("expected two arms in the same room for each seed")
    return list(pairs.values())


def summarize(rows):
    def total(key):
        return sum(r[key] for r in rows)

    def mid(key):
        observed = [r[key] for r in rows if r[key] is not None
                    and (key != "ticks" or r["result"] == "clear")]
        return median(observed) if observed else None

    return {
        "rooms": len(rows),
        "cleared": sum(r["result"] == "clear" for r in rows),
        "half_hearts_lost": total("loss"),
        "hits": total("hits"),
        "tears": total("tears"),
        "accuracy": total("hits") / total("tears") if total("tears") else None,
        "lead_orders": total("orders"),
        "lead_tears": total("predicted"),
        "lead_hits": total("predicted_hits"),
        "median_first_hit": mid("first"),
        "median_second_hit": mid("second"),
        "median_clear": mid("ticks"),
    }


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "examples" / "lead-aim.csv"
    with path.open(encoding="utf-8", newline="") as source:
        pairs = load_pairs(source)
    print("Different spawn seeds:", sum(p[0]["spawn"] != p[1]["spawn"] for p in pairs))
    for room in [*sorted({p[0]["room"] for p in pairs}), None]:
        for arm, name in enumerate(("control", "lead")):
            rows = [p[arm] for p in pairs if room is None or p[arm]["room"] == room]
            print(room or "total", name, summarize(rows))
