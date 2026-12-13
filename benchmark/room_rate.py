"""Mede ciclos completos da mesma sala em uma sessão real do Isaac.

Uso: python benchmark/room_rate.py caminho/para/log.txt

Cada linha relevante contém ISAAC_BENCH seguido de JSON. No primeiro tick de
combate, grave event=start, attempt, wall_ms e room (identificador da sala).
Ao terminar, grave event=end, attempt, wall_ms e outcome (clear/death/timeout).
Use um relógio monotônico da sessão, em milissegundos, que continue durante o
reset. A taxa usa o tempo entre o primeiro e o último início, incluindo resets.
O último início apenas fecha a janela. Para medir N ciclos, registre N+1 inícios.
"""

import argparse
from collections import Counter
import json
from pathlib import Path
from statistics import median


MARKER = "ISAAC_BENCH "


def records(lines):
    for number, line in enumerate(lines, 1):
        if MARKER in line:
            try:
                record = json.loads(line.partition(MARKER)[2])
                if not isinstance(record, dict):
                    raise ValueError("evento precisa ser um objeto")
                for key in ("attempt", "wall_ms"):
                    if type(record.get(key)) is not int or record[key] < 0:
                        raise ValueError(f"{key} inválido")
                yield record
            except ValueError as exc:
                raise ValueError(f"linha {number}: {exc}") from exc


def measure(lines):
    return measure_records(records(lines))


def measure_records(events):
    start = end = None
    outcomes = Counter()
    elapsed_ms = combat_ms = 0
    for event in events:
        kind = event.get("event")
        if kind == "start":
            if not isinstance(event.get("room"), str) or not event["room"].strip():
                raise ValueError("identificador da sala ausente")
            if start is not None:
                if not end or event["attempt"] != start["attempt"] + 1:
                    raise ValueError("ciclo sem fim ou numeração descontínua")
                if event["room"] != start["room"]:
                    raise ValueError("a sala mudou na mesma janela")
                if event["wall_ms"] < end["wall_ms"] or event["wall_ms"] <= start["wall_ms"]:
                    raise ValueError("relógio regressivo ou ciclo de duração zero")
                elapsed_ms += event["wall_ms"] - start["wall_ms"]
                combat_ms += end["wall_ms"] - start["wall_ms"]
                outcomes[end["outcome"]] += 1
            start, end = event, None
        elif kind == "end":
            if not start or end or event["attempt"] != start["attempt"]:
                raise ValueError("fim sem início correspondente ou duplicado")
            if event["wall_ms"] < start["wall_ms"] or event.get("outcome") not in ("clear", "death", "timeout"):
                raise ValueError("tempo ou desfecho inválido no fim de tentativa")
            end = event
        else:
            raise ValueError(f"tipo de evento inesperado: {kind}")
    if not elapsed_ms:
        raise ValueError("é preciso ao menos um ciclo entre dois inícios de combate")
    count = sum(outcomes.values())
    return {"room": start["room"], "cycles": count, "outcomes": dict(outcomes),
            "window_seconds": elapsed_ms / 1000, "combat_seconds": combat_ms / 1000,
            "reset_seconds": (elapsed_ms - combat_ms) / 1000,
            "attempts_per_hour": count * 3_600_000 / elapsed_ms}


def summarize_aim(ends):
    decision_ticks = line_ticks = tear_hits = censored_line = censored_hit = hits_before_line = 0
    observed_without_line = 0
    line_durations, hit_delays = [], []
    for event in ends:
        trace = event.get("aim_trace")
        if not isinstance(trace, dict) or trace.get("version") != 1:
            raise ValueError("rastreio da mira ausente ou incompatível")
        total, aligned, hits = (trace.get(key) for key in ("decision_ticks", "line_ticks", "tear_hits"))
        stop = event.get("ticks")
        if (any(type(n) is not int or n < 0 for n in (total, aligned, hits, stop))
                or aligned > total or total != stop - 1 or not isinstance(trace.get("episodes"), list)):
            raise ValueError("contadores inválidos no rastreio da mira")
        decision_ticks += total
        line_ticks += aligned
        tear_hits += hits
        last_loss = 0
        for episode in trace["episodes"]:
            if not isinstance(episode, dict):
                raise ValueError("episódio de mira inválido")
            loss, recovery, hit, hit_id = (episode.get(key) for key in (
                "loss_tick", "recovery_tick", "hit_tick", "hit_id",
            ))
            if type(loss) is not int or not last_loss < loss < stop or episode.get("stop_tick") != stop:
                raise ValueError("limites inválidos no episódio de mira")
            last_loss = loss
            if recovery is None:
                censored_line += 1
                observed_without_line += stop - loss
            elif type(recovery) is int and loss < recovery < stop:
                line_durations.append(recovery - loss)
                observed_without_line += recovery - loss
            else:
                raise ValueError("recuperação fora do episódio de mira")
            if hit is None and hit_id is None:
                censored_hit += 1
            elif type(hit) is int and loss <= hit <= stop and type(hit_id) is int and 1 <= hit_id <= hits:
                hit_delays.append(hit - loss)
                hits_before_line += recovery is None or hit < recovery
            else:
                raise ValueError("acerto fora do episódio de mira")
    return {
        "decision_ticks": decision_ticks,
        "line_ticks": line_ticks,
        "tear_hits": tear_hits,
        "episodes": len(line_durations) + censored_line,
        "observed_without_line_ticks": observed_without_line,
        "line_censored": censored_line,
        "median_line_recovery_ticks": median(line_durations) if line_durations else None,
        "hit_censored": censored_hit,
        "hits_before_line": hits_before_line,
        "median_next_hit_ticks": median(hit_delays) if hit_delays else None,
    }


