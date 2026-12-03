"""Benchmark offline de decisões por evento em um modelo abstrato de Isaac."""
import argparse
from collections import Counter
from dataclasses import dataclass, replace
import hashlib
import json
from math import comb
from pathlib import Path
from random import Random
from statistics import mean


SCENARIOS = ("tesouro", "lojas", "desvio", "sinergia")
ROOMS = ("cruzamento", "tesouro", "loja", "mercado", "desvio", "premio", "troca", "oficina", "enfermaria")
START = dict(zip(SCENARIOS, ("cruzamento", "loja", "desvio", "troca")))
# Fixed before the first holdout evaluation. The policy never receives the seed.
SPLITS = {"dev": range(32), "holdout": range(40000, 40512)}
HORIZON = 3


@dataclass(frozen=True)
class State:
    room: str
    hp: int
    power: int
    coins: int
    bombs: int
    keys: int
    build: str
    active: str
    pressure: int
    memory: str
    offer: str = ""


def initial(scenario, rng):
    memory = {
        "tesouro": "porta de tesouro trancada vista",
        "lojas": "segundo mercado visto, estoque desconhecido",
        "desvio": rng.choice(("passagem pouco perigosa", "passagem perigosa")),
        "sinergia": "oficina e enfermaria vistas, estacao desconhecida",
    }
    return State(START[scenario], rng.randint(2, 5), rng.randint(1, 3),
                 rng.randint(2, 10), rng.randrange(2), rng.randrange(2),
                 rng.choice(("rapida", "pesada")), "escudo" if scenario == "sinergia" else "nenhum",
                 rng.randint(9, 11), memory[scenario])


def boss_odds(s):
    """Exact chance of surviving the model's last fight if entering now."""
    if s.hp <= 0:
        return 0.0
    volleys = max(2, s.pressure - s.power - int(s.bombs > 0))
    effective_hp = s.hp + int(s.active == "escudo")
    return sum(comb(volleys, hits) * 0.52**hits * 0.48**(volleys-hits)
               for hits in range(min(effective_hp, volleys+1)))


def transitions(s):
    """Public action -> possible next observations with probabilities. No draws here."""
    def to(room, **changes):
        return replace(s, room=room, offer="", **changes)

    def certain(room, **changes):
        return [(1.0, to(room, **changes))]

    def reveal(room, possibilities, **changes):
        return [(prob, replace(to(room, **changes), offer=offer)) for prob, offer in possibilities]

    if s.hp <= 0 or s.room == "chefe":
        return {}
    if s.room == "cruzamento":
        actions = {"seguir": certain("tesouro")}
        if s.bombs:
            actions["abrir_cache_com_bomba"] = [
                (0.75, to("tesouro", bombs=s.bombs-1, keys=s.keys+1)),
                (0.25, to("tesouro", bombs=s.bombs-1, coins=s.coins+1)),
            ]
        return actions
    if s.room == "tesouro":
        actions = {"seguir": certain("chefe")}
        if s.keys:
            actions["destrancar"] = [(0.6, to("chefe", keys=s.keys-1, power=s.power+2)),
                                     (0.4, to("chefe", keys=s.keys-1, power=s.power+4))]
        return actions
    if s.room == "loja":
        stock = [(0.65, "lente"), (0.35, "curativo")]
        actions = {"guardar": reveal("mercado", stock)}
        if s.coins >= 5:
            actions["comprar_amplificador"] = reveal("mercado", stock, coins=s.coins-5, power=s.power+1)
        if s.coins >= 3 and s.hp < 6:
            actions["comprar_curativo"] = reveal("mercado", stock, coins=s.coins-3, hp=min(6, s.hp+1))
        return actions
    if s.room == "mercado":
        actions = {"seguir": certain("chefe")}
        if s.offer == "lente" and s.coins >= 7:
            actions["comprar_lente"] = certain("chefe", coins=s.coins-7, power=s.power+2+int(s.build=="rapida"))
        if s.offer == "curativo" and s.coins >= 4 and s.hp < 6:
            actions["comprar_curativo"] = certain("chefe", coins=s.coins-4, hp=min(6, s.hp+2))
        return actions
    if s.room == "desvio":
        risk = 0.25 if s.memory == "passagem pouco perigosa" else 0.65
        return {"descansar_e_seguir": certain("chefe", hp=min(6, s.hp+1)),
                "explorar_desvio": [(risk, to("premio", hp=max(0, s.hp-2))),
                                    (1-risk, to("premio"))]}
    if s.room == "premio":
        return {"pegar_amplificador": certain("chefe", power=s.power+2+int(s.build=="pesada")),
                "pegar_curativo": certain("chefe", hp=min(6, s.hp+1))}
    if s.room == "troca":
        stock = [(0.7, "distribuidor"), (0.3, "adaptador")]
        return {"manter_escudo": reveal("oficina", stock),
                "trocar_por_conversor": reveal("oficina", stock, active="conversor")}
    if s.room == "oficina":
        actions = {"seguir": certain("enfermaria")}
        if s.active == "conversor" and s.coins >= 3:
            gain = 2 + int(s.offer == "distribuidor") + int(s.build == "rapida")
            actions["converter_moedas"] = certain("enfermaria", power=s.power+gain, coins=s.coins-3)
        return actions
    if s.room == "enfermaria":
        actions = {"seguir": certain("chefe")}
        if s.coins >= 5 and s.hp < 6:
            actions["comprar_curativo"] = certain("chefe", hp=min(6, s.hp+2), coins=s.coins-5)
        return actions
    raise ValueError(f"Sala desconhecida: {s.room}")


