from unittest import TestCase
from unittest.mock import patch

import d6_shift as shift


class ShiftTests(TestCase):
    def test_new_non_overlapping_seeds(self):
        old = shift.old
        used = set(old.sim.SEEDS)
        for prior in (*old.d6.SEEDS.values(), *old.fixed.SPLITS.values()):
            used.update(prior)
        for i in range(old.BLOCKS):
            for seeds in old.splits(i):
                used.update(seeds)
        for i in range(shift.BLOCKS):
            for seeds in shift.splits(i):
                self.assertTrue(used.isdisjoint(seeds))
                used.update(seeds)

    def test_partial_window_and_no_evidence(self):
        empty = dict(observed=0, expected=0, count=0)
        sample = dict(observed=7, expected=2, count=10)
        result = shift.recent_model(dict(neutral=sample, damage=empty))
        self.assertEqual(result, shift.sim.Stress(7/16, .25))

    def test_environment_only_receives_frozen_models_after_calibration(self):
        regimes = shift.REGIMES
        calls = []

        def calibration(seeds, regime):
            self.assertFalse(calls)
            self.assertTrue(set(seeds).isdisjoint([999]))
            sample = dict(count=8, observed=4, expected=0)
            return shift.sim.Stress(.1, .2), dict(neutral=sample, damage=sample)

        def play(start, tape, extra, regime, belief):
            calls.append((regime, belief))
            return (0, 0., 0, 0)

        with patch.object(shift, "calibrate", calibration), patch.object(shift.sim, "play", play), \
                patch.object(shift, "splits", return_value=([101], [202], [999])):
            block = shift.evaluate(0)
        self.assertEqual(len(block["cells"]), len(regimes)**2)
        for env in regimes:
            self.assertEqual({m for r, m in calls if r == env}, {
                shift.sim.Stress(.1, .2), shift.old.fixed.ASSUMED, shift.sim.Stress(.375, .375)})

    def test_summary_requires_complete_grid(self):
        with self.assertRaises(ValueError):
            shift.summarize([dict(block=i, cells=[]) for i in range(shift.BLOCKS)])
