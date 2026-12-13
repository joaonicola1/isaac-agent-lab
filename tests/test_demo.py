import json
import unittest

from scripts.build_demo import ROOT, render, series
from scripts.extract_horfs import ROOM, extract


class DemoTests(unittest.TestCase):
    def test_published_comparison(self):
        for name, expected in [
            ("anterior", (0, 30517, 366318, 3600, 3264)),
            ("linha", (12, 12790.5, 161169, 1549, 747)),
        ]:
            with self.subTest(name=name):
                arm = series(name)
                self.assertEqual(arm["room"], ROOM)
                frames = [f for t in arm["trials"] for f in t["frames"]]
                self.assertEqual((arm["clears"], arm["median"], sum(
                    t["cycle"] for t in arm["trials"]), len(frames),
                    sum(f[2] for f in frames)), expected)

    def test_offline_page_is_current(self):
        self.assertTrue((ROOT / "index.html").read_text(encoding="utf-8") == render(),
                        "regenere a página com python scripts/build_demo.py")

    def test_extract_keeps_only_public_fields_and_complete_cycles(self):
        source = []
        for attempt in range(1, 14):
            start = dict(event="start", attempt=attempt, wall_ms=12345 + attempt * 300,
                         room=ROOM, enemies=4, obstacles=12, name="private")
            obs = dict(event="obs", player=dict(x=81.4, y=123.2, vx=0.3, vy=0),
                       entities=[dict(kind="enemy", x=56, y=123, name="private")])
            end = dict(event="end", attempt=attempt, ticks=3, outcome="clear",
                       wall_ms=start["wall_ms"] + 100)
            source.extend(["private", "ISAAC_BENCH " + json.dumps(start),
                           "ISAAC_AGENT " + json.dumps(obs), "ISAAC_BENCH " + json.dumps(end)])
        markers, samples = extract(source)
        self.assertNotIn("private", markers)
        self.assertIn('"wall_ms":0,', markers.splitlines()[0])
        self.assertEqual(samples, [[[81, 123, 0, [[56, 123]], []]]] * 12)
        with self.assertRaises(ValueError):
            extract(source[:-4])
