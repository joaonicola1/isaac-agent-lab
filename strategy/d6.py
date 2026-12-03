"""Experimento local de decisões sobre pedestais. Execute python strategy/d6.py --help."""
import argparse
from collections import Counter
from dataclasses import dataclass, replace
from functools import lru_cache
from hashlib import sha256
import json
from pathlib import Path
from random import Random

if __package__:
    from .benchmark import State, boss_odds
else:
    from benchmark import State, boss_odds


FAMILIES = ("sinergia", "recarga", "troca_ativa", "retorno_arriscado")
SEEDS = {"dev": range(32), "validacao": range(7000, 7096), "teste": range(80000, 80384)}
POLICIES = ("pegar", "d6_imediato", "d6_planejar")
POOLS = {"ofensiva": (("lente", .3), ("impacto", .3), ("forca", .2), ("neutro", .2)),
         "mista": (("cura", .25), ("escudo", .15), ("forca", .2), ("neutro", .4))}
DRAW_KEYS = ("oferta_b", "dado_a", "dado_b", "risco_volta", "chefe")


@dataclass(frozen=True)
class Observation:
    stats: State
    phase: str
    charge: int
    clears: int
    return_risk: float
    pool_a: str
    pool_b: str
    offer: str
    saved: str = ""


def equip(stats, item):
    if item == "escudo":
        return replace(stats, active="escudo")
    if item == "cura":
        return replace(stats, hp=min(6, stats.hp+2))
    gain = {"lente": 1+2*(stats.build=="rapida"), "impacto": 1+2*(stats.build=="pesada"),
            "forca": 2, "neutro": 0}[item]
    return replace(stats, power=stats.power+gain)


def initial(family, rng):
    builds = ("rapida", "pesada")
    stats = State("pedestal", rng.randint(2, 5), rng.randint(1, 3), 0, 0, 0,
                  rng.choice(builds), "D6", rng.randint(10, 12), "")
    offer = rng.choice(("lente", "impacto", "forca", "neutro"))
    charge, clears, risk = 6, rng.randint(1, 3), 0.0
    a, b = "ofensiva", rng.choice(tuple(POOLS))
    if family == "recarga":
        charge, clears = rng.randint(2, 5), rng.randint(1, 4)
        offer = rng.choice(("neutro", "cura", "impacto"))
    elif family == "troca_ativa":
        offer, a = "escudo", "mista"
        charge = rng.choice((4, 5, 6))
    elif family == "retorno_arriscado":
        charge, risk = rng.randint(3, 5), rng.choice((.25, .55, .8))
        stats = replace(stats, hp=rng.randint(1, 4))
        offer = rng.choice(("neutro", "escudo", "cura"))
    elif family != "sinergia":
        raise ValueError(family)
    return Observation(stats, "a", charge, clears, risk, a, b, offer)


def actions(s):
    if s.phase == "fim" or s.stats.hp <= 0:
        return ()
    if s.phase == "regresso":
        return ("sair", "voltar")
    choices = ["pegar", "guardar"]
    if s.stats.active == "D6" and s.charge == 6:
        choices.append("rerrolar")
    return tuple(choices)


def outcomes(s, action):
    """Public chance branches. The event key belongs to the evaluator, never the observation."""
    def certain(after):
        return None, ((1., after),)

    if action not in actions(s):
        raise ValueError(f"Ação indisponível: {action}")
    if action == "sair":
        return certain(replace(s, phase="fim"))
    if action == "voltar":
        after = replace(s, phase="a_revisitado", offer=s.saved, saved="")
        return "risco_volta", ((1-s.return_risk, after),
                               (s.return_risk, replace(after, stats=replace(s.stats, hp=max(0, s.stats.hp-1)))))
    if action == "rerrolar":
        at_b = s.phase == "b"
        pool = POOLS[s.pool_b if at_b else s.pool_a]
        return "dado_b" if at_b else "dado_a", tuple(
            (p, replace(s, charge=0, offer=item)) for item, p in pool)
    stats = equip(s.stats, s.offer) if action == "pegar" else s.stats
    charge = s.charge if stats.active == "D6" else 0
    if s.phase == "a":
        charge = min(6, charge+s.clears) if stats.active == "D6" else 0
        return "oferta_b", tuple((p, replace(s, phase="b", offer=item, stats=stats, charge=charge,
                                             saved=s.offer if action=="guardar" else ""))
                                 for item, p in POOLS[s.pool_b])
    phase = "regresso" if s.phase == "b" and s.saved else "fim"
    return certain(replace(s, stats=stats, charge=charge, phase=phase, offer=""))


