import unittest
from unittest.mock import patch

import d6_conservative as candidate


class ConservativeTests(unittest.TestCase):
    def test_splits_exclude_all_prior_seeds(self):
        prior = [candidate.sim.SEEDS, *candidate.sim.d6.SEEDS.values(), *candidate.SPLITS.values()]
        self.assertEqual(sum(map(len,prior)), len(set().union(*prior)))

    def test_policy_uses_same_rates_in_each_environment(self):
        state, tape = candidate.sim.d6.world("troca_ativa", 160002)
        extra = candidate.sim.shocks("troca_ativa",160002)
        action = candidate.choose(state)
        original = candidate.sim.informed
        for regime in candidate.REGIMES:
            with patch.object(candidate.sim, "informed", wraps=original) as solve:
                candidate.sim.play(state,tape,extra,regime,candidate.ASSUMED)
                self.assertEqual(solve.call_args_list[0].args,(state,candidate.ASSUMED))
                self.assertEqual(original(*solve.call_args_list[0].args)[1],action)
                self.assertTrue(all(call.args[1]==candidate.ASSUMED for call in solve.call_args_list))


if __name__=="__main__":
    unittest.main()
