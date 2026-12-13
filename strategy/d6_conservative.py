"""Candidato D6 com crença conservadora fixa e avaliação em ambientes não revelados."""
import argparse
from hashlib import sha256
import json
from pathlib import Path

if __package__:
    from . import d6_sensitivity as sim
else:
    import d6_sensitivity as sim


ASSUMED = sim.Stress(.25, .25)
REGIMES = (sim.Stress(0, 0), sim.Stress(.30, .20), sim.Stress(.60, .40), sim.Stress(.80, .75))
SPLITS = {"dev": range(160000, 160016), "teste": range(180000, 180512)}


def choose(observation):
    """The actual test regime and the episode seed are intentionally absent."""
    return sim.informed(observation, ASSUMED)[1]


def evaluate(split):
    seeds = SPLITS[split]
    rows = []
    for regime in REGIMES:
        frozen_base, conservative_base, conservative_frozen = {}, {}, {}
        for family in sim.d6.FAMILIES:
            frozen_base[family], conservative_base[family], conservative_frozen[family] = [], [], []
            for seed in seeds:
                state,tape = sim.d6.world(family,seed)
                extra = sim.shocks(family,seed)
                baseline = sim.d6.play(state,tape,"pegar")
                base = (int(baseline["win"]), baseline["odds"])
                frozen = sim.play(state,tape,extra,regime)
                # Fixed policy, shared by all regimes, identical to choose(observation).
                conservative = sim.play(state,tape,extra,regime,ASSUMED)
                frozen_base[family].append((base, frozen))
                conservative_base[family].append((base, conservative))
                conservative_frozen[family].append((frozen, conservative))
        rows.append({"neutral": regime.neutral, "return_damage": regime.return_damage,
                     "frozen_vs_take": sim.summarize(frozen_base),
                     "conservative_vs_take": sim.summarize(conservative_base),
                     "conservative_vs_frozen": sim.summarize(conservative_frozen)})
    baseline_wins = sum(base[0] for family in frozen_base.values() for base,_ in family)
    return {"first_seed": seeds.start, "last_seed": seeds.stop-1, "pairs": len(sim.d6.FAMILIES)*len(seeds),
            "baseline_wins": baseline_wins, "rows": rows}


def report():
    files = [Path(__file__), Path(sim.__file__), Path(sim.d6.__file__), Path(__file__).with_name("benchmark.py")]
    return {"version": 1, "assumed_neutral": ASSUMED.neutral, "assumed_return_damage": ASSUMED.return_damage,
            "sha256_utf8_lf": {p.name: sha256(p.read_text(encoding="utf8").encode()).hexdigest() for p in files},
            "development": evaluate("dev"), "test": evaluate("teste")}


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    data = json.dumps(report(),indent=2) + "\n"
    if args.output:
        args.output.write_text(data, encoding="utf8")
    else:
        print(data,end="")
