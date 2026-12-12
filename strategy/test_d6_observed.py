from dataclasses import replace
import unittest

import d6_observed as model


class ObservedTests(unittest.TestCase):
    def test_no_seed_reuse_across_blocks_or_experiments(self):
        used = set(model.sim.SEEDS)
        for data in (model.d6.SEEDS, model.fixed.SPLITS):
            for seeds in data.values():
                used.update(seeds)
        for i in range(model.BLOCKS):
            for seeds in model.splits(i):
                self.assertTrue(used.isdisjoint(seeds))
                used.update(seeds)

    def test_estimate_removes_natural_frequency_and_handles_limits(self):
        rate = model.Frequency()
        self.assertEqual(rate.estimate(.25), .25)
        rate.add(1., True)
        self.assertEqual(rate.estimate(.25), .25)
        rate.add(.2, False)
        self.assertEqual(rate.estimate(.25), 0)
        rate.add(.2, True)
        self.assertAlmostEqual(rate.estimate(.25), .375)
        self.assertEqual(model.Frequency(2, 2, .9).estimate(.25), 1.)

    def test_calibration_uses_observed_item_and_hp_loss(self):
        state, _ = model.d6.world("sinergia", 123)
        after = replace(state, offer="neutro", charge=0)
        back = replace(state, phase="regresso", return_risk=.3)
        hit = replace(back, stats=replace(back.stats, hp=back.stats.hp-1))
        fitted, _ = model.fit([(state, "rerrolar", after), (back, "voltar", hit)])
        self.assertEqual(fitted, model.sim.Stress(1., 1.))
        self.assertEqual(model.fit([])[0], model.fixed.ASSUMED)

    def test_exploration_legal_and_shared_unchanged_baseline(self):
        for family in model.d6.FAMILIES:
            for seed in range(10):
                state, _ = model.d6.world(family, seed)
                for before, action, after in model.explore(family, seed, model.sim.Stress(1., 1.)):
                    self.assertEqual(before, state)
                    self.assertIn(action, model.d6.actions(before))
                    state = after
                    if action == "rerrolar":
                        self.assertEqual(after.offer, "neutro")
                    if action == "voltar":
                        self.assertEqual(after.stats.hp, before.stats.hp - 1)
                self.assertFalse(model.d6.actions(state))
            result = model.compare(family, 808, model.fixed.REGIMES[2], model.fixed.ASSUMED)
            self.assertEqual(result["observado"], result["conservador"])

    def test_reject_partial_report(self):
        with self.assertRaises(ValueError):
            model.summarize([])
