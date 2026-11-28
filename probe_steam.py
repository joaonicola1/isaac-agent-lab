"""Inventário Steam em leitura. Python 3.10+."""
import argparse
import json
import os
import re
from pathlib import Path

# Steam grava strings entre aspas e escapa barras invertidas nos KeyValues.
PAIR = re.compile(r'^\s*"([^"]+)"\s+"((?:\\.|[^"\\])*)"\s*$', re.M)
DLC = {"1426300": "Repentance", "3353470": "Repentance+"}


def pairs(path):
    return [(key.lower(), value.replace("\\\\", "\\"))
            for key, value in PAIR.findall(path.read_text(encoding="utf-8-sig"))]


def default_root():
    if os.name == "nt":
        import winreg
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
                return Path(winreg.QueryValueEx(key, "SteamPath")[0])
        except OSError:
            pass
    return Path(os.environ.get("ProgramFiles(x86)", "C:/Program Files (x86)")) / "Steam"


def inspect(root):
    libraries = [root]
    diagnostics = []
    try:
        libraries.extend(Path(v) for k, v in pairs(root / "steamapps/libraryfolders.vdf")
                         if k == "path" or (k.isdecimal() and Path(v).is_absolute()))
    except (OSError, UnicodeError) as exc:
        diagnostics.append(str(exc))
    installations = []
    for library in dict.fromkeys(libraries):
        manifest = library / "steamapps/appmanifest_250900.acf"
        try:
            fields = pairs(manifest)
        except FileNotFoundError:
            continue
        except (OSError, UnicodeError) as exc:
            diagnostics.append(str(exc))
            continue
        data = dict(fields)
        if data.get("appid") != "250900" or not data.get("installdir"):
            diagnostics.append(f"Manifesto inválido: {manifest}")
            continue
        folder = library / "steamapps/common" / data["installdir"]
        installations.append({
            "manifest": str(manifest), "directory": str(folder),
            "executable_present": (folder / "isaac-ng.exe").is_file(),
            "buildid": data.get("buildid"), "state_flags": data.get("stateflags"),
            "dlc_in_manifest": sorted({DLC[v] for k, v in fields if k == "dlcappid" and v in DLC}),
        })
    return {"libraries": list(map(str, dict.fromkeys(libraries))),
            "installations": installations, "diagnostics": diagnostics}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--steam-root", type=Path, default=default_root())
    parser.add_argument("--log", type=Path, help="log.txt opcional, para identificar a última versão executada")
    args = parser.parse_args()
    report = inspect(args.steam_root)
    if args.log:
        try:
            with args.log.open(encoding="utf-8-sig", errors="replace") as stream:
                version = next((match[1] for line in stream if
                                (match := re.search(r"Binding of Isaac:\s*(Repentance\+? v[\w.]+)", line))), None)
            report["last_logged_version"] = version
        except OSError as exc:
            report["diagnostics"].append(str(exc))
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
