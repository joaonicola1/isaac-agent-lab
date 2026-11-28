"""Evaluate the fixed classifier on reproducible synthetic scenarios."""
import json
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
if __package__ in (None, ""):
    sys.path.insert(0, str(ROOT.parent))

from train_offline import probability, sample
MODEL = ROOT / "best_model.json"
REPORT = ROOT / "generalization_summary.md"
SCENARIOS = [
    ("nominal", 1.0, 3),
    ("fast", 1.8, 3),
    ("slow", 0.55, 3),
    ("dense", 1.0, 7),
    ("sparse", 1.0, 1),
    ("fast_dense", 1.8, 7),
]


def score(weights, bias, seed, speed, count, majority, n=600):
    rng = random.Random(seed)
    model_hits = baseline_hits = 0
    for _ in range(n):
        features, label = sample(rng, speed, count)
        model_hits += (probability(weights, bias, features) >= 0.5) == label
        baseline_hits += majority == label
    return model_hits / n, baseline_hits / n


def main():
    model = json.loads(MODEL.read_text(encoding="utf-8"))
    lines = [
        "# Generalização sintética",
        "",
        "Classificador v1 fixo, três lotes de 600 exemplos por cenário. "
        "O baseline prevê sempre a classe majoritária do treino. "
        "O parâmetro `count` altera o limiar do rótulo de um único estado de projétil.",
        "",
        "| Lote | Cenário | Acurácia v1 | Baseline |",
        "| ---: | --- | ---: | ---: |",
    ]
    for batch, seed in enumerate((101, 202, 303), 1):
        for name, speed, count in SCENARIOS:
            accuracy, baseline = score(
                model["weights"], model["bias"], seed, speed, count, model["train_majority"]
            )
            lines.append(f"| {batch} | {name} | {accuracy:.4f} | {baseline:.4f} |")
    lines += ["", "O painel avalia o v1. Uma avaliação final com conjunto reservado está fora deste painel."]
    REPORT.write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
