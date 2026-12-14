"""Write an aggregate report from completed room-context batches, even during a run."""

import argparse
import json
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median

from .context_loop import atomic
from .cycle import digest, require


def summarize(root):
    arms = defaultdict(list)
    n = Counter()
    for path in sorted(root.glob("batch-????/result.json")):
        result = json.loads(path.read_text())
        folder = path.parent
        n.update(
            batches=1,
            accepted=int(result["advance_experiment"]),
            train=result["new_train"],
            validation=result["validation"],
            changes=result["game"]["shadow"]["changed"],
            pairs=result["game"]["pairs"],
            same=result["game"]["same_spawn"],
        )
        for name in ("combats.json", "train.json", "validation.json"):
            data = (folder / name).read_bytes()
            require(digest(data) == result["hashes"][name], "unexpected data")
            rows = json.loads(data)
            if name == "combats.json":
                for row in rows:
                    arm = "Experimental" if row["lead"] == "True" else "Linear"
                    arms[(0, arm)].append(row)
                    arms[(row["room"], arm)].append(row)
                    n.update(queries=row["lookups"])
            else:
                for row in rows:
                    x = row["x"]
                    n.update(
                        bullets=int(x[10] > 0), obstacles=int(x[14] > 0), multiple=int(x[8] > 0.125)
                    )
    lines = [
        "# Contexto de combate · acumulado",
        "",
        f"Lotes completos **{n['batches']}** · Combates **{2 * n['pairs']}** · Ajustes aceitos **{n['accepted']}**",
        "",
        "| Sala | Mira | Limpezas | Acertos | Dano em corações | Mediana em ticks |",
        "| --- | --- | ---: | ---: | ---: | ---: |",
    ]
    for (room, arm), rows in sorted(arms.items()):
        ticks = [r["ticks"] for r in rows if r["result"] == "clear"]
        loss = sum(r["loss"] for r in rows) / 2
        hits, tears = (sum(r[k] for r in rows) for k in ("hits", "tears"))
        lines.append(
            f"| {room or 'Todas'} | {arm} | {len(ticks)}/{len(rows)} | {hits}/{tears} | {loss:g} | {median(ticks) if ticks else '—'} |"
        )
    lines.extend(
        [
            "",
            "## Cobertura do treino e da validação",
            "",
            f"- {n['queries']} consultas e {n['changes']} decisões divergentes entre as miras.",
            f"- {n['train']} exemplos de treino e {n['validation']} de validação. Descartes por perda de continuidade ou identidade do alvo somam {n['queries'] - n['train'] - n['validation']}.",
            f"- {n['bullets']} exemplos com projéteis visíveis, {n['obstacles']} com trajetória linear obstruída ou fora da área observada e {n['multiple']} com múltiplos inimigos. Há sobreposição.",
            f"- Mesma seed interna da sala em {n['same']} de {n['pairs']} pares.",
            "",
            "O acumulado reúne versões experimentais diferentes e salas preparadas. As janelas consecutivas de um alvo são correlacionadas. O resultado não estima a taxa de vitória de uma partida completa.",
        ]
    )
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    args = parser.parse_args()
    atomic(args.root / "coverage.md", summarize(args.root))
