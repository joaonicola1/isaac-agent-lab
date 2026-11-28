import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from probe_steam import inspect
from replay import MARKER, summarize
from rules import decide

FIXTURE = Path(__file__).resolve().parents[1] / "examples/synthetic.log"


def line(event):
    return MARKER + json.dumps(event)


class ReplayTests(unittest.TestCase):
    def setUp(self):
        self.lines = FIXTURE.read_text(encoding="utf-8").splitlines()
        self.events = [json.loads(s.partition(MARKER)[2]) for s in self.lines if MARKER in s]

    def test_fixture_and_throughput_formula(self):
        actions = []
        report = summarize(self.lines, actions.append, wall_seconds=60)
        self.assertEqual(report["wins"], 1)
        self.assertEqual(report["room_attempts_per_hour"], 120)
        self.assertEqual([a["score"] for a in report["attempts"]], [9900, None])
        self.assertEqual([(a["move"], a["shoot"]) for a in actions],
                         [("idle", "idle"), ("up", "right"), ("left", "right")])

    def test_end_of_file_and_missing_terminal(self):
        self.assertEqual(summarize(self.lines[:-1])["attempts"][-1]["result"], "incomplete")
        lines = [line(e) for e in self.events if e.get("reason") != "mom"]
        self.assertEqual([a["result"] for a in summarize(lines)["attempts"]], ["incomplete", "loss"])
        with self.assertRaises(ValueError):
            summarize(lines, wall_seconds=60)

    def test_loss_of_packet_and_duplicate(self):
        for lines in [self.lines[:3] + self.lines[4:], self.lines[:3] + self.lines[2:]]:
            with self.subTest(lines=lines), self.assertRaisesRegex(ValueError, "linha"):
                summarize(lines)

    def test_reject_bad_observation(self):
        obs = next(e for e in self.events if e["event"] == "obs")
        obs["player"]["vx"] = float("nan")
        with self.assertRaisesRegex(ValueError, "vetor"):
            summarize(map(line, self.events))

    def test_clear_without_combat(self):
        next(e for e in self.events if e["event"] == "combat")["event"] = "clear"
        with self.assertRaisesRegex(ValueError, "sem combate"):
            summarize(map(line, self.events))

    def test_reject_unusable_windows(self):
        for seconds in [0, -10, 0.05, float("inf")]:
            with self.subTest(seconds=seconds), self.assertRaises(ValueError):
                summarize(self.lines, wall_seconds=seconds)

    def test_noise_or_malformed_record(self):
        for rows in [["[INFO] - other"], [MARKER + "{"]]:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                summarize(rows)

    def test_game_time_penalty_is_in_ticks(self):
        end = next(e for e in self.events if e.get("reason") == "mom")
        end.update(tick=61, ms=4000)
        report = summarize(map(line, self.events))
        self.assertEqual(report["attempts"][0]["score"], 9898)

    def test_policy_ties_and_receding_projectile(self):
        player = dict(x=0, y=0, vx=0, vy=0)
        targets = [dict(player, x=40, kind="enemy"), dict(player, x=-40, kind="enemy"),
                   dict(player, y=20, vy=8, kind="projectile")]
        for entities in [targets, list(reversed(targets))]:
            self.assertEqual(decide(player, entities), {"move": "right", "shoot": "left"})


class SteamTests(unittest.TestCase):
    def test_secondary_library_with_spaces(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            other = root / "Other Library"
            (root / "steamapps").mkdir()
            (other / "steamapps/common/Isaac").mkdir(parents=True)
            (other / "steamapps/common/Isaac/isaac-ng.exe").touch()
            (root / "steamapps/libraryfolders.vdf").write_text(
                f'"path" "{other.as_posix()}"\n"250900" "8888888"\n', encoding="utf-8")
            (other / "steamapps/appmanifest_250900.acf").write_text(
                '"appid" "250900"\n"installdir" "Isaac"\n"buildid" "22"\n', encoding="utf-8")
            found = inspect(root)
            self.assertEqual(len(found["libraries"]), 2)
            self.assertEqual(found["installations"][0]["buildid"], "22")
            self.assertTrue(found["installations"][0]["executable_present"])

    def test_missing_library_file(self):
        with TemporaryDirectory() as temp:
            found = inspect(Path(temp))
            self.assertEqual(found["installations"], [])
            self.assertTrue(found["diagnostics"])
