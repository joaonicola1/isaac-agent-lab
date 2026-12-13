import json
import unittest

from run_audit import summarize


def log(events):
    return ["ISAAC_AUDIT " + json.dumps(dict(seq=i, tick=i, stage=1, stage_type=0, room_id=84,
                                              visit=1, **data)) for i, data in enumerate(events, 1)]


class AuditTest(unittest.TestCase):
    def test_ordered_offers_bosses_and_floor_damage(self):
        lines = log([dict(event="start", seed="TEST", continued=False), dict(event="room", room_type=2),
                     dict(event="pedestal_offer", item_id=9, price=15),
                     dict(event="active_state", item_id=105, slot=0, charge=6),
                     dict(event="d6_pedestal_ready", item_id=9, price=15),
                     dict(event="active_use", item_id=105, slot=0),
                     dict(event="boss_seen", type=501), dict(event="boss_death", type=501)])
        lines.insert(0, 'ISAAC_RUN {"event":"start","seed":"TEST"}')
        lines.append('ISAAC_RUN {"event":"damage","stage":1,"stage_type":0,"hp_before":6,"hp_after":4}')
        result = summarize(lines)
        self.assertEqual(result["room_route"][0]["room_type"], 2)
        self.assertEqual(result["pedestal_offers"][0]["price"], 15)
        self.assertEqual([e["event"] for e in result["active_events"]], ["active_state", "active_use"])
        self.assertEqual(result["d6_pedestal_observations"][0]["item_id"], 9)
        self.assertEqual([e["event"] for e in result["boss_events"]], ["boss_seen", "boss_death"])
        self.assertEqual(result["damage_by_floor"][0]["half_hearts_lost"], 2)

    def test_distinguishes_contact_from_inventory_and_resources(self):
        events = [dict(event="start", seed="TEST", continued=False), dict(event="room"),
                  dict(event="starting_item", item_id=2, before=0, after=1),
                  dict(event="pedestal_contact", item_id=3, pedestal_seed=7),
                  dict(event="pedestal_contact", item_id=4, pedestal_seed=8),
                  dict(event="item_change", item_id=4, name="Item", before=0, after=1, pedestal_seed=8),
                  dict(event="starting_resource", resource="keys", after=0),
                  dict(event="resource_change", resource="keys", before=0, after=1),
                  dict(event="resource_change", resource="keys", before=1, after=0)]
        result = summarize(log(events))
        self.assertEqual(result["pedestal_contacts"], 2)
        self.assertEqual([e["item_id"] for e in result["item_gains"]], [4])
        self.assertTrue(result["item_gains"][0]["pedestal_contact_confirmed"])
        self.assertEqual(result["item_gains"][0]["recent_contact"]["pedestal_seed"], 8)
        self.assertEqual(result["resources_end"]["keys"], 0)
        self.assertEqual(result["resource_gains"]["keys"], 1)
        self.assertIsNone(result["audit_end"])

    def test_missing_event_rejected(self):
        lines = log([dict(event="start", seed="TEST", continued=False), dict(event="room"), dict(event="end")])
        with self.assertRaises(ValueError):
            summarize([lines[0], lines[2]])

    def test_delayed_inventory_after_leaving_treasure_room(self):
        lines = log([dict(event="start", seed="TEST", continued=False),
                     dict(event="pedestal_contact", item_id=315, pedestal_seed=99),
                     dict(event="item_change", item_id=315, name="Strange Attractor", before=0, after=1)])
        fields = json.loads(lines[-1].partition("ISAAC_AUDIT ")[2])
        fields.update(room_id=83, visit=2, tick=40)
        lines[-1] = "ISAAC_AUDIT " + json.dumps(fields)
        gain = summarize(lines)["item_gains"][0]
        self.assertFalse(gain["pedestal_contact_confirmed"])
        self.assertEqual(gain["recent_contact"]["room_id"], 84)