def immediate(s):
    # At a single pedestal, compare taking, keeping the charge and taking a reroll.
    taking = boss_odds(equip(s.stats, s.offer))
    scores = {"pegar": taking, "guardar": boss_odds(s.stats)}
    if "rerrolar" in actions(s):
        _, branches = outcomes(s, "rerrolar")
        scores["rerrolar"] = sum(p*max(boss_odds(next_s.stats), boss_odds(equip(next_s.stats, next_s.offer)))
                                  for p, next_s in branches)
    return best(scores)


def best(scores):
    return max(scores, key=lambda action: round(scores[action], 12))


@lru_cache(maxsize=65536)
def projected(s):
    if not actions(s):
        return boss_odds(s.stats), None
    scores = {a: sum(p*projected(next_s)[0] for p, next_s in outcomes(s, a)[1] if p)
              for a in actions(s)}
    choice = best(scores)
    return scores[choice], choice


def decide(s, policy):
    if policy == "d6_planejar":
        return projected(s)[1]
    if s.phase == "regresso":
        return "sair"
    if policy == "d6_imediato":
        return immediate(s)
    if policy == "pegar":
        return "pegar"
    raise ValueError(policy)


def world(family, seed):
    state = initial(family, Random(f"d6/v1/layout/{family}/{seed}"))
    rng = Random(f"d6/v1/events/{family}/{seed}")
    return state, {key: rng.random() for key in DRAW_KEYS}


def draw(distribution, u):
    for probability, end in distribution:
        if u < probability:
            return end
        u -= probability
    raise ValueError("Distribuição incompleta")


def play(s, tape, policy):
    counts = Counter()
    first = None
    while actions(s):
        action = decide(s, policy)
        first = first or action
        counts[action] += 1
        phase = s.phase
        key, possible = outcomes(s, action)
        previous = s
        s = draw(possible, tape[key]) if key else possible[0][1]
        if phase == "a_revisitado" and action == "rerrolar":
            counts["rerrolou_na_volta"] += 1
        if phase == "a" and action == "pegar" and previous.stats.active != s.stats.active:
            counts["trocou_D6_em_a"] += 1
        if action == "voltar" and s.stats.hp < previous.stats.hp:
            counts["dano_na_volta"] += 1
    odds = boss_odds(s.stats)
    return {"win": tape["chefe"] < odds, "odds": odds, "counts": counts, "first": first}


def metrics(runs):
    counts = Counter()
    for run in runs:
        counts.update(run["counts"])
    return {"episodes": len(runs), "wins": sum(r["win"] for r in runs),
            "expected_rate": sum(r["odds"] for r in runs)/len(runs), "actions": dict(sorted(counts.items())),
            "first": dict(sorted(Counter(r["first"] for r in runs).items()))}


def batch(split, policies):
    groups, all_runs = {}, {p: [] for p in policies}
    for family in FAMILIES:
        runs = {p: [] for p in policies}
        for seed in SEEDS[split]:
            s, tape = world(family, seed)
            for p in policies:
                runs[p].append(play(s, tape, p))
        groups[family] = {p: metrics(r) for p, r in runs.items()}
        for p in policies:
            all_runs[p].extend(runs[p])
    totals = {p: metrics(r) for p, r in all_runs.items()}
    pairs = {}
    for p in policies[1:]:
        both = list(zip(all_runs["pegar"], all_runs[p]))
        pairs[p] = {"only_baseline": sum(a["win"] and not b["win"] for a, b in both),
                    "only_candidate": sum(b["win"] and not a["win"] for a, b in both)}
    return {"seed_first": SEEDS[split].start, "seed_last": SEEDS[split].stop-1,
            "total": totals, "families": groups, "discordant_pairs": pairs}


def experiment():
    development = batch("dev", POLICIES)
    validation = batch("validacao", POLICIES)
    # No learned parameters. Select by expected outcome on validation; ties prefer the simpler rule.
    selected = max(POLICIES, key=lambda p: round(validation["total"][p]["expected_rate"], 12))
    test = batch("teste", tuple(dict.fromkeys(("pegar", selected))))
    files = (Path(__file__), Path(__file__).with_name("benchmark.py"))
    return {"version": 1, "source_sha256": {p.name: sha256(p.read_text(encoding="utf-8").encode()).hexdigest() for p in files},
            "development": development, "validation": validation, "selected": selected, "test": test}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    output = json.dumps(experiment(), indent=2, ensure_ascii=False) + "\n"
    if args.output:
        args.output.write_text(output, encoding="utf-8")
    else:
        print(output, end="")
