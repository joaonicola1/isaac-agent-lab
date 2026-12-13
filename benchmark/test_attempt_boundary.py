"""Regressões de associação entre as duas fontes de uma única partida."""
import json
import unittest

from run_audit import summarize


def run(kind, **fields):
    return "ISAAC_RUN " + json.dumps(dict(event=kind, **fields))


def audit(kind, seq=1, **fields):
    if kind == "start":
        fields.update(seed="TEST 0001", continued=False)
    return "ISAAC_AUDIT " + json.dumps(dict(event=kind, seq=seq, stage=1,
                                            stage_type=0, room_id=84, **fields))


class AttemptBoundaryTests(unittest.TestCase):
    def test_reject_mixed_or_orphaned_controller_events(self):
        start = run("start")
        end = run("end", outcome="death")
        a = audit("start")
        b = audit("end", 2)
        damage = run("damage", stage=1, stage_type=0, hp_before=6, hp_after=4)
        for rows in ([start, end, a], [end, a], [a, end], [a, damage],
                     [a, b, start, end], [a, start, start], [start, a, end, end],
                     [a, start, end, damage], [start, a, end, start]):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                summarize(rows)

    def test_reject_conflicting_identity(self):
        a = audit("start")
        r = run("start", run_id="first")
        for rows in ([run("start", seed="OTHER"), a],
                     [a, run("start", seed="OTHER")],
                     [a, r, run("end", run_id="second")],
                     [a, r, run("end")],
                     [a, r, run("progress", run_id="second")],
                     [r, audit("start", run_id="second")],
                     [audit("start", run_id="first"), run("start")],
                     [audit("start", run_id="second"), r],
                     [audit("start", run_id="first"), audit("end", 2, run_id="other")],
                     [a, run("start", seed=" ")],
                     [a, run("start", run_id=1)]):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                summarize(rows)

    def test_preserve_both_callback_orders_and_distinct_end_reasons(self):
        a = audit("start", run_id="first")
        r = run("start", seed="test0001", run_id="first")
        end = run("end", run_id="first", outcome="stalled")
        exit_event = audit("end", 2, run_id="first", outcome="exit")
        for starts in ([a, r], [r, a]):
            for ends in ([end, exit_event], [exit_event, end]):
                report = summarize(starts + ends)
                self.assertEqual(report["controller_end"]["outcome"], "stalled")
                self.assertEqual(report["audit_end"]["outcome"], "exit")

    def test_partial_and_legacy_captures(self):
        a = audit("start")
        for rows in ([a], [run("start"), a], [a, run("start", run_id="one")]):
            self.assertIsNone(summarize(rows)["controller_end"])
        rows = [run("start"), a, run("end", outcome="death")]
        self.assertEqual(summarize(rows)["controller_end"]["outcome"], "death")
