import json
import tempfile
import unittest
from pathlib import Path

from training import context as ctx
from training import context_loop


class RoomContext(unittest.TestCase):
    def test_plan_uses_new_seeds_and_rotates(self):
        seen = set()
        for i in range(6):
            job = ctx.job(i, ctx.ZERO)
            self.assertEqual(job["cases"][2], (1007, 76, 2)[i % 3])
            self.assertFalse(set(job["train"]) & set(job["validation"]))
            self.assertFalse(set(job["development_seeds"]) & seen)
            seen.update(job["development_seeds"])

    def test_residual_and_selection(self):
        examples = [
            {"seed": i % 2, "x": [1.0] + [0.0] * 21, "travel": 20, "base": 1, "actual": 12}
            for i in range(80)
        ]
        state = ctx.initial()
        candidate = ctx.update(state, examples)
        self.assertEqual(state["n"], 80)
        self.assertTrue(ctx.select(examples, ctx.ZERO, candidate)[2])
        self.assertFalse(ctx.select(examples[::2], ctx.ZERO, candidate)[2])
        self.assertFalse(ctx.select(examples[:4], ctx.ZERO, candidate)[2])
        self.assertFalse(ctx.select(examples, candidate, ctx.ZERO)[2])
        self.assertFalse(ctx.select([], candidate, ctx.ZERO)[2])
        self.assertEqual(ctx.gain([1] * 22, 1, [1] * 22), 1.4)
        self.assertEqual(ctx.gain([1] * 22, 0.1, [-1] * 22), 0)

    def test_only_uninterrupted_visible_tracks(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp) / "case.log"
            q = {
                "event": "room_query",
                "features": [0] * 22,
                "id": 7,
                "npc": 11,
                "variant": 0,
                "base": 1,
                "gain": 1,
                "frame": 3,
                "axis": "x",
                "origin": 20,
                "side": 2,
                "flight": 2,
                "room_id": 5,
                "stage": 1,
            }
            f.write_text("ISAAC_RUN " + json.dumps(q))

            def frame(i):
                return json.dumps(
                    {
                        "event": "motion",
                        "room": 5,
                        "stage": 1,
                        "numeric_seed": 1,
                        "tick": i,
                        "targets": [{"id": 7, "npc": 11, "variant": 0, "x": 20 + 2 * (i - 3)}],
                    }
                )

            path = f.with_name("case-motion.jsonl")
            path.write_text("\n".join(map(frame, [3, 5])))
            self.assertEqual(ctx.extract(f, ctx.ZERO, 1), [])
            path.write_text("\n".join(map(frame, [3, 4, 5])))
            self.assertEqual(ctx.extract(f, ctx.ZERO, 1)[0]["actual"], 4)
            with self.assertRaisesRegex(ValueError, "missing room"):
                ctx.extract(f, ctx.ZERO, 2)

    def test_no_concurrent_or_incomplete_experiment(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "STOP").touch()
            context_loop.run(root, self.fail, reserve_gib=0)
            self.assertFalse((root / "active.pid").exists())
            (root / "active.pid").touch()
            with self.assertRaises(FileExistsError):
                context_loop.run(root, self.fail, reserve_gib=0)
            (root / "batch-0000").mkdir()
            with self.assertRaisesRegex(ValueError, "incomplete history"):
                context_loop.resume(root)
