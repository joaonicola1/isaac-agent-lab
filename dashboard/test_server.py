import http.client
import json
import os
from pathlib import Path
import tempfile
import threading
import unittest
from datetime import datetime, timedelta, timezone

from dashboard.server import bind_address, capture_data, current_frame, metrics, serve


def event(channel, kind, **fields):
    return f"ISAAC_{channel} " + json.dumps({"event": kind, **fields}) + "\n"


class CaptureTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = (Path(self.directory.name) / "captures").resolve()
        self.batch = self.root / "lote"
        self.batch.mkdir(parents=True)
        self.now = datetime.now(timezone.utc)

    def write(self, name, contents):
        (self.batch / name).write_text(contents, encoding="utf-8")

    def test_detour_cases_do_not_count_as_natural_runs(self):
        self.batch = self.root / "2026-12-03-detour-ab"
        self.batch.mkdir()
        self.write("A.log", event("RUN", "start", run_id="A", combat_policy="v3")
                   + event("RUN", "end", outcome="completed", tick=100))
        rows, _ = capture_data(self.root, self.now)
        self.assertEqual(rows[0]["scope"], "diagnostic")
        self.assertEqual(metrics(rows), ([], []))

    def test_manifest_scope_is_independent_of_log_arrival(self):
        manifest = json.dumps({
            "schema_version": 1, "updated_at": self.now.isoformat(),
            "runs": [
                {"id": "A", "seed": "ABCD", "policy": "v2", "status": "win",
                 "stage": 5, "damage_half_hearts": 2, "pair_id": "P"},
                {"id": "B", "seed": "ABCD", "policy": "v3", "status": "death",
                 "stage": 1, "damage_half_hearts": 5, "pair_id": "P"},
                {"id": "C", "seed": "EFGH", "policy": "v3", "status": "running"},
            ],
        })
        folders = ("detour-ab", "baus-controlados", "placa", "correcao-exploracao")
        batches = [self.batch, *(self.root / ("test-" + name) for name in folders)]
        for folder in batches:
            folder.mkdir(exist_ok=True)
            (folder / "live.json").write_text(manifest, encoding="utf-8")
        for phase in ("manifest", "partial", "one_log", "both_logs", "all_logs"):
            for folder in batches:
                if phase == "all_logs":
                    active = event("RUN", "start", run_id="C", seed="EFGH", combat_policy="v3")
                    (folder / "C.log").write_text(active, encoding="utf-8")
                if phase == "partial":
                    (folder / "A.log").write_text('ISAAC_RUN {"event":', encoding="utf-8")
                if phase in ("one_log", "both_logs"):
                    name = "A" if phase == "one_log" else "B"
                    start = event("RUN", "start", run_id=name, seed="ABCD",
                                  combat_policy="v2" if name == "A" else "v3")
                    (folder / (name + ".log")).write_text(start, encoding="utf-8")
            with self.subTest(phase=phase):
                rows, issues = capture_data(self.root, self.now)
                self.assertEqual(issues, 0)
                self.assertEqual(len(rows), 3 * len(batches))
                natural = [r for r in rows if r["batch"] == self.batch.name]
                diagnostics = [r for r in rows if r["batch"] != self.batch.name]
                self.assertEqual({r["scope"] for r in diagnostics}, {"diagnostic"})
                self.assertEqual(metrics(diagnostics), ([], []))
                self.assertEqual(metrics(rows), metrics(natural))
                groups, pairs = metrics(rows)
                self.assertEqual([(g["attempts"], g["wins"]) for g in groups], [(1, 1), (1, 0)])
                self.assertEqual([p["batch"] for p in pairs], [self.batch.name])
                self.assertEqual(sum(r["status"] == "running" for r in rows), len(batches))

    def test_attempts_distinct_and_truncated_line_ignored(self):
        start = event("RUN", "start", run_id="A", seed="ABCD", stage=1, combat_policy="v1")
        audit = event("AUDIT", "start", seed="ABCD", seq=1)
        item = event("AUDIT", "item_change", seq=2, item_id=315, before=0, after=1, name="Item")
        end = event("RUN", "end", outcome="death", tick=120)
        self.write("A.log", start + audit + item + end + start + audit + 'ISAAC_RUN {"event":')
        rows, issues = capture_data(self.root, self.now)
        self.assertEqual(issues, 0)
        self.assertEqual([r["status"] for r in rows], ["death", "incomplete"])
        self.assertEqual(len({r["key"] for r in rows}), 2)
        self.assertEqual(rows[0]["items"][0]["id"], 315)
        self.assertEqual(rows[1]["items"], [])
        self.assertEqual(metrics(rows)[0][0]["attempts"], 1)

    def test_live_merge_expiry_and_starting_item_exclusion(self):
        start = event("RUN", "start", run_id="A", seed="ABCD", stage=1, combat_policy="v1")
        self.write("A.log", start)
        self.write("live.json", json.dumps({
            "schema_version": 1, "updated_at": self.now.isoformat(),
            "runs": [{"id": "A", "seed": "ABCD", "policy": "v1", "status": "running",
                      "half_hearts": 6, "items": [{"id": 105, "name": "D6"}]}],
        }))
        rows, _ = capture_data(self.root, self.now)
        self.assertEqual(len(rows), 1)
        self.assertEqual((rows[0]["status"], rows[0]["hp"], rows[0]["items"]), ("running", 6, []))
        rows, _ = capture_data(self.root, self.now + timedelta(seconds=46))
        self.assertEqual(rows[0]["status"], "incomplete")

    def test_controller_final_beats_audit_exit_and_live_updates(self):
        start = event("RUN", "start", run_id="A", combat_policy="v3", seed="ABCD")
        audit = event("AUDIT", "start", seed="ABCD", seq=1)
        exit_event = event("AUDIT", "end", seq=2, outcome="exit")
        self.write("live.json", json.dumps({
            "schema_version": 1, "updated_at": self.now.isoformat(),
            "runs": [{"id": "A", "policy": "v3", "seed": "ABCD", "status": "running"}],
        }))
        for raw, expected in (("wall_limit", "timeout"), ("other_ending", "other_ending"),
                              ("mom", "win")):
            end = event("RUN", "end", outcome=raw, reason="controller")
            for suffix in (end, end + exit_event, exit_event + end):
                with self.subTest(raw=raw, suffix=suffix):
                    self.write("A.log", start + audit + suffix)
                    rows, issues = capture_data(self.root, self.now)
                    self.assertEqual((issues, len(rows)), (0, 1))
                    row = rows[0]
                    self.assertEqual((row["status"], row["terminal"], row["reason"]),
                                     (expected, True, "controller"))
                    group = metrics(rows)[0][0]
                    self.assertEqual((group["attempts"], group["wins"]), (1, int(raw == "mom")))

    def test_terminal_consistency_across_manifest_and_sidecar(self):
        for raw, expected in (("wall_limit", "timeout"), ("other_ending", "other_ending"),
                              ("unknown", "incomplete"), ("mom", "win")):
            for source in ("manifest", "sidecar"):
                with self.subTest(raw=raw, source=source):
                    self.batch = self.root / (raw + "-" + source)
                    self.batch.mkdir()
                    if source == "manifest":
                        self.write("live.json", json.dumps({"schema_version": 1, "runs": [
                            {"id": "A", "policy": "v3", "status": raw}]}))
                    else:
                        self.write("A.log", event("RUN", "start", run_id="A", combat_policy="v3"))
                        self.write("A.log.live.json", json.dumps({"state": raw}))
                    rows, issues = capture_data(self.root, self.now)
                    self.assertEqual(issues, 0)
                    row, = [r for r in rows if r["batch"] == self.batch.name]
                    self.assertEqual((row["status"], row["terminal"]),
                                     (expected, expected != "incomplete"))

    def test_pairs_do_not_join_batches_or_duplicate_attempts(self):
        def attempt(key, batch, policy):
            return {"key": key, "scope": "run", "terminal": True, "batch": batch, "policy": policy,
                    "pair": "P", "seed": "ABCD", "status": "death"}
        a, b = attempt("a", "lote1", "v1"), attempt("b", "lote1", "v2")
        self.assertEqual(len(metrics([a, b])[1]), 1)
        self.assertFalse(metrics([a, attempt("c", "lote2", "v2")])[1])
        repeat = {**attempt("d", "lote1", "v2"), "terminal": False}
        self.assertFalse(metrics([a, b, repeat])[1])

    def test_symlink_capture_not_read(self):
        outside = self.root.parent / "outside.log"
        outside.write_text(event("RUN", "start", run_id="private"), encoding="utf-8")
        if os.name == "nt":
            import _winapi
            external = self.root.parent / "external"
            external.mkdir()
            (external / "outside.log").write_bytes(outside.read_bytes())
            _winapi.CreateJunction(str(external), str(self.root / "external"))
        else:
            (self.batch / "external.log").symlink_to(outside)
        self.assertEqual(capture_data(self.root, self.now), ([], 0))

    def test_timeline_orders_floors_items_and_rooms(self):
        lines = [
            event("RUN", "start", run_id="A", seed="ABCD", stage=1, combat_policy="v1"),
            event("AUDIT", "start", seed="ABCD", seq=1, stage=1),
            "[INFO] - Room 5.5020(Dingle)\n",
            event("RUN", "room", stage=1, room_id=40, room_type=5),
            event("AUDIT", "room", seq=2, stage=1, room_id=40, room_type=5),
            event("AUDIT", "resource_change", seq=3, stage=1, room_id=40,
                  resource="red_half_hearts", before=6, after=5),
            event("AUDIT", "room_status", seq=4, stage=1, room_id=40, clear=True),
            event("AUDIT", "item_change", seq=5, stage=1, room_id=40, item_id=20, before=0, after=1),
            event("AUDIT", "item_change", seq=6, stage=1, room_id=40, item_id=10, before=0, after=1),
            event("AUDIT", "room", seq=7, stage=2, room_id=40),
            event("AUDIT", "room", seq=8, stage=2, room_id=41, room_type=2),
            event("AUDIT", "pedestal_offer", seq=9, stage=2, room_id=41, room_type=2, item_id=9, price=15),
            event("AUDIT", "room", seq=10, stage=2, room_id=40),
            event("AUDIT", "active_state", seq=11, stage=2, room_id=40, item_id=105, charge=6),
            event("AUDIT", "d6_pedestal_ready", seq=12, stage=2, room_id=40, item_id=8),
            event("RUN", "progress", stage=2, room_id=40, idle_ticks=5000, walk="stay",
                  nav_reason="treasure_return", visible_doors=[{"open": True, "blocked": True}]),
            event("RUN", "end", outcome="death", tick=120),
        ]
        self.write("A.log", "".join(lines))
        rows, _ = capture_data(self.root, self.now)
        first, second = rows[0]["timeline"]
        self.assertEqual([first["stage"], second["stage"]], [1, 2])
        self.assertEqual(first["damage"], 1)
        self.assertEqual([item["id"] for item in first["items"]], [20, 10])
        self.assertTrue(first["rooms"][0]["boss"])
        self.assertEqual(first["rooms"][0]["name"], "Dingle")
        self.assertTrue(first["rooms"][0]["cleared"])
        self.assertFalse(second["rooms"][0]["cleared"])
        self.assertEqual([visit["room"] for visit in second["route"]], [40, 41, 40])
        self.assertEqual([(offer["shop"], offer["price"]) for offer in second["offers"]], [(True, 15)])
        self.assertEqual(second["active_state"][0]["charge"], 6)
        self.assertEqual(second["d6_pedestal_ready"][0]["room"], 40)
        self.assertTrue(rows[0]["navigation"]["open_blocked_door"])

    def test_frame_requires_matching_fresh_running_capture(self):
        manifest = {"schema_version": 1, "updated_at": self.now.isoformat(),
                    "runs": [{"id": "A", "status": "running"}]}
        self.write("live.json", json.dumps(manifest))
        frame = self.batch / "A.jpg"
        fixture = bytes.fromhex("ffd8ff0102ffd9")
        frame.write_bytes(fixture)
        os.utime(frame, (self.now.timestamp(), self.now.timestamp()))
        self.assertEqual(current_frame(self.root, self.now), ({"batch": "lote", "id": "A"}, fixture))
        self.assertIsNone(current_frame(self.root, self.now + timedelta(seconds=6)))
        manifest["runs"][0]["status"] = "death"
        self.write("live.json", json.dumps(manifest))
        self.assertIsNone(current_frame(self.root, self.now))
        manifest["runs"][0].update(id="../lote/A", status="running")
        self.write("live.json", json.dumps(manifest))
        self.assertIsNone(current_frame(self.root, self.now))

    def test_http_frames_are_isolated_by_batch_and_attempt(self):
        def camera(batch, name, content, age=0):
            directory = self.root / batch
            directory.mkdir(exist_ok=True)
            manifest = {"schema_version": 1, "updated_at": self.now.isoformat(),
                        "runs": [{"id": name, "status": "running"}]}
            (directory / "live.json").write_text(json.dumps(manifest), encoding="utf-8")
            frame = directory / (name + ".jpg")
            frame.write_bytes(content)
            mtime = self.now.timestamp() - age
            os.utime(frame, (mtime, mtime))

        first = bytes.fromhex("ffd8ff0102ffd9")
        second = bytes.fromhex("ffd8ff0304ffd9")
        camera("lote", "A", first)
        camera("segundo", "A", second)
        camera("atrasado", "B", first, age=10)
        camera("invalido", "C", b"not a jpeg")
        server = serve(0, self.root)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(thread.join, 2)
        self.addCleanup(server.shutdown)

        def request(route):
            connection = http.client.HTTPConnection(*server.server_address, timeout=3)
            try:
                connection.request("GET", route)
                response = connection.getresponse()
                return response.status, response.headers, response.read()
            finally:
                connection.close()

        status, _, body = request("/api/runs")
        self.assertEqual(status, 200)
        payload = json.loads(body)
        self.assertCountEqual(payload["videos"], [{"batch": "lote", "id": "A"},
                                                 {"batch": "segundo", "id": "A"}])
        self.assertIsNone(payload["video"])
        for batch, fixture in (("lote", first), ("segundo", second)):
            code, headers, body = request(f"/api/frame/{batch}/A")
            self.assertEqual((code, body), (200, fixture))
            self.assertEqual(headers["X-Isaac-Stream"], f"{batch}/A")
            self.assertEqual(headers["Cache-Control"], "no-store")
        for route in ("/api/frame", "/api/frame/atrasado/B", "/api/frame/invalido/C",
                      "/api/frame/lote/B", "/api/frame/%2e%2e/A", "/api/frame/lote/A/extra"):
            self.assertEqual(request(route)[0], 404, route)
        (self.root / "segundo" / "A.jpg").unlink()
        status, headers, body = request("/api/frame")
        self.assertEqual((status, headers["X-Isaac-Stream"], body), (200, "lote/A", first))

    def test_only_loopback_and_rfc1918_bind_addresses(self):
        for address in ("127.0.0.1", "192.168.1.3", "10.42.0.1", "172.30.96.1"):
            self.assertEqual(bind_address(address), address)
        for address in ("0.0.0.0", "203.0.113.23", "169.254.92.145", "8.8.8.8", "::", "localhost"):
            with self.subTest(address=address), self.assertRaises(ValueError):
                bind_address(address)
        with self.assertRaises(ValueError):
            serve(0, self.root, bind="192.168.1.3", lan_subnet="192.168.2.0/24")
        with self.assertRaisesRegex(ValueError, "--lan-subnet"):
            serve(0, self.root, bind="192.168.1.3")

    def test_http_loopback_paths_and_text_rendering(self):
        self.write("A.log", event("RUN", "start", run_id="A", seed="<img src=x onerror=alert(1)>", combat_policy="v1"))
        (self.batch / "A.mp4").write_bytes(b"\x00\x00\x00\x14ftypisom12345678")
        server = serve(0, self.root)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(thread.join, 2)
        self.addCleanup(server.shutdown)
        host, port = server.server_address
        self.assertEqual(host, "127.0.0.1")

        def request(path, method="GET", headers=None):
            connection = http.client.HTTPConnection(host, port, timeout=3)
            self.addCleanup(connection.close)
            connection.request(method, path, headers=headers or {})
            response = connection.getresponse()
            return response.status, response.headers, response.read()

        code, headers, body = request("/api/runs")
        self.assertEqual(code, 200)
        self.assertEqual(headers.get_content_type(), "application/json")
        self.assertEqual(headers["X-Content-Type-Options"], "nosniff")
        self.assertEqual(json.loads(body)["runs"][0]["seed"], "<img src=x onerror=alert(1)>")
        self.assertEqual(json.loads(body)["runs"][0]["replay"], "/api/replay/lote/A")
        code, headers, body = request("/api/replay/lote/A", headers={"Range": "bytes=4-7"})
        self.assertEqual((code, body), (206, b"ftyp"))
        self.assertEqual(headers.get_content_type(), "video/mp4")
        self.assertEqual(headers["Content-Range"], "bytes 4-7/20")
        self.assertEqual(request("/api/replay/../A")[0], 404)
        self.assertEqual(request("/")[0], 200)
        code, headers, script = request("/dashboard.js")
        self.assertEqual(code, 200)
        self.assertIn("javascript", headers.get_content_type())
        self.assertIn(b"/api/runs", script)
        source = (Path(__file__).resolve().parent / "ui" / "src" / "main.jsx").read_text(encoding="utf-8")
        self.assertNotIn("dangerouslySetInnerHTML", source)
        self.assertNotIn("insertAdjacentHTML", source)
        self.assertEqual(request("/api/runs", headers={"Host": f"example.net:{port}"})[0], 403)
        self.assertEqual(request("/api/runs", headers={"Origin": f"http://127.0.0.1:{port}"})[0], 200)
        self.assertEqual(request("/api/runs", headers={"Origin": "http://example.net"})[0], 403)
        self.assertEqual(request("/api/runs")[1]["Cross-Origin-Resource-Policy"], "same-origin")
        for forbidden in ("/../README.md", "/%2e%2e/probe_steam.py", "/api/runs?path=README.md", "/server.py"):
            self.assertEqual(request(forbidden)[0], 404)
        self.assertNotEqual(request("/api/runs", method="POST")[0], 200)


if __name__ == "__main__":
    unittest.main()
