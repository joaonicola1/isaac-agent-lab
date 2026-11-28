"""Casos sintéticos para o medidor. Nenhuma medição de hardware é inferida aqui."""

import json
import unittest

from room_rate import MARKER, measure, measure_ab, summarize_aim


def sample(kind, number, time_ms, value):
    key = "room" if kind == "start" else "outcome"
    return "[INFO] - Lua Debug: ISAAC_BENCH " + json.dumps(
        {"event": kind, "attempt": number, "wall_ms": time_ms, key: value})


class RoomRateTest(unittest.TestCase):
    def test_aim_keeps_observed_recovery_and_censoring_separate(self):
        trace = {
            "version": 1, "decision_ticks": 19, "line_ticks": 10, "tear_hits": 1,
            "episodes": [
                {"loss_tick": 3, "recovery_tick": 6, "hit_tick": 8, "hit_id": 1, "stop_tick": 20},
                {"loss_tick": 7, "recovery_tick": 12, "hit_tick": 8, "hit_id": 1, "stop_tick": 20},
                {"loss_tick": 19, "stop_tick": 20},
            ],
        }
        result = summarize_aim([{"ticks": 20, "aim_trace": trace}])
        self.assertEqual(result["tear_hits"], 1)
        self.assertEqual(result["observed_without_line_ticks"], 9)
        self.assertEqual(result["median_line_recovery_ticks"], 4)
        self.assertEqual(result["median_next_hit_ticks"], 3)
        self.assertEqual((result["line_censored"], result["hit_censored"], result["hits_before_line"]), (1, 1, 1))
        with self.assertRaisesRegex(ValueError, "rastreio da mira ausente"):
            summarize_aim([{"ticks": 20}])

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

        v2 = "firelane-short-search-aim-v2"
        aim_log = []
        for line in search_log:
            event = json.loads(line.partition(MARKER)[2])
            event["policy"] = v2 if event["policy"] == challenger else challenger
            if event["event"] == "end":
                event.update(ticks=20, aim_overrides=int(event["policy"] == v2),
                             aim_trace={"version": 1, "decision_ticks": 19,
                                        "line_ticks": 10, "tear_hits": 1, "episodes": []})
            aim_log.append(MARKER + json.dumps(event))
        aim_result = measure_ab(aim_log, challenger=v2)
        self.assertEqual([block["aim_overrides"] for block in aim_result], [0, 6, 6, 0])
        self.assertEqual(aim_result[1]["aim"]["line_ticks"], 60)
        aim_log[1] = aim_log[1].replace('"aim_overrides": 0', '"aim_overrides": 1')
        with self.assertRaisesRegex(ValueError, "busca anterior"):
            measure_ab(aim_log, challenger=v2)

        v3 = "firelane-short-search-contact-v3"
        contact_log = []
        for line in aim_log:
            event = json.loads(line.partition(MARKER)[2])
            event["policy"] = v3 if event["policy"] == v2 else v2
            if event["event"] == "end":
                event["contact_overrides"] = int(event["policy"] == v3)
            contact_log.append(MARKER + json.dumps(event))
        contact_result = measure_ab(contact_log, challenger=v3)
        self.assertEqual([block["contact_overrides"] for block in contact_result], [0, 6, 6, 0])
        contact_log[1] = contact_log[1].replace('"contact_overrides": 0', '"contact_overrides": 1')
        with self.assertRaisesRegex(ValueError, "camada de contato"):
            measure_ab(contact_log, challenger=v3)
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
