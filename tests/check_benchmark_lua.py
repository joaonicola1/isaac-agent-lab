"""Run the benchmark's Lua assertions with the same Lua runtime as check_lua."""
from pathlib import Path

from lupa.lua53 import LuaRuntime


if __name__ == "__main__":
    for path in sorted(Path("benchmark").glob("test_*.lua")):
        print(path.as_posix(), flush=True)
        LuaRuntime().execute(path.read_text(encoding="utf-8"), name=path.as_posix())
