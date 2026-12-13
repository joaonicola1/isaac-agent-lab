import io
import unittest

from lead_report import load_pairs, summarize


HEADER = "seed,room,lead,result,ticks,loss,tears,hits,confirmed_hp,first,second,orders,predicted,predicted_hits,initial\n"
CONTROL = "1,349,0,timeout,900,0,0,0,0,,,0,0,0,11.1x7\n"
LEAD = "1,349,1,clear,220,1,5,3,2,8,20,3,2,1,11.1x7\n"


class LeadReportTest(unittest.TestCase):
    def test_missed_events_are_not_zeroes(self):
        pair, = load_pairs(io.StringIO(HEADER + LEAD + CONTROL))
        baseline = summarize([pair[0]])
        self.assertIsNone(baseline["accuracy"])
        self.assertIsNone(baseline["median_first_hit"])
        self.assertIsNone(baseline["median_clear"])
        candidate = summarize([pair[1]])
        self.assertEqual(candidate["accuracy"], 0.6)
        self.assertEqual(candidate["lead_orders"], 3)
        self.assertEqual(candidate["lead_tears"], 2)
        self.assertEqual(candidate["lead_hits"], 1)

    def test_requires_one_of_each_arm_in_same_room(self):
        for other in ("", CONTROL, LEAD.replace("349", "1007")):
            with self.subTest(other=other), self.assertRaises(ValueError):
                load_pairs(io.StringIO(HEADER + CONTROL + other))

    def test_rejects_impossible_hit_counts(self):
        invalid = LEAD.replace("3,2,1,11.1", "3,2,3,11.1")
        with self.assertRaisesRegex(ValueError, "inconsistent"):
            load_pairs(io.StringIO(HEADER + CONTROL + invalid))
