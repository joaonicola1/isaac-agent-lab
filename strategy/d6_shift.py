"""Estresse do D6 entre regimes, com uma janela recente anterior à avaliação."""
import argparse
from dataclasses import asdict
from hashlib import sha256
import json
from math import sqrt
from pathlib import Path
from statistics import mean, stdev

if __package__:
    from . import d6_observed as old
else:
    import d6_observed as old

REGIMES = old.fixed.REGIMES
BLOCKS = 8
FAMILIES = old.d6.FAMILIES
sim = old.sim


def splits(i):
    if i not in range(BLOCKS):
        raise ValueError("bloco inválido")
    return tuple(range(start + size*i, start + size*(i+1))
                 for start, size in ((230000, 128), (240000, 16), (250000, 64)))


def recent_model(stats):
    def rate(row):
        excess = row["observed"] - row["expected"]
        exposure = row["count"] - row["expected"]
        return min(1., max(0., (excess + 2) / (exposure + 8)))
    return sim.Stress(rate(stats["neutral"]), rate(stats["damage"]))


def calibrate(seeds, regime):
    return old.fit(step for family in FAMILIES for seed in seeds
                   for step in old.explore(family, seed, regime))


def evaluate(i, log=None):
    training, recent, testing = splits(i)
    models, calibration = {}, []
    for source, regime in enumerate(REGIMES):
        prior, initial = calibrate(training, regime)
        _, observations = calibrate(recent, regime)
        updated = recent_model(observations)
        models[f"frozen_{source}"] = prior
        calibration.append(dict(initial=initial, recent=observations,
                                frozen_model=asdict(prior), recent_model=asdict(updated)))
    models["fixed"] = old.fixed.ASSUMED
    cells = []
    for dest, regime in enumerate(REGIMES):
        models["recent"] = sim.Stress(**calibration[dest]["recent_model"])
        results = {}
        # Process one model at a time so the planning cache remains bounded.
        for name, belief in models.items():
            outcomes = []
            for family in FAMILIES:
                for seed in testing:
                    start, tape = old.d6.world(family, seed)
                    trial = sim.play(start, tape, sim.shocks(family, seed), regime, belief)
                    outcomes.append(trial[0])
                    if log is not None:
                        log.write(json.dumps([i, dest, name, family, seed, *trial]) + "\n")
            results[name] = outcomes
            sim.informed.cache_clear()
        for source in range(len(REGIMES)):
            before = results[f"frozen_{source}"]
            after = results["recent"]
            cells.append(dict(source=source, dest=dest, pairs=len(before),
                              frozen=sum(before), recent=sum(after), fixed=sum(results["fixed"]),
                              gains=sum(a > b for a, b in zip(after, before)),
                              losses=sum(a < b for a, b in zip(after, before))))
    return dict(block=i, calibration=calibration, cells=cells)


def summarize(blocks):
    indices = range(len(REGIMES))
    keys = {(a, b) for a in indices for b in indices}
    if sorted(b["block"] for b in blocks) != list(range(BLOCKS)):
        raise ValueError("blocos incompletos ou repetidos")
    for block in blocks:
        cells = block["cells"]
        if len(cells) != len(keys) or {(c["source"], c["dest"]) for c in cells} != keys:
            raise ValueError("matriz incompleta ou repetida")
        for c in cells:
            if (c["pairs"] != len(FAMILIES)*len(splits(block["block"])[2])
                    or c["recent"]-c["frozen"] != c["gains"]-c["losses"]):
                raise ValueError("pareamento inconsistente")

    def contrast(first, second, changed):
        values = [mean(100*(c[first]-c[second])/c["pairs"] for c in b["cells"]
                       if (c["source"] != c["dest"]) == changed) for b in blocks]
        delta = mean(values)
        margin = 2.364624 * stdev(values) / sqrt(BLOCKS)
        return dict(delta_pp=delta, ci95_pp=[delta-margin, delta+margin], blocks_pp=values)

    primary = contrast("recent", "frozen", True)
    control = contrast("recent", "fixed", True)
    stable = contrast("recent", "frozen", False)
    grid = []
    for src, dst in sorted(keys):
        rows = [c for b in blocks for c in b["cells"] if (c["source"], c["dest"]) == (src, dst)]
        counts = {k: sum(r[k] for r in rows)
                  for k in ("pairs", "fixed", "frozen", "recent", "gains", "losses")}
        grid.append(dict(source=src, dest=dst, **counts))
    return dict(changed=primary, stable=stable, recent_vs_fixed=control,
                frozen_vs_fixed=contrast("frozen", "fixed", True), grid=grid,
                promising=primary["ci95_pp"][0] > 0 and control["delta_pp"] >= 0
                and stable["delta_pp"] >= -1)


def experiment(log=None):
    files = [Path(m.__file__) for m in (old, old.fixed, sim, old.d6)]
    files.extend((Path(__file__), Path(__file__).with_name("benchmark.py")))
    hashes = {p.name: sha256(p.read_text(encoding="utf8").encode()).hexdigest() for p in files}
    blocks = [evaluate(i, log) for i in range(BLOCKS)]
    return dict(hashes=hashes, regimes=[asdict(r) for r in REGIMES],
                summary=summarize(blocks), blocks=blocks)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--episodes", type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("use um arquivo novo para o resultado")
    if args.episodes:
        with args.episodes.open("x", encoding="utf8") as stream:
            result = experiment(stream)
    else:
        result = experiment()
    with args.output.open("x", encoding="utf8") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")
    print(json.dumps(result["summary"]))
