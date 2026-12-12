"""Monta o HTML offline a partir dos recortes públicos, sem acessar a instalação do jogo."""
import json
import sys
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from benchmark.room_rate import measure, records

DATA = ROOT / "examples" / "horfs"


def series(name):
    lines = (DATA / f"{name}.txt").read_text(encoding="utf-8").splitlines()
    result = measure(lines)
    markers = list(records(lines))
    samples = json.loads((DATA / f"{name}.json").read_text(encoding="utf-8"))
    if result["cycles"] != len(samples) or len(samples) != 12:
        raise ValueError("esperados 12 ciclos e 12 trajetórias")
    trials = []
    for i, frames in enumerate(samples):
        start, end, following = markers[2*i:2*i+3]
        if not frames or abs(3 * len(frames) - end["ticks"]) > 2:
            raise ValueError("cadência incompatível com os ticks registrados")
        trials.append(dict(combat=end["wall_ms"] - start["wall_ms"],
                           cycle=following["wall_ms"] - start["wall_ms"],
                           outcome=end["outcome"], frames=frames))
    return dict(room=result["room"], clears=result["outcomes"].get("clear", 0),
                median=median(t["cycle"] for t in trials), trials=trials)


def render():
    arms = [series(name) for name in ("anterior", "linha")]
    if arms[0]["room"] != arms[1]["room"]:
        raise ValueError("as salas diferem")
    template = (ROOT / "demo/template.html").read_text(encoding="utf-8")
    payload = json.dumps(arms, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    return template.replace("@@DATA@@", payload)


if __name__ == "__main__":
    (ROOT / "index.html").write_text(render(), encoding="utf-8", newline="\n")
