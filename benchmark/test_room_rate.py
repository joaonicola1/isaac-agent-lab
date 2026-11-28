"""Casos sintéticos para o medidor. Nenhuma medição de hardware é inferida aqui."""

import json
import unittest

from room_rate import measure


def sample(kind, number, time_ms, value):
    key = "room" if kind == "start" else "outcome"
    return "[INFO] - Lua Debug: ISAAC_BENCH " + json.dumps(
        {"event": kind, "attempt": number, "wall_ms": time_ms, key: value})


class RoomRateTest(unittest.TestCase):
    def test_counts_only_start_to_start_cycles_and_includes_resets(self):
        log = ["ordinary game log", sample("start", 1, 1000, "A"), sample("end", 1, 2000, "clear"),
               sample("start", 2, 3000, "A"), sample("end", 2, 5000, "death"),
               sample("start", 3, 6000, "A"), sample("end", 3, 6200, "clear")]
        result = measure(log)
        self.assertEqual((result["cycles"], result["window_seconds"], result["attempts_per_hour"]), (2, 5, 1440))
        self.assertEqual((result["combat_seconds"], result["reset_seconds"]), (3, 2))
        self.assertEqual(result["outcomes"], {"clear": 1, "death": 1})

    def test_refuses_incomparable_or_unfinished_windows(self):
        first = sample("start", 1, 100, "A")
        end = sample("end", 1, 200, "clear")
        next_start = sample("start", 2, 300, "A")
        for events in ([], [first, end], [first, next_start], [first, end, end],
                       [first, end, sample("start", 2, 300, "B")],
                       [first, end, sample("start", 2, 150, "A")],
                       [first, end, sample("start", 3, 300, "A")],
                       [first, sample("end", 2, 200, "clear"), next_start]):
            with self.subTest(events=events), self.assertRaises(ValueError):
                measure(events)


if __name__ == "__main__":
    unittest.main()
