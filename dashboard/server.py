"""Serve read-only Isaac capture summaries on the local machine."""
import argparse
from collections import defaultdict
from datetime import datetime, timezone
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from ipaddress import IPv4Address, IPv4Network
import json
from pathlib import Path
import re
from statistics import median
from urllib.parse import quote, urlsplit

HERE = Path(__file__).resolve().parent
CAPTURES = HERE.parent / "benchmark" / "captures"
MARKER = re.compile(r"\bISAAC_(RUN|AUDIT) (\{.*)$")
BOSS_LINE = re.compile(r"^\[INFO\] - Room 5\.\d+\(([^)\r\n]{1,100})\)$")
MAX_LOG = 16 * 1024 * 1024
MAX_JSON = 512 * 1024
MAX_REPLAY = 32 * 1024 * 1024
LIVE_SECONDS = 45
FRAME_SECONDS = 5
MAX_FRAME = 2 * 1024 * 1024
FINAL = {"death", "win", "timeout", "stalled", "aborted", "exit", "restart", "completed", "other_ending"}
ASSETS = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/dashboard.css": ("dashboard.css", "text/css; charset=utf-8"),
    "/dashboard.js": ("dashboard.js", "text/javascript; charset=utf-8"),
}


def integer(value):
    return value if type(value) is int else None


def text(value):
    return value[:160] if isinstance(value, str) and value else None


def inside(path, root):
    return path.resolve() == path.absolute() and path.is_relative_to(root)


def read_json(path, root):
    if not path.is_file() or not inside(path, root):
        return None
    with path.open("rb") as handle:
        data = handle.read(MAX_JSON + 1)
    if len(data) > MAX_JSON:
        raise ValueError("snapshot grande demais")
    obj = json.loads(data.decode("utf-8-sig"))
    if not isinstance(obj, dict):
        raise ValueError("snapshot inválido")
    return obj


def live_state(state, updated, now):
    state = outcome({"active": "running", "pending": "queued"}.get(state, state))
    if state in FINAL:
        return state
    try:
        stamp = datetime.fromisoformat(updated.replace("Z", "+00:00"))
        age = (now - stamp).total_seconds()
    except (AttributeError, TypeError, ValueError):
        age = float("inf")
    if state in {"queued", "running"} and -5 <= age <= LIVE_SECONDS:
        return state
    return "incomplete"


def outcome(value):
    return {"mom": "win", "victory": "win", "stall": "stalled",
            "quit": "exit", "wall_limit": "timeout"}.get(value, value)


