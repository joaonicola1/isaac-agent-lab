import unittest

from train_offline import majority_baseline
from training.evaluate_batches import score


class OfflineBaselineTests(unittest.TestCase):
    def test_training_majority_is_scored_on_validation_labels(self):
        self.assertEqual(majority_baseline([0, 0, 1], [1, 1, 1, 0]), (0, 0.25))

    def test_panel_baseline_counts_matches_with_fixed_prediction(self):
        weights = [0.0] * 7
        for majority in (0, 1):
            with self.subTest(majority=majority):
                bias = 1 if majority else -1
                accuracy, baseline = score(weights, bias, 101, 1.0, 3, majority)
                self.assertEqual(baseline, accuracy)
                self.assertGreater(baseline, 0)
                self.assertLess(baseline, 1)