def measure_ab(lines, challenger="firelane-threat-ab-v1", *, aim=False):
    contact = challenger == "firelane-short-search-contact-v3"
    aim_bias = challenger == "firelane-short-search-aim-v2"
    if contact:
        baseline = "firelane-short-search-aim-v2"
    else:
        baseline = "firelane-short-search-v1" if aim_bias else "firelane-v1"
    blocks = {}
    for event in records(lines):
        condition = event.get("condition")
        if type(condition) is not int or condition not in range(1, 5):
            raise ValueError("bloco A/B inválido")
        if blocks and condition < len(blocks):
            raise ValueError("blocos A/B intercalados")
        blocks.setdefault(condition, []).append(event)
    if list(blocks) != [1, 2, 3, 4]:
        raise ValueError("esperados quatro blocos A/B em ordem")

    summary = []
    for events, policy in zip(blocks.values(), (
        baseline, challenger, challenger, baseline,
    )):
        if len(events) != 13 or events[0]["attempt"] != 1 or events[-1].get("event") != "start":
            raise ValueError("cada bloco deve conter seis ciclos completos")
        if any(event.get("policy") != policy for event in events):
            raise ValueError("política inesperada no bloco A/B")
        result = measure_records(events)
        result["policy"] = policy
        ends = [event for event in events if event["event"] == "end"]
        for key, group in (("starting_hp", events[::2]), ("hp_loss", ends), ("model_rejections", ends)):
            values = [event.get(key) for event in group]
            if any(type(value) is not int or value < 0 for value in values):
                raise ValueError(f"campo ausente ou inválido no bloco A/B: {key}")
            result[key] = values if key == "starting_hp" else sum(values)
        queries_recorded = ["model_queries" in event for event in ends]
        if any(queries_recorded):
            if not all(queries_recorded):
                raise ValueError("contador de consultas ausente em parte do bloco")
            queries = [event["model_queries"] for event in ends]
            if any(type(count) is not int or count < event["model_rejections"]
                   for count, event in zip(queries, ends)):
                raise ValueError("contagem de consultas incompatível com os vetos")
            if policy == "firelane-v1" and any(queries):
                raise ValueError("a regra de referência consultou o modelo")
            result["model_queries"] = sum(queries)
            result["attempts_with_queries"] = sum(count > 0 for count in queries)
            result["attempts_with_rejections"] = sum(event["model_rejections"] > 0 for event in ends)
        else:
            result["model_queries"] = None
        if contact or aim_bias or challenger == "firelane-short-search-v1":
            overrides = [event.get("motion_overrides") for event in ends]
            if any(type(count) is not int or count < 0 for count in overrides):
                raise ValueError("contador de mudanças de movimento ausente ou inválido")
            if policy == "firelane-v1" and any(overrides):
                raise ValueError("a regra de referência registrou mudanças de movimento")
            result["motion_overrides"] = sum(overrides)
            result["attempts_with_overrides"] = sum(count > 0 for count in overrides)
        if aim_bias:
            aim_overrides = [event.get("aim_overrides") for event in ends]
            if any(type(count) is not int or count < 0 for count in aim_overrides):
                raise ValueError("contador de preferência por linha de tiro inválido")
            if policy == baseline and any(aim_overrides):
                raise ValueError("a busca anterior registrou preferência por linha de tiro")
            result["aim_overrides"] = sum(aim_overrides)
            result["attempts_with_aim_overrides"] = sum(count > 0 for count in aim_overrides)
        if contact:
            contact_overrides = [event.get("contact_overrides") for event in ends]
            if any(type(count) is not int or count < 0 for count in contact_overrides):
                raise ValueError("contador de esquivas de contato inválido")
            if policy == baseline and any(contact_overrides):
                raise ValueError("a busca anterior registrou esquivas da camada de contato")
            result["contact_overrides"] = sum(contact_overrides)
            result["attempts_with_contact_overrides"] = sum(count > 0 for count in contact_overrides)
        if aim or aim_bias or contact:
            result["aim"] = summarize_aim(ends)
        summary.append(result)
    rooms = [result["room"] for result in summary]
    if rooms[0] != rooms[1] or rooms[2] != rooms[3] or rooms[0] == rooms[2]:
        raise ValueError("salas A/B incompatíveis")
    if len({hp for result in summary for hp in result["starting_hp"]}) != 1:
        raise ValueError("vida inicial diferente entre repetições")
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("log", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--ab", action="store_true", help="resume os quatro blocos do comando isaacpilot ab")
    mode.add_argument("--search-ab", action="store_true", help="resume os quatro blocos do comando isaacpilot searchab")
    mode.add_argument("--aim-ab", action="store_true", help="resume o A/B da busca com rastreio de mira")
    mode.add_argument("--aim-bias-ab", action="store_true", help="compara a busca com e sem preferência de mira")
    mode.add_argument("--contact-ab", action="store_true", help="compara a busca com e sem a camada de esquiva de contato")
    args = parser.parse_args()
    try:
        with args.log.open(encoding="utf-8-sig", errors="replace") as stream:
            if args.contact_ab:
                result = measure_ab(stream, challenger="firelane-short-search-contact-v3")
            elif args.aim_bias_ab:
                result = measure_ab(stream, challenger="firelane-short-search-aim-v2")
            elif args.search_ab or args.aim_ab:
                result = measure_ab(stream, challenger="firelane-short-search-v1", aim=args.aim_ab)
            elif args.ab:
                result = measure_ab(stream)
            else:
                result = measure(stream)
            print(json.dumps(result, ensure_ascii=False, indent=2))
    except (ValueError, OSError) as exc:
        parser.exit(2, f"Falha na medição: {exc}\n")


if __name__ == "__main__":
    main()