def summarize(events):
    start = events[0][1]
    run_id = text(start.get("run_id"))
    row = {
        "id": run_id, "seed": text(start.get("seed")), "seed_id": integer(start.get("seed_number")),
        "policy": text(start.get("combat_policy")) or text(start.get("v")),
        "status": "incomplete", "stage": integer(start.get("stage")),
        "floor": None, "rooms": None, "cleared": None,
        "hp": integer(start.get("starting_hp")), "damage": None, "elapsed": None,
        "clock": "ticks", "items": [], "reason": None, "pair": None, "terminal": False,
    }
    rooms, cleared, items, floors = set(), set(), {}, {}
    controller_floor_damage = defaultdict(int)
    boss_names = {}
    audit_started = audit_ended = False
    audit_loss, controller_loss = 0, None
    last_tick = None
    seen = set()
    for channel, event in events:
        kind = event.get("event")
        stage = integer(event.get("stage"))
        room = integer(event.get("room_id"))
        location = (stage, integer(event.get("stage_type")), room)
        if channel == "AUDIT":
            seq = integer(event.get("seq"))
            if kind == "start" and not audit_started:
                if event.get("continued") or (row["seed"] and row["seed"] != text(event.get("seed"))):
                    continue
                audit_started = True
                row["seed"] = row["seed"] or text(event.get("seed"))
            if not audit_started or audit_ended or (seq is not None and seq in seen):
                continue
            seen.add(seq)
            floor = None
            if stage is not None and stage > 0:
                floor = floors.setdefault(location[:2], {
                    "stage": stage, "stage_type": location[1], "rooms": {},
                    "items": [], "damage": 0, "route": [], "offers": [], "boss_events": [],
                    "active_state": [], "active_use": [], "d6_pedestal_ready": [],
                })
            if kind == "room" and room is not None:
                rooms.add(location)
                if floor is not None:
                    floor["route"].append({"room": room, "tick": integer(event.get("tick"))})
                    floor["rooms"].setdefault(room, {
                        "id": room, "cleared": False, "boss": event.get("room_type") == 5,
                        "name": text(event.get("boss_name")) or text(event.get("room_name")) or boss_names.get(location),
                    })
            if kind == "room_status" and room is not None and event.get("clear") is True:
                cleared.add(location)
                if floor is not None and room in floor["rooms"]:
                    floor["rooms"][room]["cleared"] = True
            before, after = integer(event.get("before")), integer(event.get("after"))
            if kind == "pedestal_offer" and floor is not None:
                floor["offers"].append({"id": integer(event.get("item_id")), "name": text(event.get("name")),
                                        "price": integer(event.get("price")), "room": room,
                                        "shop": event.get("room_type") == 2, "hidden": event.get("hidden") is True,
                                        "tick": integer(event.get("tick"))})
            if kind in ("active_state", "active_use", "d6_pedestal_ready") and floor is not None:
                floor[kind].append({**event, "room": room})
            if kind in ("boss_seen", "boss_death") and floor is not None:
                floor["boss_events"].append({"event": kind, "type": integer(event.get("type")),
                                              "variant": integer(event.get("variant")), "room": room,
                                              "tick": integer(event.get("tick"))})
            if kind == "item_change" and before is not None and after is not None and after > before:
                item_id = integer(event.get("item_id"))
                if item_id is not None:
                    item = items.setdefault(item_id, {"id": item_id, "name": text(event.get("name")), "quantity": 0})
                    item["quantity"] += after - before
                    if floor is not None:
                        floor["items"].append({
                            "id": item_id, "name": item["name"], "quantity": after - before,
                            "room": room, "tick": integer(event.get("tick")),
                        })
            if kind == "resource_change" and before is not None and after is not None:
                if text(event.get("resource")) in {"red_half_hearts", "soul_half_hearts"}:
                    loss = max(0, before - after)
                    audit_loss += loss
                    if floor is not None:
                        floor["damage"] += loss
            if kind == "end":
                audit_ended = True
        else:
            event_id = text(event.get("run_id"))
            if run_id and event_id and event_id != run_id:
                continue
            if row["terminal"] and row.get("controller_end"):
                continue
            if kind == "room" and event.get("room_type") == 5 and text(event.get("boss_name")):
                boss_names[location] = text(event["boss_name"])
            if kind == "damage":
                before, after = integer(event.get("hp_before")), integer(event.get("hp_after"))
                if before is not None and after is not None:
                    controller_floor_damage[location[:2]] += max(0, before - after)
            if kind == "progress":
                doors = event.get("visible_doors")
                row["navigation"] = {
                    "room": room, "reason": text(event.get("nav_reason")),
                    "idle_ticks": integer(event.get("idle_ticks")), "walk": text(event.get("walk")),
                    "open_blocked_door": isinstance(doors, list) and any(
                        isinstance(door, dict) and door.get("open") is True and door.get("blocked") is True
                        for door in doors),
                }
            if integer(event.get("hp")) is not None:
                row["hp"] = event["hp"]
            if integer(event.get("hp_loss")) is not None:
                controller_loss = event["hp_loss"]
            if integer(event.get("tick")) is not None:
                last_tick = max(last_tick or 0, event["tick"])
        if stage is not None and stage > 0:
            row["stage"] = max(row["stage"] or 0, stage)
        if kind == "end":
            status = outcome(text(event.get("outcome")))
            if status in FINAL and (channel == "RUN" or not row["terminal"]):
                row.update(status=status, terminal=True)
                if channel == "RUN":
                    row["reason"] = text(event.get("reason"))
                    row["controller_end"] = True
    row.pop("controller_end", None)
    for location, floor in floors.items():
        if location in controller_floor_damage:
            floor["damage"] = controller_floor_damage[location]
        floor["rooms"] = list(floor["rooms"].values())
        floor["cleared"] = sum(room["cleared"] for room in floor["rooms"])
    row["timeline"] = list(floors.values())
    if audit_started:
        row.update(rooms=len(rooms), cleared=len(cleared), items=list(items.values()))
    if audit_started or controller_loss is not None:
        row["damage"] = max(audit_loss, controller_loss or 0)
    if last_tick is not None:
        row["elapsed"] = round(last_tick / 30, 1)
    if row["status"] == "death":
        row["hp"] = 0
    return row


