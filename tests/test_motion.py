import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from training.motion import bucket, evaluate, fit, run, samples


def frames(seed=1):
    return [dict(event="motion", numeric_seed=seed, tick=i, stage=1, room=2, x=0., y=0.,
                 targets=[dict(id=19, npc=15, variant=0, x=20., y=20.-2*i, vx=0., vy=-2.)])
            for i in range(5)]


class TestMotion(unittest.TestCase):
    def test_causal_features(self):
        events = frames()
        row, = samples(events)
        self.assertEqual((row["tick"], row["horizon"], row["actual"]), (2, 2, -4.))
        events[-1]["targets"][0]["y"] += 6
        changed, = samples(events)
        self.assertEqual(dict(row, actual=2.), changed)

    def test_gaps_room_and_identity(self):
        for field, value in [("stage", 2), ("room", 3), ("tick", 12), ("targets", [])]:
            events = frames()
            events[3][field] = value
            self.assertEqual(list(samples(events)), [])
        events = frames()
        events[-1]["targets"][0]["id"] += 1
        self.assertEqual(list(samples(events)), [])

    def test_forecast_and_regularization(self):
        self.assertEqual([bucket(*v) for v in [(1,2),(-2,-2),(5,3)]], [0,4,8])
        row, = samples(frames())
        model = fit([dict(row, actual=-2.)] * 25)
        self.assertEqual(model[4][1], .75)
        self.assertEqual(model[4][2], 1.)
        self.assertEqual(evaluate([row], model)["learned"]["mae"], 1.)

    def test_split_duplicate_and_holdout_invariance(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            def save(name, data):
                path = root/name
                path.write_text("".join(json.dumps(e)+"\n" for e in data))
                return path
            a, b = save("a", frames()), save("b", frames(2))
            with self.assertRaises(ValueError):
                run([a,b], {1}, {1,2}, root/"overlap")
            # Identical trajectories under two seed labels cannot cross splits.
            with self.assertRaises(ValueError):
                run([a,b], {1}, {2}, root/"identical")
            for i in (1, 2):
                data = frames(2)
                data[-1]["targets"][0]["y"] += i
                save("b", data)
                result = run([a, a, b], {1}, {2}, root/str(i))
                self.assertEqual(result["training"], 1)
            self.assertEqual((root/"1/run_motion.lua").read_bytes(), (root/"2/run_motion.lua").read_bytes())


    def test_public_corpus_reproduces_deployed_weights(self):
        from training.retrain_motion import compare
        root = Path(__file__).resolve().parents[1]
        frozen, updated, report = compare(root / "examples/motion.csv")
        self.assertEqual(frozen, (root/"benchmark/run_mod/run_motion.lua").read_text())
        self.assertNotEqual(updated, frozen)
        self.assertEqual(report["counts"], dict(train=6089, holdout=171, update=676, future=324))

    def test_log_filter(self):
        from training.motion import read_trace
        with TemporaryDirectory() as tmp:
            path = Path(tmp)/"run.log"
            path.write_text("noise\n" + "".join("[INFO] ISAAC_MOTION "+json.dumps(e)+"\n" for e in frames()))
            self.assertEqual(list(read_trace(path)), frames())

    def test_driver_resolves_weights_before_callbacks(self):
        from benchmark.package_run import package
        with TemporaryDirectory() as tmp:
            mod = Path(tmp) / "driver"
            package("driver", mod)
            code = (mod/"main.lua").read_text()
            self.assertNotIn('include("run_motion")', code)
            self.assertIn((mod/"run_motion.lua").read_text(), code)

    def test_callback_error_invalidates_capture(self):
        from training.motion import read_trace
        with TemporaryDirectory() as tmp:
            path = Path(tmp)/"broken.log"
            path.write_text('[INFO] - Error in "PostUpdate" call: invalid table')
            with self.assertRaises(ValueError):
                list(read_trace(path))

    def test_paired_engine_report(self):
        from training.motion_report import summarize
        import csv
        with (Path(__file__).resolve().parents[1]/"examples/motion-pairs.csv").open() as f:
            rows = list(csv.DictReader(f))
        result = summarize(rows)
        self.assertEqual(result["pairs"], 8)
        self.assertGreater(result["learned"]["lookups"], 0)
        with self.assertRaises(ValueError):
            summarize(rows[:-1])
        with self.assertRaises(ValueError):
            summarize(rows + [rows[0]])
        rows[0]["hits"] = "9999"
        with self.assertRaises(ValueError):
            summarize(rows)
