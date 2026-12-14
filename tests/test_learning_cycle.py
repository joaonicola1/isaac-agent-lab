import io
import json
import tarfile
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from training import cycle, gamepad, nitrogen_extract


def fixture(folder):
    """One tiny uninterrupted crossing per seed and arm, in engine log format."""
    job = json.loads((folder / "job.json").read_text())
    (folder / "engine-ok").write_text(job["model"])
    for i, seed in enumerate(job["development_seeds"], 1):
        rid = f"S{i}-V3"
        variant = job["cases"][i - 1]
        trained = i in job["enabled"]
        lead = "visible-lead-ridge-v1" if trained else "visible-lead-v1"
        common = {"run_id": rid, "lead_revision": lead}
        agent = [
            dict(common, event="start"),
            dict(common, event="shadow", tick=1, control="-", first="-", queries=1),
            dict(common, event="end", hp_loss=0, motion_queries=1 if trained else None),
        ]
        base = {"numeric_seed": seed, "room_id": 1, "run_id": rid}
        full = [
            dict(base, event="start", actual_seed=seed, fx=0, music=0, tick=0),
            dict(
                base,
                event="case_start",
                hp=6,
                soul=0,
                stage=1,
                room_variant=variant,
                room_clear=False,
                room_spawn_seed=0,
                tick=0,
                lead=trained,
            ),
            dict(base, event="end", outcome="diagnostic", reason="clear", room_clear=True, tick=6),
        ]
        tracks = [
            {
                "event": "motion",
                "tick": t,
                "stage": 1,
                "room": 1,
                "run_id": rid,
                "numeric_seed": seed,
                "x": 0,
                "y": 0,
                "targets": [
                    {
                        "npc": 1,
                        "id": seed * 100 + i,
                        "variant": 1,
                        "vx": 0,
                        "vy": -2,
                        "x": 20,
                        "y": 18 - 2 * t,
                    }
                ],
            }
            for t in range(5)
        ]
        (folder / f"{rid}.log").write_text(
            "".join("ISAAC_RUN " + json.dumps(e) + "\n" for e in agent)
            + "".join("FULL_PAIR " + json.dumps(e) + "\n" for e in full)
        )
        (folder / f"{rid}-motion.jsonl").write_text("".join(json.dumps(e) + "\n" for e in tracks))