def parse_log(path, root):
    if not inside(path, root):
        return [], False
    with path.open("rb") as handle:
        raw = handle.read(MAX_LOG + 1)
    if len(raw) > MAX_LOG:
        raise ValueError("captura grande demais")
    attempts, current = [], []
    invalid = False
    if raw and not raw.endswith((b"\n", b"\r")):
        raw = raw.rpartition(b"\n")[0]
    pending_boss = None
    for number, line in enumerate(raw.decode("utf-8-sig", errors="replace").splitlines()):
        native_boss = BOSS_LINE.fullmatch(line)
        if native_boss:
            pending_boss = (number, native_boss.group(1))
        match = MARKER.search(line)
        if not match:
            continue
        channel, payload = match.groups()
        try:
            event = json.loads(payload)
            if not isinstance(event, dict):
                raise ValueError("evento inválido")
        except ValueError:
            invalid = True
            continue
        if channel == "RUN" and event.get("event") == "room":
            if pending_boss and number - pending_boss[0] <= 5 and event.get("room_type") == 5:
                event.setdefault("boss_name", pending_boss[1])
            pending_boss = None
        if channel == "RUN" and event.get("event") == "start":
            pending_boss = None
            if current:
                attempts.append(summarize(current))
            current = []
        if current or channel == "RUN" and event.get("event") == "start":
            current.append((channel, event))
    if current:
        attempts.append(summarize(current))
    return attempts, invalid


def apply_snapshot(rows, snapshot, batch, now):
    if not snapshot or snapshot.get("schema_version") != 1 or not isinstance(snapshot.get("runs"), list):
        return
    for declared in snapshot["runs"][:300]:
        if not isinstance(declared, dict) or not text(declared.get("id")):
            continue
        identifier = text(declared["id"])
        filename = text(declared.get("log_filename")) or identifier + ".log"
        seed = text(declared.get("seed"))
        policy = text(declared.get("policy"))
        matches = [r for r in rows if r["file"] == filename and r["id"] in (None, identifier)
                   and r["seed"] in (None, seed) and r["policy"] in (None, policy)]
        if len(matches) > 1:
            continue
        row = matches[0] if matches else {
            "key": f"{batch}/manifest/{identifier}", "file": filename, "batch": batch,
            "status": "incomplete", "terminal": False, "items": [], "timeline": [],
        }
        if not matches:
            rows.append(row)
        status = live_state(text(declared.get("status")), snapshot.get("updated_at"), now)
        orchestration_end = status in {"timeout", "aborted"} and row["status"] == "exit"
        if not row["terminal"] or orchestration_end:
            row.update(status=status, terminal=status in FINAL)
        if orchestration_end:
            row["reason"] = text(declared.get("ending_reason"))
        values = {
            "id": identifier, "seed": seed, "seed_id": integer(declared.get("seed_id")),
            "policy": policy, "pair": text(declared.get("pair_id")), "floor": text(declared.get("floor")),
            "stage": integer(declared.get("stage")), "rooms": integer(declared.get("rooms")),
            "cleared": integer(declared.get("cleared")), "hp": integer(declared.get("half_hearts")),
            "damage": integer(declared.get("damage_half_hearts")), "reason": text(declared.get("ending_reason")),
        }
        for key, value in values.items():
            if value is not None and row.get(key) is None:
                row[key] = value
        elapsed = declared.get("elapsed_seconds")
        if type(elapsed) in (int, float) and 0 <= elapsed < 86400:
            row.update(elapsed=round(elapsed, 1), clock="wall")


