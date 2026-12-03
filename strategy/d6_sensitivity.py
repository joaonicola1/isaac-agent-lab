"""Avaliação pareada de mudanças no ambiente. O planejador original permanece congelado."""
import argparse
import json
from dataclasses import dataclass, replace
from functools import lru_cache
from hashlib import sha256
from itertools import product
from math import sqrt
from pathlib import Path
from random import Random
from statistics import variance

if __package__:
    from . import d6
else:
    import d6


SEEDS = range(140000, 140512)
LEVELS = (0., .5, .9)


@dataclass(frozen=True)
class Stress:
    neutral: float
    return_damage: float


def altered(start, action, end):
    if action == "rerrolar":
        return replace(end, offer="neutro")
    if action == "voltar" and end.stats.hp == start.stats.hp:
        return replace(end, stats=replace(end.stats, hp=max(0, end.stats.hp-1)))
    return end


@lru_cache(maxsize=65536)
def informed(s, stress):
    """Diagnostic upper reference on expected value: knows frequencies, never draws."""
    if not d6.actions(s):
        return d6.boss_odds(s.stats), None
    scores = {}
    for action in d6.actions(s):
        mix = stress.neutral if action == "rerrolar" else stress.return_damage if action == "voltar" else 0.
        value = 0.
        for prob, after in d6.outcomes(s, action)[1]:
            if prob:
                base = informed(after, stress)[0]
                changed = informed(altered(s, action, after), stress)[0] if mix else base
                value += prob * ((1-mix)*base + mix*changed)
        scores[action] = value
    choice = d6.best(scores)
    return scores[choice], choice


def shocks(family, seed):
    rng = Random(f"d6/stress-v1/{family}/{seed}")
    return {event: rng.random() for event in ("dado_a", "dado_b", "risco_volta")}


def play(start, tape, extra, stress, assumed=None):
    s = start
    rerolls = returns = 0
    while d6.actions(s):
        action = informed(s, assumed)[1] if assumed is not None else d6.decide(s, "d6_planejar")
        key, branches = d6.outcomes(s, action)
        after = d6.draw(branches, tape[key]) if key else branches[0][1]
        if action == "rerrolar":
            rerolls += 1
            if extra[key] < stress.neutral:
                after = altered(s, action, after)
        if action == "voltar":
            returns += 1
            if extra[key] < stress.return_damage:
                after = altered(s, action, after)
        s = after
    odds = d6.boss_odds(s.stats)
    return (int(tape["chefe"] < odds), odds, rerolls, returns)


def summarize(families):
    pairs = [pair for group in families.values() for pair in group]
    n = len(pairs)
    only_plan = sum(a[0]==0 and b[0]==1 for a,b in pairs)
    only_reference = sum(a[0]==1 and b[0]==0 for a,b in pairs)
    delta = 100*(only_plan-only_reference)/n
    # Fixed equal family weights; independent seeds within each family.
    var = sum((len(group)/n)**2 * variance(b[0]-a[0] for a,b in group)/len(group)
              for group in families.values())
    margin = 100*1.96*sqrt(var)
    return {"wins": sum(b[0] for _,b in pairs), "only_policy": only_plan, "only_baseline": only_reference,
            "delta_pp": round(delta, 3), "ci95_pp": [round(delta-margin,3), round(delta+margin,3)],
            "expected_delta_pp": round(100*sum(b[1]-a[1] for a,b in pairs)/n,3),
            "rerolls": sum(b[2] for _,b in pairs), "returns": sum(b[3] for _,b in pairs),
            "delta_wins_by_family": {f: sum(b[0]-a[0] for a,b in group) for f,group in families.items()}}


def experiment():
    worlds = {}
    baseline_wins = 0
    for family in d6.FAMILIES:
        worlds[family] = []
        for seed in SEEDS:
            state, tape = d6.world(family, seed)
            # Taking both offers invokes neither stressed event. Its outcome is identical in all cells.
            base = d6.play(state, tape, "pegar")
            baseline_wins += base["win"]
            worlds[family].append((state, tape, shocks(family, seed), (int(base["win"]),base["odds"])))
    rows = []
    for neutral, risk in product(LEVELS, repeat=2):
        stress = Stress(neutral, risk)
        groups = [{}, {}]
        for family, samples in worlds.items():
            for known in (False, True):
                groups[known][family] = [(base, play(s, tape, extra, stress, stress if known else None))
                                         for s,tape,extra,base in samples]
        rows.append({"neutral": neutral, "return_damage": risk, "frozen": summarize(groups[0]),
                     "informed": summarize(groups[1])})
        informed.cache_clear()
    files = (Path(d6.__file__), Path(__file__), Path(__file__).with_name("benchmark.py"))
    return {"version": 1, "seed_first": SEEDS.start, "seed_last": SEEDS.stop-1,
            "pairs_per_cell": len(d6.FAMILIES)*len(SEEDS), "baseline_wins": baseline_wins,
            "sha256_utf8_lf": {p.name: sha256(p.read_text(encoding="utf-8").encode()).hexdigest() for p in files},
            "rows": rows}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    data = json.dumps(experiment(), indent=2) + "\n"
    if args.output:
        args.output.write_text(data, encoding="utf-8")
    else:
        print(data, end="")
