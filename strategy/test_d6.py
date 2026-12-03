"""Regressões do protocolo D6 e da fronteira de informação."""
import unittest
from dataclasses import fields, replace

from d6 import (DRAW_KEYS, FAMILIES, POLICIES, SEEDS, Observation, actions, decide, outcomes, play, world)


class D6Tests(unittest.TestCase):
    def test_observation_excludes_future_stock_and_seed(self):
        s, tape = world("recarga", 1)
        self.assertTrue(set(DRAW_KEYS).isdisjoint(f.name for f in fields(Observation)))
        self.assertNotIn("seed", vars(s))
        next_items = {after.offer for _, after in outcomes(s, "guardar")[1]}
        self.assertGreater(len(next_items), 1)
        choice = decide(s, "d6_planejar")
        for value in (.01, .99):
            changed = {k: value for k in tape}
            self.assertEqual(choice, play(s, changed, "d6_planejar")["first"])

    def test_build_affects_observed_offer(self):
        s, _ = world("sinergia", 0)
        self.assertEqual((s.offer, s.stats.build), ("lente", "pesada"))
        self.assertEqual(decide(s, "d6_planejar"), "guardar")
        self.assertEqual(decide(replace(s, stats=replace(s.stats, build="rapida")), "d6_planejar"), "pegar")

    def test_clears_recharge_once_and_return_preserves_offer(self):
        s, _ = world("recarga", 1)
        s = replace(s, offer="neutro", charge=4, clears=2)
        self.assertNotIn("rerrolar", actions(s))
        b = outcomes(s, "guardar")[1][0][1]
        self.assertEqual((b.charge, b.saved), (6, "neutro"))
        b = outcomes(b, "rerrolar")[1][0][1]
        self.assertEqual(b.charge, 0)
        back = outcomes(b, "guardar")[1][0][1]
        old = outcomes(back, "voltar")[1][0][1]
        self.assertEqual((old.offer, old.saved, old.charge), ("neutro", "", 0))
        self.assertNotIn("rerrolar", actions(old))

    def test_active_swap_and_no_duplicate_pickups(self):
        s, tape = world("troca_ativa", 2)
        b = outcomes(s, "pegar")[1][0][1]
        self.assertEqual((b.stats.active, b.charge, b.saved), ("escudo", 0, ""))
        self.assertNotIn("rerrolar", actions(b))
        baseline = play(s, tape, "pegar")
        self.assertEqual(baseline["counts"]["pegar"], 2)
        self.assertEqual(baseline["counts"]["rerrolar"], 0)

    def test_risk_can_end_run_before_pickup(self):
        s, _ = world("retorno_arriscado", 0)
        s = replace(s, phase="regresso", saved="cura", return_risk=.8, stats=replace(s.stats, hp=1))
        _, branches = outcomes(s, "voltar")
        self.assertAlmostEqual(sum(p for p, _ in branches), 1)
        self.assertFalse(actions(branches[1][1]))
        self.assertEqual(branches[1][1].stats.hp, 0)

    def test_splits_and_pairing(self):
        splits = [set(seeds) for seeds in SEEDS.values()]
        self.assertEqual(sum(map(len, splits)), len(set.union(*splits)))
        for family in FAMILIES:
            s, tape = world(family, 11)
            original = tape.copy()
            for policy in POLICIES:
                self.assertEqual(play(s, tape, policy), play(s, tape, policy))
            self.assertEqual(original, tape)


if __name__ == "__main__":
    unittest.main()
