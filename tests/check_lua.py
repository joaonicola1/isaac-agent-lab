"""Rode da raiz do projeto. Requer lupa==2.8 (extra opcional de desenvolvimento)."""
import argparse
import json
from pathlib import Path
import sys

from lupa.lua53 import LuaRuntime
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from replay import MARKER, summarize


def simulate(json_lua, extended):
    runtime = LuaRuntime(unpack_returned_tuples=True)
    lines = []
    runtime.globals().logLine = lambda line: lines.append("[INFO] - " + line)
    runtime.globals().extended = extended
    if json_lua:
        codec = runtime.execute(json_lua.read_text(encoding="utf-8-sig"))
        runtime.globals().package.loaded["json"] = codec
    else:
        # No jogo, require("json") resolve para a biblioteca que acompanha o Isaac.
        def plain(value):
            if not hasattr(value, "items"):
                return value
            pairs = dict(value.items())
            if all(type(k) is int for k in pairs):
                return [plain(pairs[i]) for i in range(1, len(pairs) + 1)]
            return {k: plain(v) for k, v in pairs.items()}
        codec = runtime.table()
        codec.EMPTY_ARRAY = runtime.table()
        codec.encode = lambda obj: json.dumps(plain(obj), separators=(",", ":"), sort_keys=True)
        runtime.globals().package.loaded["json"] = codec
    runtime.execute(Path("tests/scenarios.lua").read_text(encoding="utf-8"))
    return lines


def events(lines):
    return [json.loads(line.partition(MARKER)[2]) for line in lines if MARKER in line]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json-lua", type=Path, help="cópia instalada de resources/scripts/json.lua")
    args = parser.parse_args()
    fixture = Path("examples/synthetic.log").read_text(encoding="utf-8").splitlines()
    assert events(simulate(args.json_lua, False)) == events(fixture), "divergência com a captura"
    actions = []
    report = summarize(simulate(args.json_lua, True), actions.append)
    assert [a["reason"] for a in report["attempts"]] == [
        "mom", "death", "mom", "restart", "exit", "coop"]
    assert report["wins"] == 2
    print("OK: eventos Lua equivalentes à captura e seis desfechos simulados conferidos.")
