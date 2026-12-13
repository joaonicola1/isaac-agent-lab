import unittest
from dataclasses import replace
from unittest.mock import patch

import d6
import d6_sensitivity as stress


class RobustnessTests(unittest.TestCase):
    def test_seeds_are_new_and_extra_draws_repeat(self):
        for old in d6.SEEDS.values():
            self.assertTrue(set(old).isdisjoint(stress.SEEDS))
        self.assertEqual(stress.shocks("recarga", 19), stress.shocks("recarga", 19))
        self.assertNotEqual(stress.shocks("recarga", 19), stress.shocks("recarga", 20))

    def test_control_reproduces_original_without_known_rates(self):
        for family in d6.FAMILIES:
            for seed in range(6):
                state, tape = d6.world(family, seed)
                old = d6.play(state, tape, "d6_planejar")
                expected = (int(old["win"]), old["odds"], old["counts"]["rerrolar"], old["counts"]["voltar"])
                for informed in (True, False):
                    self.assertEqual(expected, stress.play(state,tape,stress.shocks(family, seed),
                                                           stress.Stress(0, 0),stress.Stress(0, 0) if informed else None))

    def test_effects_respect_original_offer_and_single_hit(self):
        state, _ = d6.world("sinergia", 0)
        _, branch = d6.outcomes(state, "rerrolar")
        for _, end in branch:
            self.assertEqual(stress.altered(state, "rerrolar", end).offer, "neutro")
            self.assertEqual(stress.altered(state, "pegar", end), end)
        state = replace(state, phase="regresso", saved="lente", return_risk=.4)
        _, ((_, healthy), (_, hit)) = d6.outcomes(state,"voltar")
        self.assertEqual(stress.altered(state,"voltar",healthy), hit)
        self.assertEqual(stress.altered(state,"voltar",hit), hit)

    def test_only_environment_changes_for_frozen_policy(self):
        state,tape = d6.world("sinergia", 0)
        extra=stress.shocks("sinergia",0)
        original = d6.decide
        with patch.object(d6,"decide",wraps=original) as spy:
            for regime in (stress.Stress(0,0),stress.Stress(.9,.9)):
                spy.reset_mock()
                stress.play(state,tape,extra,regime)
                self.assertEqual(spy.call_args_list[0].args,(state,"d6_planejar"))
            self.assertEqual(state, d6.world("sinergia",0)[0])


if __name__ == "__main__":
    unittest.main()