def planned_pairs(rows, plan):
    if not plan or plan.get("trials_per_policy_per_seed") != 1 or not isinstance(plan.get("pairs"), list):
        return
    for planned in plan["pairs"]:
        if not isinstance(planned, dict) or integer(planned.get("seed")) is None:
            continue
        seed = planned["seed"]
        trial = [r for r in rows if r.get("seed_id") == seed]
        order = planned.get("order")
        if not isinstance(order, list) or len(trial) != len(order) or not all(text(arm) for arm in order):
            continue
        arms = [(r.get("id") or "").rsplit("-", 1)[-1].lower() for r in trial]
        if sorted(arms) != sorted(arm.lower() for arm in order):
            continue
        for row in trial:
            row["pair"] = f"seed-{seed}"


def metrics(rows):
    policies, pairs = defaultdict(list), defaultdict(list)
    for row in rows:
        if row["scope"] != "run" or not row.get("policy"):
            continue
        if row["terminal"]:
            policies[row["policy"]].append(row)
        if row.get("pair") and row.get("seed"):
            pairs[row["batch"], row["pair"], row["seed"]].append(row)
    groups = []
    for policy, attempts in sorted(policies.items()):
        floors = [r["stage"] for r in attempts if r.get("stage") is not None]
        damage = [r["damage"] for r in attempts if r.get("damage") is not None]
        groups.append({
            "policy": policy, "attempts": len(attempts),
            "seeds": len({r["seed"] for r in attempts if r.get("seed")}),
            "wins": sum(r["status"] == "win" for r in attempts),
            "max_stage": max(floors, default=None), "median_damage": median(damage) if damage else None,
        })
    valid = [
        {"batch": batch, "pair": pair, "seed": seed, "attempts": [r["key"] for r in group]}
        for (batch, pair, seed), group in sorted(pairs.items())
        if len(group) == 2 and all(r["terminal"] for r in group)
        and len({r["policy"] for r in group}) == 2
    ]
    return groups, valid


def capture_data(root, now):
    rows = []
    issues = 0
    if not root.exists() or root.resolve() != root:
        return rows, issues
    try:
        directories = sorted(root.iterdir(), reverse=True)
    except OSError:
        return rows, 1
    for directory in directories:
        if not directory.is_dir() or not inside(directory, root):
            continue
        batch_rows = []
        batch = directory.name
        diagnostic_batches = ("baus-controlados", "placa", "correcao-exploracao", "detour-ab")
        scope = "diagnostic" if any(word in batch for word in diagnostic_batches) else "run"
        for path in sorted(directory.glob("*.log")):
            try:
                attempts, invalid = parse_log(path, root)
                issues += invalid
                side = read_json(path.with_suffix(".log.live.json"), root) if attempts else None
            except (OSError, ValueError):
                issues += 1
                continue
            for idx, row in enumerate(attempts, 1):
                row.update(key=f"{batch}/{path.name}/{idx}", batch=batch, file=path.name)
                if side and idx == len(attempts) and not row["terminal"]:
                    status = live_state(text(side.get("state")), side.get("heartbeat_utc"), now)
                    row.update(status=status, terminal=status in FINAL)
                    row["pair"] = text(side.get("pair_id"))
                batch_rows.append(row)
        for filename, callback in (
            ("live.json", lambda snapshot: apply_snapshot(batch_rows, snapshot, batch, now)),
            ("plan.json", lambda plan: planned_pairs(batch_rows, plan)),
        ):
            try:
                callback(read_json(directory / filename, root))
            except (OSError, ValueError):
                issues += 1
        # Scope belongs to the batch, including attempts known only from live.json.
        for row in batch_rows:
            row["scope"] = scope
            replay = replay_file(root, batch, row.get("id"))
            if replay:
                row["replay"] = f"/api/replay/{batch}/{row['id']}"
        rows.extend(batch_rows)
    return rows, issues


