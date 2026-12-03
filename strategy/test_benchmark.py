from dataclasses import fields, replace
import unittest

from benchmark import (HORIZON, SCENARIOS, SPLITS, State, boss_odds, decide, play, sample,
                       transitions, trial_world, values)


class StrategyTests(unittest.TestCase):
    def test_no_world_secrets_and_hidden_shop(self):
        self.assertFalse({"seed", "draws", "rng"} & {f.name for f in fields(State)})
        state, draws = trial_world("lojas", 0)
        before = decide(state, HORIZON)
        offers = transitions(state)["guardar"]
        self.assertEqual("", state.offer)
        self.assertEqual("lente", sample(offers, 0.01).offer)
        self.assertEqual("curativo", sample(offers, 0.99).offer)
        play(state, {**draws, "loja": 0.01}, HORIZON)
        play(state, {**draws, "loja": 0.99}, HORIZON)
        self.assertEqual(before, decide(state, HORIZON))

    def test_key_and_bomb_tradeoff(self):
        template, _ = trial_world("tesouro", 0)
        s = replace(template, bombs=1, keys=0, hp=3, pressure=10, power=2)
        self.assertEqual("seguir", decide(s, 1))
        self.assertEqual("abrir_cache_com_bomba", decide(s, HORIZON))
        self.assertEqual("seguir", decide(replace(s, keys=1), HORIZON))
        self.assertNotIn("abrir_cache_com_bomba", transitions(replace(s, bombs=0)))

    def test_terminal_chance_and_death(self):
        s, draws = trial_world("desvio", 0)
        s = replace(s, hp=0)
        self.assertEqual({}, transitions(s))
        self.assertEqual(0, boss_odds(s))
        self.assertFalse(play(s, draws, HORIZON)["win"])
        self.assertFalse(play(s, draws, HORIZON)["reached"])

    def test_probability_accounting_and_visible_resources(self):
        for name in SCENARIOS:
            for seed in (0, 1, 7, 31):
                start, _ = trial_world(name, seed)
                queue = [start]
                while queue:
                    s = queue.pop()
                    self.assertGreaterEqual(min(s.hp, s.coins, s.bombs, s.keys), 0)
                    self.assertLessEqual(s.hp, 6)
                    self.assertLessEqual(boss_odds(s), 1 + 1e-9)
                    for outcomes in transitions(s).values():
                        self.assertAlmostEqual(1, sum(p for p, _ in outcomes))
                        self.assertTrue(all(p > 0 for p, _ in outcomes))
                        queue.extend(next_state for _, next_state in outcomes)
                # Back up the public distribution by hand for the chosen root action.
                action = decide(start, HORIZON)
                expected = 0.0
                for probability, next_state in transitions(start)[action]:
                    future = values(next_state, HORIZON-1)
                    expected += probability * (max(future.values()) if future else boss_odds(next_state))
                self.assertAlmostEqual(expected, values(start, HORIZON)[action])

    def test_pairing_stable_across_branches(self):
        self.assertTrue(set(SPLITS["dev"]).isdisjoint(SPLITS["holdout"]))
        for name in SCENARIOS:
            s, draws = trial_world(name, 7)
            self.assertEqual((s, draws), trial_world(name, 7))
            pristine = draws.copy()
            for depth in (HORIZON, 1):
                run = play(s, draws, depth)
                self.assertEqual(run["win"], draws["chefe"] < run["odds"])
                self.assertEqual(run, play(s, draws, depth))
            self.assertEqual(pristine, draws)


if __name__ == "__main__":
    unittest.main()
