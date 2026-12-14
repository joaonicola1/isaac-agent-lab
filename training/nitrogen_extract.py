"""Read bounded blocks of NVIDIA's label archives. Never unpack arbitrary paths."""

import argparse
import gzip
import hashlib
import json
import re
import tarfile
from pathlib import Path, PurePosixPath
from urllib.request import Request, urlopen

REV = "b171bc8ed2e3c311e9305ebb993c56ef565ab509"
ROOT = f"https://huggingface.co/datasets/nvidia/NitroGen/resolve/{REV}/actions/"
GAMES = {
    "the_binding_of_isaac__repentance",
    "the_binding_of_isaac__rebirth",
    "the_binding_of_isaac",
}
MIB = 1024**2


def chunks(stream, action="actions_processed.parquet"):
    """The archive groups adjacent files by video/chunk, in arbitrary file order."""
    group, parts = None, {}
    with tarfile.open(fileobj=stream, mode="r|", bufsize=256 * 1024) as archive:
        # Keep the parser's memory bounded on Python versions before stream=True.
        for member in archive:
            archive.members.clear()
            if not member.isfile():
                continue
            path = PurePosixPath(member.name)
            if path.name not in ("metadata.json", action):
                continue
            if group != path.parent:
                group, parts = path.parent, {}
            if member.size > 2 * MIB:
                raise ValueError("oversized member")
            parts[path.name] = archive.extractfile(member).read()
            if len(parts) != 2:
                continue
            meta = json.loads(parts["metadata.json"])
            if meta.get("game") not in GAMES:
                continue
            video = meta["original_video"]["video_id"]
            chunk = str(meta["chunk_id"])
            if not re.fullmatch(r"[a-zA-Z0-9_-]{1,80}", video) or not re.fullmatch(
                r"\d{1,8}", chunk
            ):
                raise ValueError("invalid key")
            if path.parent.name != f"{video}_chunk_{chunk}" or path.parent.parent.name != video:
                raise ValueError("video/chunk mismatch")
            yield meta, parts[action]


def extract(shard, output, limit, max_chunks, raw=False):
    if not (0 <= shard < 100 and limit > 0 and max_chunks > 0):
        raise ValueError("invalid shard or limit")
    name = f"SHARD_{shard:04d}.tar.gz"
    output.mkdir(parents=True, exist_ok=True)
    req = Request(ROOT + name, headers={"Range": f"bytes=0-{limit * MIB - 1}"})
    count, videos = 0, set()
    with urlopen(req, timeout=60) as http:
        if http.status != 206 or not http.headers.get("Content-Range", "").startswith("bytes 0-"):
            raise ValueError("server did not accept a bounded transfer")
        size = int(http.headers["Content-Length"])
        if size > limit * MIB:
            raise ValueError("range exceeded")
        with gzip.GzipFile(fileobj=http) as stream:
            try:
                action = "actions_raw.parquet" if raw else "actions_processed.parquet"
                for meta, data in chunks(stream, action):
                    if raw and meta["game"] != "the_binding_of_isaac__repentance":
                        continue
                    video = meta["original_video"]["video_id"]
                    base = output / (video + "_chunk_" + str(meta["chunk_id"]))
                    meta.update(
                        kind=action,
                        shard=shard,
                        nitrogen_revision=REV,
                        action_sha256=hashlib.sha256(data).hexdigest(),
                    )
                    if not data.startswith(b"PAR1") or not data.endswith(b"PAR1"):
                        raise ValueError("invalid parquet")
                    if base.with_suffix(".json").exists():
                        recorded = json.loads(base.with_suffix(".json").read_text(encoding="utf-8"))
                        saved = hashlib.sha256(
                            base.with_suffix(".parquet").read_bytes()
                        ).hexdigest()
                        if (
                            recorded["nitrogen_revision"] != REV
                            or recorded["action_sha256"] != saved
                            or recorded.get("kind", "actions_processed.parquet") != action
                            or meta["action_sha256"] != saved
                        ):
                            raise ValueError("conflicting cached chunk")
                    else:
                        base.with_suffix(".parquet").write_bytes(data)
                        base.with_suffix(".json").write_text(json.dumps(meta), encoding="utf-8")
                    if video not in videos:
                        print(name, meta["game"], video, flush=True)
                        videos.add(video)
                    count += 1
                    if count >= max_chunks:
                        break
            except (EOFError, tarfile.ReadError):
                # Prefixes can end mid-stream. Only complete pairs were emitted.
                if http.length != 0:
                    raise
        print(
            name,
            "complete pairs",
            count,
            "videos",
            len(videos),
            "MiB read",
            round((size - http.length) / MIB, 1),
            flush=True,
        )


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--output", type=Path, required=True)
    p.add_argument("--shard", type=int, required=True)
    p.add_argument("--mib", type=int, default=256)
    p.add_argument("--chunks", type=int, default=2500)
    p.add_argument("--raw-repentance", action="store_true")
    args = p.parse_args()
    extract(args.shard, args.output, args.mib, args.chunks, args.raw_repentance)