class Learning(unittest.TestCase):
    def test_batches_restore_state_and_rotate_seeds(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            a = cycle.cycle(root, fixture)
            b = cycle.cycle(root, fixture)
            self.assertEqual(a["new_train"], 4)
            self.assertEqual(a["after"]["samples"], 4)
            self.assertFalse(a["default_changed"])
            self.assertEqual(b["old_train"], a["old_train"] + (4 if a["advance_experiment"] else 0))
            self.assertFalse(
                set(a["job"]["development_seeds"]) & set(b["job"]["development_seeds"])
            )
            self.assertEqual(
                (root / "batch-0001/played.lua").read_text(),
                (
                    root / "batch-0000" / ("refit.lua" if a["advance_experiment"] else "played.lua")
                ).read_text(),
            )
            (root / "batch-0000/observations.json").write_text("[]")
            with self.assertRaisesRegex(ValueError, "altered observations"):
                cycle.cycle(root, fixture)

    def test_faults_cannot_commit(self):
        def broken(folder):
            fixture(folder)
            (folder / "invalid.txt").write_text("PostUpdate")

        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            with self.assertRaisesRegex(ValueError, "engine errors"):
                cycle.cycle(root, broken)
            self.assertFalse((root / "batch-0000/result.json").exists())
            with self.assertRaisesRegex(ValueError, "incomplete"):
                cycle.cycle(root, fixture)

    def test_refit_requires_both_metrics(self):
        def metrics(mae, rmse):
            return {"learned": {"mae": mae, "rmse": rmse}}

        baseline = metrics(2, 4)
        self.assertTrue(cycle.improves(baseline, metrics(1, 4)))
        self.assertFalse(cycle.improves(baseline, metrics(1, 5)))
        self.assertFalse(cycle.improves(baseline, metrics(2, 3)))

    def test_duplicate_trajectories_rejected(self):
        def duplicate(folder):
            fixture(folder)
            raw = (folder / "S1-V3-motion.jsonl").read_text()
            (folder / "S2-V3-motion.jsonl").write_text(raw.replace("S1-V3", "S2-V3"))

        with (
            TemporaryDirectory() as tmp,
            self.assertRaisesRegex(ValueError, "replayed trajectory"),
        ):
            cycle.cycle(Path(tmp), duplicate)

    def test_mute_gate(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            job = cycle.plan(0, "")
            cycle.write(root / "job.json", job)
            fixture(root)
            p = root / "S1-V3.log"
            p.write_text(p.read_text().replace('"fx": 0', '"fx": 1'))
            with self.assertRaisesRegex(ValueError, "audio"):
                cycle.read_run(p, 340001, 349, False)

    def test_controller_no_cross_video_windows(self):
        self.assertEqual(gamepad.encode(0, 0), 0)
        self.assertNotEqual(gamepad.encode(0.9, 0.5), gamepad.encode(0.9, 0))
        self.assertEqual(list(gamepad.sequence([1, 1, 1, 1])), [])
        train = {"a": [[1] * 100], "b": [[2] * 100]}
        model, stats = gamepad.train(train, {"b"})
        self.assertNotIn((2,), model)
        self.assertEqual(stats["test"]["n"], 96)
        with self.assertRaises(ValueError):
            gamepad.train(train, {"c"})

    def test_archive_filter_without_unpacking(self):
        def pair(archive, game, video):
            meta = {"game": game, "original_video": {"video_id": video}, "chunk_id": "0123"}
            for name, body in [
                ("metadata.json", json.dumps(meta).encode()),
                ("actions_processed.parquet", b"PAR1testPAR1"),
            ]:
                member = tarfile.TarInfo(f"x/{video}/{video}_chunk_0123/{name}")
                member.size = len(body)
                archive.addfile(member, io.BytesIO(body))

        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w") as archive:
            pair(archive, "other", "vid1")
            pair(archive, "the_binding_of_isaac__rebirth", "vid2")
        out.seek(0)
        rows = list(nitrogen_extract.chunks(out))
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0][0]["original_video"]["video_id"], "vid2")

    def test_room_context_loop_resumes_and_detects_modified_data(self):
        from training import context, context_loop, context_summary

        def adapter(folder):
            fixture(folder)
            for path in folder.glob("S*-V3.log"):
                target = json.loads(
                    path.with_name(path.stem + "-motion.jsonl").read_text().splitlines()[0]
                )["targets"][0]
                lines = path.read_text().splitlines()
                q = json.loads(lines[0].split("ISAAC_RUN ")[1])
                q.update(
                    event="room_query",
                    frame=1,
                    features=[1] + [0] * (context.SIZE - 1),
                    room_id=1,
                    stage=1,
                    npc=1,
                    variant=1,
                    id=target["id"],
                    axis="y",
                    side=-2,
                    origin=16,
                    flight=2,
                    base=0.8,
                    gain=0.8,
                )
                lines.insert(1, "ISAAC_RUN " + json.dumps(q))
                path.write_text("\n".join(lines) + "\n")

        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            context_loop.run(root, adapter, limit=1, reserve_gib=0)
            context_loop.run(root, adapter, limit=1, reserve_gib=0)
            beta, state, _, history = context_loop.resume(root)
            self.assertEqual(beta, context.ZERO)
            self.assertEqual(state["n"], 8)
            self.assertEqual(len(history), 2)
            self.assertIn("16 consultas", context_summary.summarize(root))
            (root / "batch-0000/validation.json").write_text("[]")
            with self.assertRaisesRegex(ValueError, "changed validation"):
                context_loop.resume(root)
