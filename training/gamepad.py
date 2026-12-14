"""Learn a short-horizon stick prior on local NitroGen action annotations."""

import argparse
import itertools
import json
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path

from .nitrogen_extract import GAMES, REV


def encode(x, y):
    # Preserve the dataset's coordinate convention. Zero denotes neutral.
    if x * x + y * y < 0.35**2:
        return 0
    if abs(x) > 2 * abs(y):
        return 1 if x > 0 else 2
    if abs(y) > 2 * abs(x):
        return 3 if y > 0 else 4
    return 5 + 2 * (x < 0) + (y < 0)


def sequence(xs):
    # Ten observations/s. Never form a window across two chunks or a reset.
    for i in range(2, len(xs) - 2):
        if any(xs[i - 2 : i + 1]):
            yield tuple(xs[i - 2 : i + 1]), xs[i + 2]


def fit_stream(model, seq):
    for history, target in sequence(seq):
        for depth in (1, 2, 3):
            model[history[-depth:]][target] += 1


def forecast(model, history):
    for depth in (3, 2, 1):
        counts = model.get(history[-depth:])
        if counts and counts.total() >= 32:
            return counts.most_common(1)[0][0]
    return history[-1]


def score(model, sequences):
    result = Counter()
    for seq in sequences:
        for h, y in sequence(seq):
            guess = forecast(model, h)
            result.update(
                n=1,
                correct=int(guess == y),
                repeat=int(h[-1] == y),
                changed=int(h[-1] != y),
                recovered=int(h[-1] != y and guess == y),
            )
    if not result["n"]:
        raise ValueError("no eligible examples")
    return dict(
        result, accuracy=result["correct"] / result["n"], persistence=result["repeat"] / result["n"]
    )


def load(folder):
    import numpy as np
    import pyarrow.parquet as pq

    spans, data, seen = defaultdict(list), defaultdict(list), {}
    skipped = Counter()
    for file in sorted(folder.glob("*.json")):
        meta = json.loads(file.read_text(encoding="utf-8"))
        v = meta["original_video"]
        source = v["video_id"]
        if (
            meta["game"] not in GAMES
            or meta.get("kind", "actions_processed.parquet") != "actions_processed.parquet"
        ):
            raise ValueError("unexpected label source")
        if meta["nitrogen_revision"] != REV or meta["chunk_size"] != 1200 or v["duration"] != 20:
            raise ValueError("expected the pinned 60 Hz corpus")
        start, stop = v["start_frame"], v["end_frame"]
        if stop - start != 1199:
            raise ValueError("invalid frame range")
        spans[source].append((start, stop))
        path = file.with_suffix(".parquet")
        if sha256(path.read_bytes()).hexdigest() != meta["action_sha256"]:
            raise ValueError("checksum mismatch")
        table = pq.read_table(path, columns=["j_left", "j_right"], use_threads=False)
        if table.num_rows != 1200:
            raise ValueError("inconsistent length")
        sticks = []
        for col in table.columns:
            values = col.combine_chunks()
            if values.null_count or (values.value_lengths().to_numpy() != 2).any():
                raise ValueError("missing joystick")
            a = values.values.to_numpy().reshape(-1, 2)
            if not np.isfinite(a).all() or np.max(np.abs(a)) > 1.000001:
                raise ValueError("invalid axis")
            sticks.append(a)
        key = sha256(b"".join(a.tobytes() for a in sticks)).digest()
        xs = [
            int(encode(float(x), float(y))) + 9 * int(encode(float(u), float(vv)))
            for (x, y), (u, vv) in zip(sticks[0][::6], sticks[1][::6])
        ]
        if sum(bool(x) for x in xs) < 20:
            skipped["low_activity"] += 1
        elif key in seen:
            skipped["duplicate"] += 1
        else:
            seen[key] = source
            data[source].append(xs)
    for intervals in spans.values():
        intervals.sort()
        if any(x[1] >= y[0] for x, y in itertools.pairwise(intervals)):
            raise ValueError("overlapping chunks")
    return data, skipped


def train(data, test):
    if not test or not test < set(data):
        raise ValueError("hold out entire videos")
    model = defaultdict(Counter)
    for video in sorted(set(data) - test):
        for seq in data[video]:
            fit_stream(model, seq)
    metrics = {
        "train_videos": len(data) - len(test),
        "test_videos": len(test),
        "contexts": len(model),
        "train_examples": sum(c.total() for h, c in model.items() if len(h) == 1),
        "test": score(model, [seq for v in sorted(test) for seq in data[v]]),
        "per_video": {v: score(model, data[v]) for v in sorted(test)},
    }
    return model, metrics


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder", type=Path)
    p.add_argument("--output", type=Path, required=True)
    p.add_argument("--test", nargs="+", required=True)
    args = p.parse_args()
    data, skipped = load(args.folder)
    model, metrics = train(data, set(args.test))
    metrics.update(skipped=skipped, retained_chunks=sum(map(len, data.values())))
    args.output.mkdir(parents=True, exist_ok=False)
    (args.output / "metrics.json").write_text(json.dumps(metrics, indent=2))
    (args.output / "gamepad.json").write_text(
        json.dumps(
            {
                "source": "NVIDIA/NitroGen",
                "revision": REV,
                "license": "CC BY-NC 4.0",
                "counts": {",".join(map(str, h)): dict(c) for h, c in model.items()},
            }
        )
    )
    print(json.dumps(metrics, indent=2))
