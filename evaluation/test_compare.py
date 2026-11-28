import tempfile
import unittest
from pathlib import Path

from compare import compare, load_runs


class EvaluationTests(unittest.TestCase):
    def test_wins_before_score(self):
        a = {"1": ("win", None), "2": ("win", 1)}
        b = {"1": ("restart", None), "2": ("win", 9999)}
        self.assertIn("Vencedor por vitórias: A", compare(a, b, 2))

    def test_paired_median_reordered_seeds(self):
        a = {"1": ("win", 999), "2": ("win", 50), "3": ("win", 100), "4": ("death", None)}
        b = {"4": ("win", 0), "3": ("win", 102), "2": ("win", 51), "1": ("restart", None)}
        result = compare(a, b, 4)
        self.assertIn("vitórias comuns: -1.5", result)
        self.assertIn("Vencedor por pontuação: B", result)

    def test_incomplete_tiebreak(self):
        a = {"1": ("win", None), "2": ("win", 10)}
        b = {"1": ("win", 99), "2": ("win", 0)}
        self.assertIn("Desempate pendente", compare(a, b, 2))

    def test_disjoint_wins_and_zero_median(self):
        a = {"1": ("win", 2), "2": ("restart", None)}
        b = {"2": ("win", 2), "1": ("death", None)}
        self.assertIn("sem vitórias em comum", compare(a, b, 2))
        self.assertTrue(compare(a, a, 2).endswith("Empate."))

    def test_seed_mismatch_and_wrong_count(self):
        with self.assertRaisesRegex(ValueError, "diferentes"):
            compare({"1": ("win", 100)}, {"2": ("win", 100)}, 1)
        with self.assertRaisesRegex(ValueError, "esperadas 100"):
            compare({}, {}, 100)

    def test_csv_normalizes_seed_and_detects_duplicate(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "log.csv"
            body = "seed,outcome,score\n1234 abcd,win,0\n"
            path.write_text(body, encoding="utf-8-sig")
            self.assertEqual(load_runs(path), {"1234ABCD": ("win", 0)})
            path.write_text(body + "1234ABCD,death,\n", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "repetida"):
                load_runs(path)


if __name__ == "__main__":
    unittest.main()