def values(s, depth):
    actions = transitions(s)

    def estimate(next_state):
        if depth <= 1 or next_state.hp <= 0 or next_state.room == "chefe":
            return boss_odds(next_state)
        return max(values(next_state, depth-1).values())

    return {name: sum(p*estimate(outcome) for p, outcome in outcomes)
            for name, outcomes in actions.items()}


def decide(s, depth):
    scores = values(s, depth)
    # Public action order prefers the direct, resource-preserving option in a tie.
    return max(scores, key=lambda action: round(scores[action], 12))


def trial_world(scenario, seed):
    rng = Random(f"isaac-strategy-v1/layout/{scenario}/{seed}")
    state = initial(scenario, rng)
    env = Random(f"isaac-strategy-v1/events/{scenario}/{seed}")
    return state, {room: env.random() for room in (*ROOMS, "chefe")}


def sample(outcomes, u):
    cumulative = 0.0
    for probability, outcome in outcomes:
        cumulative += probability
        if u < cumulative:
            return outcome
    raise ValueError(f"Distribuição inválida ou sorteio fora do intervalo: {u}")


def play(start, draws, depth):
    s = start
    spent = Counter()
    steps = []
    while s.room != "chefe" and s.hp > 0:
        choice = decide(s, depth)
        steps.append(choice)
        end = sample(transitions(s)[choice], draws[s.room])
        for resource in ("hp", "coins", "bombs", "keys"):
            spent[resource] += max(0, getattr(s, resource)-getattr(end, resource))
        s = end
    odds = boss_odds(s)
    return {"win": draws["chefe"] < odds, "reached": s.room == "chefe",
            "odds": odds, "spent": spent, "steps": steps, "final": s}


def summarize(runs):
    return {"n": len(runs), "wins": sum(r["win"] for r in runs),
            "wins_expected": round(sum(r["odds"] for r in runs), 3),
            "boss_reached": sum(r["reached"] for r in runs),
            "mean_cost": {k: round(mean(r["spent"][k] for r in runs), 4)
                          for k in ("hp", "coins", "bombs", "keys")},
            "first_actions": dict(sorted(Counter(r["steps"][0] for r in runs).items()))}


def compare(pairs):
    a, b = zip(*pairs)
    return {"greedy": summarize(a), "planner": summarize(b),
            "planner_only_wins": sum(y["win"] and not x["win"] for x, y in pairs),
            "greedy_only_wins": sum(x["win"] and not y["win"] for x, y in pairs),
            "different_first_actions": sum(x["steps"][0] != y["steps"][0] for x, y in pairs)}


def evaluate(split):
    seeds = SPLITS[split]
    all_pairs, by_scenario = [], {}
    for scenario in SCENARIOS:
        pairs = []
        for seed in seeds:
            start, draws = trial_world(scenario, seed)
            pairs.append((play(start, draws, 1), play(start, draws, HORIZON)))
        all_pairs.extend(pairs)
        by_scenario[scenario] = compare(pairs)
    return {"version": 1, "split": split, "seed_first": seeds.start, "seed_last": seeds.stop-1,
            "horizon": HORIZON, "model_sha256": hashlib.sha256(Path(__file__).read_text(encoding="utf-8").encode("utf-8")).hexdigest(),
            "total": compare(all_pairs), "scenarios": by_scenario}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--split", choices=SPLITS, default="dev")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    report = json.dumps(evaluate(args.split), indent=2, ensure_ascii=False) + "\n"
    if args.output:
        args.output.write_text(report, encoding="utf-8")
    else:
        print(report, end="")