def active_frames(root, now, batch=None, run_id=None):
    """Yield fresh JPEGs authorized by local live manifests."""
    if not root.is_dir() or root.resolve() != root:
        return
    if batch is not None and (not re.fullmatch(r"[A-Za-z0-9_-]{1,100}", batch)
                              or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", run_id or "")):
        return
    directories = root.iterdir() if batch is None else (root / batch,)
    for directory in directories:
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,100}", directory.name):
            continue
        if not directory.is_dir() or not inside(directory, root):
            continue
        try:
            manifest = read_json(directory / "live.json", root)
            if not manifest or manifest.get("schema_version") != 1 or not isinstance(manifest.get("runs"), list):
                continue
            seen = set()
            for trial in manifest["runs"][:300]:
                if not isinstance(trial, dict):
                    continue
                status = live_state(text(trial.get("status")), manifest.get("updated_at"), now)
                identifier = text(trial.get("id"))
                if (status != "running" or not identifier or identifier in seen
                        or (run_id is not None and identifier != run_id)
                        or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", identifier)):
                    continue
                frame = directory / (identifier + ".jpg")
                if not frame.is_file() or not inside(frame, root):
                    continue
                age = now.timestamp() - frame.stat().st_mtime
                if not -1 <= age <= FRAME_SECONDS:
                    continue
                with frame.open("rb") as handle:
                    data = handle.read(MAX_FRAME + 1)
                if len(data) <= MAX_FRAME and data.startswith(bytes.fromhex("ffd8ff")) and data.endswith(bytes.fromhex("ffd9")):
                    seen.add(identifier)
                    yield {"batch": directory.name, "id": identifier}, data
        except (OSError, ValueError):
            continue


def current_frame(root, now):
    """Keep the singular endpoint available when the stream is unambiguous."""
    frames = active_frames(root, now)
    frame = next(frames, None)
    return frame if next(frames, None) is None else None


def replay_file(root, batch, identifier):
    if not isinstance(batch, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,100}", batch):
        return None
    if not isinstance(identifier, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", identifier):
        return None
    candidate = root / batch / (identifier + ".mp4")
    try:
        if not candidate.is_file() or not inside(candidate, root):
            return None
        with candidate.open("rb") as handle:
            if handle.read(8)[4:8] == b"ftyp" and candidate.stat().st_size <= MAX_REPLAY:
                return candidate
    except OSError:
        return None
    return None


PRIVATE_NETWORKS = tuple(IPv4Network(cidr) for cidr in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))
LOOPBACK = "127.0.0.1"


def bind_address(value):
    address = IPv4Address(value)
    if str(address) != LOOPBACK and not any(address in network for network in PRIVATE_NETWORKS):
        raise ValueError("use 127.0.0.1 ou o IPv4 privado da interface local")
    return str(address)


class Handler(BaseHTTPRequestHandler):
    def dispatch(self, head=False):
        hosts = self.headers.get_all("Host", [])
        origins = self.headers.get_all("Origin", [])
        if (len(hosts) != 1 or hosts[0] not in self.server.allowed_hosts
                or (origins and origins != [f"http://{hosts[0]}"])
                or (self.server.client_network and IPv4Address(self.client_address[0]) not in self.server.client_network)):
            self.send_error(HTTPStatus.FORBIDDEN)
            return
        try:
            requested = urlsplit(self.path)
        except ValueError:
            self.send_error(HTTPStatus.BAD_REQUEST)
            return
        if requested.query or requested.netloc or requested.scheme:
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        frame_key = content_range = None
        status_code = HTTPStatus.OK
        now = datetime.now(timezone.utc)
        if requested.path == "/api/runs":
            rows, issues = capture_data(self.server.captures, now)
            groups, pairs = metrics(rows)
            videos = [info for info, _ in active_frames(self.server.captures, now)]
            body = json.dumps({
                "updated_at": now.isoformat(), "issues": issues, "runs": rows,
                "policies": groups, "pairs": pairs, "videos": videos,
                "video": videos[0] if len(videos) == 1 else None,
            }, ensure_ascii=False, allow_nan=False).encode("utf-8")
            content_type = "application/json; charset=utf-8"
        elif requested.path == "/api/frame" or requested.path.startswith("/api/frame/"):
            if requested.path == "/api/frame":
                frame = current_frame(self.server.captures, now)
            else:
                parts = requested.path.split("/")
                frame = next(active_frames(self.server.captures, now, *parts[3:]), None) if len(parts) == 5 else None
            if frame is None:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            info, body = frame
            frame_key = quote(info["batch"], safe="") + "/" + quote(info["id"], safe="")
            content_type = "image/jpeg"
        elif requested.path.startswith("/api/replay/"):
            parts = requested.path.split("/")
            clip = replay_file(self.server.captures, *parts[3:]) if len(parts) == 5 else None
            if not clip:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            try:
                with clip.open("rb") as handle:
                    body = handle.read(MAX_REPLAY + 1)
            except OSError:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            if len(body) > MAX_REPLAY:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            content_type = "video/mp4"
            requested_range = self.headers.get("Range")
            if requested_range is not None:
                match = re.fullmatch(r"bytes=(\d{1,10})-(\d{0,10})", requested_range)
                size = len(body)
                if not match:
                    self.send_error(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                    return
                first = int(match[1])
                last = min(int(match[2]), size - 1) if match[2] else size - 1
                if first > last:
                    self.send_error(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                    return
                body = body[first:last + 1]
                content_range = f"bytes {first}-{last}/{size}"
                status_code = HTTPStatus.PARTIAL_CONTENT
        elif requested.path in ASSETS:
            filename, content_type = ASSETS[requested.path]
            body = (HERE / filename).read_bytes()
        else:
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        self.send_response(status_code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        if frame_key:
            self.send_header("X-Isaac-Stream", frame_key)
        if content_type == "video/mp4":
            self.send_header("Accept-Ranges", "bytes")
        if content_range is not None:
            self.send_header("Content-Range", content_range)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Content-Security-Policy", "default-src 'self'; img-src 'self' blob:; object-src 'none'; base-uri 'none'; frame-ancestors 'none'")
        self.end_headers()
        if not head:
            self.wfile.write(body)

    def do_GET(self):
        self.dispatch()

    def do_HEAD(self):
        self.dispatch(head=True)

    def log_message(self, *_):
        pass


def serve(port, captures=CAPTURES, *, bind=LOOPBACK, lan_subnet=None):
    bind = bind_address(bind)
    network = IPv4Network(lan_subnet) if lan_subnet else None
    if bind != LOOPBACK and network is None:
        raise ValueError("--lan-subnet é necessário para limitar o acesso na rede local")
    if network and (IPv4Address(bind) not in network
                    or not any(network.subnet_of(private) for private in PRIVATE_NETWORKS)):
        raise ValueError("--lan-subnet deve incluir o endereço de bind e ser uma sub-rede privada")
    server = ThreadingHTTPServer((bind, port), Handler)
    chosen_port = server.server_address[1]
    server.allowed_hosts = {f"{bind}:{chosen_port}"}
    if bind == LOOPBACK:
        server.allowed_hosts.add(f"localhost:{chosen_port}")
    if chosen_port == 80:
        server.allowed_hosts.update(host.split(":")[0] for host in tuple(server.allowed_hosts))
    server.client_network = network
    server.captures = captures.absolute()
    return server


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8732)
    parser.add_argument("--bind", default=LOOPBACK, help="IPv4 de loopback ou da interface LAN privada")
    parser.add_argument("--lan-subnet", help="CIDR privado autorizado para clientes, como 192.168.1.0/24")
    args = parser.parse_args()
    try:
        server = serve(args.port, bind=args.bind, lan_subnet=args.lan_subnet)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    with server:
        print(f"http://{server.server_address[0]}:{server.server_address[1]}/", flush=True)
        server.serve_forever()
