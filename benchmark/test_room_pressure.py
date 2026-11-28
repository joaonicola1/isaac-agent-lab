import json
import unittest

from room_pressure import analyze


def marker(event, attempt, ms, **fields):
    return "ISAAC_BENCH " + json.dumps(dict(event=event, attempt=attempt, wall_ms=ms, **fields))


def obs(n):
    return "ISAAC_AGENT " + json.dumps({"event": "obs", "entities": [{"kind": "projectile"}] * n})


class PressureTest(unittest.TestCase):
    def test_combat_observations_only_and_missing_grid(self):
        lines = [obs(99), marker("start", 1, 10, room="A"), obs(0), obs(2),
                 marker("end", 1, 20, outcome="clear"), obs(20), marker("start", 2, 110, room="A"), obs(99)]
        result = analyze(lines)
        self.assertEqual(result["observations"], 2)
        self.assertEqual(result["sampled_peak_projectiles"], 2)
        self.assertEqual(result["mean_projectiles_per_observation"], 1)
        self.assertEqual(result["projectile_observations_pct"], 50)
        self.assertEqual(result["clears_per_hour"], 36_000)
        self.assertIsNone(result["obstacles_min_max"])

    def test_grid_verification(self):
        end = marker("end", 1, 20, outcome="timeout")
        sentinel = marker("start", 2, 110, room="A")
        for total in (2, 5):
            lines = [marker("start", 1, 10, room="A", grid={"rock": 2}, obstacles=total), obs(0), end, sentinel]
            if total == 2:
                self.assertEqual(analyze(lines)["obstacles_min_max"], [2, 2])
            else:
                with self.assertRaises(ValueError):
                    analyze(lines)
