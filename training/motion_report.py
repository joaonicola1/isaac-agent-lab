"""Summarize engine outcomes separately from the within-frame shadow comparison."""
import csv
import json
from collections import defaultdict
from pathlib import Path
from statistics import median


def summarize(rows):
    pairs = defaultdict(dict)
    for r in rows:
        if r["lead"] not in ("True", "False"):
            raise ValueError("invalid arm")
        arm = r["lead"] == "True"
        pair = pairs[int(r["pair"])]
        if arm in pair:
            raise ValueError("duplicate arm")
        row = {k: int(v) if v else None for k,v in r.items() if k not in ("lead","result")}
        row["result"] = r["result"]
        if not (0 <= row["predicted_hits"] <= row["predicted"] <= row["orders"]
                and row["predicted"] <= row["tears"]
                and 0 <= row["hits"] - row["predicted_hits"] <= row["tears"] - row["predicted"]
                and row["orders"] == row["trained" if arm else "linear"]
                and 0 <= row["changed"] <= row["opportunities"] <= row["lookups"]
                and (row["queries"] == row["lookups"] if arm else row["queries"] is None)
                and row["ticks"] > 0 and row["loss"] >= 0
                and row["result"] in ("clear","death","timeout")):
            raise ValueError("inconsistent observations")
        pair[arm] = row
    if not pairs:
        raise ValueError("empty batch")
    for p in pairs.values():
        if len(p) != 2 or any(p[True][k] != p[False][k] for k in ("room","same_spawn","same_lineup")):
            raise ValueError("mismatched pair")
    report = {"pairs": len(pairs), "same_spawn": sum(p[True]["same_spawn"] for p in pairs.values()),
              "same_lineup": sum(p[True]["same_lineup"] for p in pairs.values())}
    for arm, label in [(False, "linear"), (True, "learned")]:
        group = [p[arm] for p in pairs.values()]
        ticks = [r["ticks"] for r in group if r["result"] == "clear"]
        totals = {k: sum(r[k] for r in group) for k in ("tears","hits","loss","predicted","predicted_hits","lookups")}
        report[label] = dict(totals, clears=len(ticks), median_ticks=median(ticks) if ticks else None,
                             accuracy=totals["hits"]/totals["tears"] if totals["tears"] else None)
    report["shadow"] = {k: sum(r[k] for p in pairs.values() for r in p.values())
                        for k in ("opportunities","linear","trained","changed","lookups")}
    return report


if __name__ == "__main__":
    with (Path(__file__).resolve().parents[1]/"examples/motion-pairs.csv").open(encoding="utf-8") as f:
        print(json.dumps(summarize(csv.DictReader(f)), indent=2))
