"""Train a binary classifier on randomly sampled projectile states."""
import argparse
import json
import math
import os
import random
import time
from pathlib import Path

OUT = Path(__file__).resolve().parent / "training"


def sample(rng, speed=1.0, count=3):
    dx = rng.uniform(-1, 1)
    dy = rng.uniform(-1, 1)
    vx = rng.uniform(-speed, speed)
    vy = rng.uniform(-speed, speed)
    dot = dx * vx + dy * vy
    features = [dx, dy, vx, vy, abs(vx), abs(vy), dot]
    approaching = abs(vx) + abs(vy) > 0.75 * speed and dot < 0
    close = abs(dx) + abs(dy) < 0.45 and dot < 0.15 * count / 3
    return features, int(approaching or close)


def probability(weights, bias, features):
    logit = sum(weight * value for weight, value in zip(weights, features)) + bias
    return 1 / (1 + math.exp(-max(-40, min(40, logit))))


def majority_baseline(train_labels, validation_labels):
    majority = int(sum(train_labels) * 2 >= len(train_labels))
    accuracy = sum(label == majority for label in validation_labels) / len(validation_labels)
    return majority, accuracy


def main():
    argparse.ArgumentParser(description=__doc__).parse_args()
    deadline = float(os.environ.get("ISAAC_DEADLINE_EPOCH", "inf"))
    if time.time() >= deadline:
        print("Deadline reached before training. Existing artifacts preserved.")
        return

    rng = random.Random(23)
    samples = [sample(rng) for _ in range(12000)]
    train, validation = samples[:9000], samples[9000:]
    majority, baseline = majority_baseline(
        [label for _, label in train], [label for _, label in validation]
    )
    weights = [0.0] * len(train[0][0])
    bias = 0.0
    best_model = None
    stale = 0
    rows = []
    stopped = "epoch_limit"

    for epoch in range(1, 301):
        if time.time() >= deadline:
            stopped = "deadline"
            break
        order = list(range(len(train)))
        rng.shuffle(order)
        for index in order[:3000]:
            features, label = train[index]
            error = probability(weights, bias, features) - label
            for j, value in enumerate(features):
                weights[j] -= 0.08 * error * value
            bias -= 0.08 * error

        accuracy = sum(
            (probability(weights, bias, features) >= 0.5) == label
            for features, label in validation
        ) / len(validation)
        rows.append({"epoch": epoch, "val_accuracy": round(accuracy, 6)})
        if best_model is None or accuracy > best_model["val_accuracy"]:
            best_model = {
                "weights": weights.copy(),
                "bias": bias,
                "val_accuracy": accuracy,
                "epoch": epoch,
                "train_majority": majority,
            }
            stale = 0
        else:
            stale += 1
        if stale >= 20:
            stopped = "early_stop"
            break

    if best_model is None:
        print("Deadline reached before the first epoch. Existing artifacts preserved.")
        return

    result = {
        "kind": "synthetic_offline_only",
        "train_n": len(train),
        "val_n": len(validation),
        "baseline_accuracy": baseline,
        "best_val_accuracy": best_model["val_accuracy"],
        "epochs": len(rows),
        "stopped": stopped,
    }
    OUT.mkdir(exist_ok=True)
    (OUT / "best_model.json").write_text(json.dumps(best_model), encoding="utf-8")
    (OUT / "status.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    lines = [f"train={len(train)} val={len(validation)} baseline={baseline:.4f}"]
    lines.extend(json.dumps(row) for row in rows)
    lines.append("RESULT " + json.dumps(result))
    (OUT / "train.log").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps(result))


if __name__ == "__main__":
    main()
