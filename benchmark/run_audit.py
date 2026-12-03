"""Resume uma única run a partir dos eventos ISAAC_AUDIT e ISAAC_RUN de um log."""

import argparse
import json
from pathlib import Path


def summarize(lines):
    seed = end = controller_end = None
    sequence = 0
    rooms, cleared, stages = set(), set(), []
    items, resources, initial, resource_gains, resource_losses = {}, {}, {}, {}, {}
    gains, contacts = [], {}
    route, offers, bosses = [], [], []
    active_events, d6_pedestals = [], []
    damage_by_floor = {}
    visits = 0
    for line in lines:
        if "ISAAC_RUN " in line:
            event = json.loads(line.partition("ISAAC_RUN ")[2])
            if event["event"] == "end":
                controller_end = event
            elif event["event"] == "damage":
                floor = event["stage"], event["stage_type"]
                loss = max(0, event["hp_before"] - event["hp_after"])
                damage_by_floor[floor] = damage_by_floor.get(floor, 0) + loss
        if "ISAAC_AUDIT " not in line:
            continue
        e = json.loads(line.partition("ISAAC_AUDIT ")[2])
        kind = e["event"]
        sequence += 1
        if e["seq"] != sequence or end is not None:
            raise ValueError("sequência descontínua ou mais de uma run no log")
        if kind == "start":
            if seed is not None or e["continued"]:
                raise ValueError("a captura deve conter uma única run desde o início")
            seed = e["seed"]
        if not seed:
            raise ValueError("início da auditoria ausente")
        location = (e["stage"], e["stage_type"], e["room_id"])
        if kind == "room":
            rooms.add(location)
            visits += 1
            route.append({key: e.get(key) for key in ("tick", "stage", "stage_type", "room_id", "room_type", "visit")})
            if location[:2] not in stages:
                stages.append(location[:2])
        elif kind == "room_status" and e["clear"]:
            cleared.add(location)
        elif kind == "pedestal_contact":
            contacts[e["visit"], e["pedestal_seed"], e["item_id"]] = e
        elif kind == "pedestal_offer":
            offers.append(e)
        elif kind in ("active_state", "active_use"):
            active_events.append(e)
        elif kind == "d6_pedestal_ready":
            d6_pedestals.append(e)
        elif kind in ("boss_seen", "boss_death"):
            bosses.append(e)
        elif kind in ("starting_item", "item_change"):
            item = e["item_id"]
            if items.get(item, 0) != e["before"]:
                raise ValueError("inventário descontínuo")
            items[item] = e["after"]
            if kind == "item_change" and e["after"] > e["before"]:
                pickup = {key: e[key] for key in ("item_id", "name", "tick", "stage", "room_id", "before", "after")}
                pickup["pedestal_contact_confirmed"] = (e["visit"], e.get("pedestal_seed"), item) in contacts
                # A aquisição pode aparecer no inventário após a animação e uma troca de sala.
                recent = [c for c in contacts.values() if c["item_id"] == item
                          and c["stage"] == e["stage"] and c["stage_type"] == e["stage_type"]
                          and c["visit"] in (e["visit"] - 1, e["visit"]) and 0 <= e["tick"] - c["tick"] <= 150]
                if len(recent) == 1:
                    pickup["recent_contact"] = {k: recent[0][k] for k in ("room_id", "visit", "tick", "pedestal_seed")}
                gains.append(pickup)
        elif kind in ("starting_resource", "resource_change"):
            name = e["resource"]
            if kind == "starting_resource":
                initial[name] = e["after"]
            else:
                if resources.get(name) != e["before"]:
                    raise ValueError("recursos descontínuos")
                delta = e["after"] - e["before"]
                changes = resource_gains if delta > 0 else resource_losses
                changes[name] = changes.get(name, 0) + abs(delta)
            resources[name] = e["after"]
        elif kind == "end":
            end = e
    if seed is None:
        raise ValueError("nenhuma run auditada")
    return {"seed": seed, "audit_events": sequence, "stages": stages, "room_visits": visits,
            "distinct_rooms": len(rooms), "distinct_rooms_cleared": len(cleared),
            "room_route": route, "pedestal_offers": offers, "boss_events": bosses,
            "active_events": active_events, "d6_pedestal_observations": d6_pedestals,
            "damage_by_floor": [{"stage": stage, "stage_type": stage_type, "half_hearts_lost": loss}
                                for (stage, stage_type), loss in sorted(damage_by_floor.items())],
            "pedestal_contacts": len(contacts), "item_gains": gains,
            "final_inventory": {i: n for i, n in items.items() if n},
            "resources_start": initial, "resource_gains": resource_gains,
            "resource_losses": resource_losses, "resources_end": resources,
            "audit_end": end, "controller_end": controller_end}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    try:
        with args.log.open(encoding="utf-8-sig", errors="replace") as stream:
            print(json.dumps(summarize(stream), ensure_ascii=False, indent=2))
    except (KeyError, TypeError, ValueError, OSError) as exc:
        parser.exit(2, f"Falha na auditoria: {exc}\n")
