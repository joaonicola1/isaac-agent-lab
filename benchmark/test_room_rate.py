"""Casos sintéticos para o medidor. Nenhuma medição de hardware é inferida aqui."""

import json
import unittest

from room_rate import MARKER, measure, measure_ab


def sample(kind, number, time_ms, value):
    key = "room" if kind == "start" else "outcome"
    return "[INFO] - Lua Debug: ISAAC_BENCH " + json.dumps(
        {"event": kind, "attempt": number, "wall_ms": time_ms, key: value})


class RoomRateTest(unittest.TestCase):
    def test_ab_counts_damage_and_rejects_unequal_starting_health(self):
        lines = []
        for condition in range(1, 5):
            baseline = condition in (1, 4)
            policy = "firelane-v1" if baseline else "firelane-threat-ab-v1"
            room = "d.73" if condition <= 2 else "d.76"
            for offset in range(13):
                attempt = offset // 2 + 1
                event = {"condition": condition, "policy": policy, "attempt": attempt, "wall_ms": 100 * offset}
                if offset % 2 == 0:
                    event.update(event="start", room=room, starting_hp=6)
                else:
                    event.update(event="end", outcome="clear", hp_loss=int(baseline),
                                 model_queries=0 if baseline else 3, model_rejections=int(not baseline))
                lines.append(MARKER + json.dumps(event))

        result = measure_ab(lines)
        self.assertEqual([block["hp_loss"] for block in result], [6, 0, 0, 6])
        self.assertEqual([block["model_rejections"] for block in result], [0, 6, 6, 0])
        self.assertEqual([block["model_queries"] for block in result], [0, 18, 18, 0])
        self.assertEqual(result[1]["attempts_with_queries"], 6)
        self.assertEqual(result[1]["attempts_with_rejections"], 6)
        legacy = [line.replace(', "model_queries": 0', '').replace(', "model_queries": 3', '') for line in lines]
        self.assertIsNone(measure_ab(legacy)[1]["model_queries"])
        broken = [line.replace('"model_queries": 3', '"model_queries": 0') for line in lines]
        with self.assertRaisesRegex(ValueError, "incompatível"):
            measure_ab(broken)

        challenger = "firelane-short-search-v1"
        search_log = []
        for line in lines:
            line = line.replace("firelane-threat-ab-v1", challenger)
            if '"event": "end"' in line:
                overrides = 2 if challenger in line else 0
                line = line[:-1] + f', "motion_overrides": {overrides}' + "}"
            search_log.append(line)
        search_result = measure_ab(search_log, challenger=challenger)
        self.assertEqual([block["motion_overrides"] for block in search_result], [0, 12, 12, 0])
        self.assertEqual(search_result[1]["attempts_with_overrides"], 6)
        with self.assertRaisesRegex(ValueError, "vida inicial diferente"):
            measure_ab([lines[0].replace('"starting_hp": 6', '"starting_hp": 5'), *lines[1:]])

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
