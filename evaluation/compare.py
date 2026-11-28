"""Compare duas estratégias em seeds pareadas.

Na raiz do projeto, execute: python evaluation/compare.py agente-a.csv agente-b.csv
Use --seeds 3, por exemplo, para um ensaio com três seeds por arquivo.

Cada CSV UTF-8 tem cabeçalho seed,outcome,score e uma linha por tentativa.
Exemplo: ABCD EFGH,win,12345. Outcome aceita win, death, restart, exit e other_ending. A coluna
score aceita um inteiro ou um campo vazio quando o placar não foi medido.
Cada arquivo representa um agente. Registre win ao derrotar Mom. Use os
mesmos personagem (Isaac), dificuldade (Normal), versão e regras de score.
Reserve as seeds antes do treino. O CSV não comprova essas condições.
"""

import argparse
import csv
from pathlib import Path
from statistics import median


def load_runs(path):
    runs = {}
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source, strict=True)
        if reader.fieldnames != ["seed", "outcome", "score"]:
            raise ValueError(f"{path}: cabeçalho esperado: seed,outcome,score")
        for row in reader:
            if None in row or None in row.values():
                raise ValueError(f"{path}, linha {reader.line_num}: esperadas três colunas")
            seed = "".join(row["seed"].upper().split())
            outcome = row["outcome"].strip()
            if not seed or seed in runs:
                raise ValueError(f"{path}, linha {reader.line_num}: seed vazia ou repetida")
            if outcome not in {"win", "death", "restart", "exit", "other_ending"}:
                raise ValueError(f"{path}, linha {reader.line_num}: resultado inválido")
            score = row["score"].strip()
            try:
                score = int(score) if score else None
            except ValueError:
                raise ValueError(f"{path}, linha {reader.line_num}: placar inválido") from None
            runs[seed] = (outcome, score)
    return runs


def compare(first, second, count):
    if count < 1:
        raise ValueError("o número esperado de seeds deve ser positivo")
    if first.keys() != second.keys():
        raise ValueError("os arquivos contêm conjuntos de seeds diferentes")
    if len(first) != count:
        raise ValueError(f"esperadas {count} seeds por agente, encontradas {len(first)}")
    wins_a = {seed for seed, (outcome, _) in first.items() if outcome == "win"}
    wins_b = {seed for seed, (outcome, _) in second.items() if outcome == "win"}
    totals = f"Vitórias em {count} seeds: A = {len(wins_a)}, B = {len(wins_b)}."
    if len(wins_a) != len(wins_b):
        winner = "A" if len(wins_a) > len(wins_b) else "B"
        return f"{totals} Vencedor por vitórias: {winner}."
    shared = wins_a & wins_b
    if not shared:
        return f"{totals} Empate sem vitórias em comum."
    missing = sum(first[seed][1] is None or second[seed][1] is None for seed in shared)
    if missing:
        return f"{totals} Desempate pendente: falta placar em {missing} de {len(shared)} pares."
    difference = median(first[seed][1] - second[seed][1] for seed in shared)
    totals += f" Mediana de A menos B em {len(shared)} vitórias comuns: {difference:g}."
    if difference == 0:
        return f"{totals} Empate."
    winner = "A" if difference > 0 else "B"
    return f"{totals} Vencedor por pontuação: {winner}."


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("agente_a", type=Path)
    parser.add_argument("agente_b", type=Path)
    parser.add_argument("--seeds", type=int, default=100)
    args = parser.parse_args()
    try:
        print(compare(load_runs(args.agente_a), load_runs(args.agente_b), args.seeds))
    except (ValueError, OSError, csv.Error) as error:
        parser.exit(2, f"Erro: {error}\n")


if __name__ == "__main__":
    main()
