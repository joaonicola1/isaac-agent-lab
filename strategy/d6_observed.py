"""Estima custos do D6 em trajetórias exploratórias e congela o modelo antes do teste."""
import argparse
from dataclasses import asdict, dataclass
from hashlib import sha256
import json
from math import sqrt
from pathlib import Path
from statistics import mean, stdev

if __package__:
    from . import d6_conservative as fixed
else:
    import d6_conservative as fixed

sim = fixed.sim
d6 = sim.d6
BLOCKS = 8
SIZE = 128
POLICIES = ("pegar", "original", "conservador", "observado")


def splits(block):
    if block not in range(BLOCKS):
        raise ValueError("bloco fora do protocolo")
    offset = block * SIZE
    return tuple(range(start + offset, start + offset + SIZE) for start in (210000, 220000))


@dataclass
class Frequency:
    count: int = 0
    observed: int = 0
    expected: float = 0.

    def add(self, base, occurred):
        self.count += 1
        self.observed += int(occurred)
        self.expected += base

    def estimate(self, fallback):
        available = self.count - self.expected
        if available <= 0:
            return fallback
        return min(1., max(0., (self.observed - self.expected) / available))


def fit(transitions):
    """Use only visible states before/after each action, never the underlying random variates."""
    neutral, damage = Frequency(), Frequency()
    for before, action, after in transitions:
        if action == "rerrolar":
            pool = before.pool_b if before.phase == "b" else before.pool_a
            neutral.add(dict(d6.POOLS[pool])["neutro"], after.offer == "neutro")
        elif action == "voltar":
            damage.add(before.return_risk, after.stats.hp < before.stats.hp)
    model = sim.Stress(neutral.estimate(fixed.ASSUMED.neutral),
                       damage.estimate(fixed.ASSUMED.return_damage))
    return model, {"neutral": asdict(neutral), "damage": asdict(damage)}


def explore(family, seed, regime):
    state, tape = d6.world(family, seed)
    extra = sim.shocks(family, seed)
    while choices := d6.actions(state):
        if "rerrolar" in choices:
            action = "rerrolar"
        elif "voltar" in choices:
            action = "voltar"
        else:
            action = "guardar" if state.phase == "a" else "pegar"
        key, branches = d6.outcomes(state, action)
        after = d6.draw(branches, tape[key]) if key else branches[0][1]
        if action == "rerrolar" and extra[key] < regime.neutral:
            after = sim.altered(state, action, after)
        if action == "voltar" and extra[key] < regime.return_damage:
            after = sim.altered(state, action, after)
        yield state, action, after
        state = after


def compare(family, seed, regime, model):
    state, tape = d6.world(family, seed)
    extra = sim.shocks(family, seed)
    take = d6.play(state, tape, "pegar")
    results = {"pegar": (int(take["win"]), take["odds"], 0, 0)}
    for name, belief in (("original", None), ("conservador", fixed.ASSUMED), ("observado", model)):
        results[name] = sim.play(state, tape, extra, regime, belief)
    return results


def evaluate(block, regime, log=None):
    training, held_out = splits(block)
    model, calibration = fit(event for family in d6.FAMILIES for seed in training
                             for event in explore(family, seed, regime))
    totals = {p: {"wins": 0, "rerolls": 0, "returns": 0} for p in POLICIES}
    differences = {}
    for family in d6.FAMILIES:
        changes = [0, 0]
        for seed in held_out:
            results = compare(family, seed, regime, model)
            if log:
                record = dict(block=block, regime=asdict(regime), family=family, seed=seed,
                              results=results)
                log.write(json.dumps(record, separators=(",", ":")) + "\n")
            for name, (win, _, rerolls, returns) in results.items():
                totals[name]["wins"] += win
                totals[name]["rerolls"] += rerolls
                totals[name]["returns"] += returns
            delta = results["observado"][0] - results["conservador"][0]
            changes[0] += int(delta > 0)
            changes[1] += int(delta < 0)
        differences[family] = dict(only_observed=changes[0], only_fixed=changes[1])
    sim.informed.cache_clear()
    return dict(block=block, regime=asdict(regime), parameters=asdict(model),
                calibration=calibration, totals=totals, discordant=differences,
                train_seeds=[training.start, training.stop-1],
                test_seeds=[held_out.start, held_out.stop-1],
                pairs=len(held_out)*len(d6.FAMILIES))


def difference(row):
    counts = row["totals"]
    return 100*(counts["observado"]["wins"] - counts["conservador"]["wins"])/row["pairs"]


def summarize(rows):
    by_block = []
    for block in range(BLOCKS):
        group = [r for r in rows if r["block"] == block]
        if (len(group) != len(fixed.REGIMES)
                or {sim.Stress(**r["regime"]) for r in group} != set(fixed.REGIMES)):
            raise ValueError("bloco incompleto ou repetido")
        by_block.append(mean(map(difference, group)))
    margin = 2.364624 * stdev(by_block) / sqrt(BLOCKS)  # Student t, 7 df
    delta = mean(by_block)
    regimes = []
    for stress in fixed.REGIMES:
        group = [r for r in rows if r["regime"] == asdict(stress)]
        regimes.append(dict(stress=asdict(stress), pairs=sum(r["pairs"] for r in group),
                            wins={p: sum(r["totals"][p]["wins"] for r in group) for p in POLICIES},
                            delta_pp=mean(map(difference, group))))
    return dict(delta_pp=delta, ci95_pp=[delta-margin, delta+margin], by_block_pp=by_block,
                regimes=regimes, promising=delta-margin > 0 and min(r["delta_pp"] for r in regimes) >= -1)


def experiment(log=None):
    files = [Path(module.__file__) for module in (fixed, sim, d6)]
    files.extend([Path(__file__), Path(__file__).with_name("benchmark.py")])
    hashes = {p.name: sha256(p.read_text(encoding="utf8").encode()).hexdigest() for p in files}
    rows = [evaluate(i, regime, log) for i in range(BLOCKS) for regime in fixed.REGIMES]
    return dict(source_sha256=hashes, summary=summarize(rows), blocks=rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--episodes", type=Path, help="JSONL por episódio, arquivo novo")
    args = parser.parse_args()
    if args.episodes:
        with args.episodes.open("x", encoding="utf8") as stream:
            report = experiment(stream)
    else:
        report = experiment()
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    print(json.dumps(report["summary"], indent=2))
