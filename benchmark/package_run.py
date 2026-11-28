"""Empacota o controlador natural com os mesmos módulos de combate do piloto."""
import argparse
from pathlib import Path
import shutil
import tempfile


def package(policy: str, output: Path) -> None:
    if policy not in {"v2", "v3", "driver"}:
        raise ValueError("política inválida")
    if output.exists():
        raise FileExistsError(f"o destino já existe: {output}")
    source = Path(__file__).resolve().parent
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        stage = Path(temp) / "mod"
        stage.mkdir()
        for name in ("main.lua", "metadata.xml", "run_nav.lua", "run_breach.lua"):
            shutil.copyfile(source / "run_mod" / name, stage / name)
        shutil.copyfile(source / "room_mod" / "firelane.lua", stage / "run_firelane.lua")
        shutil.copyfile(source / "room_mod" / "short_search.lua", stage / "run_short_search.lua")
        (stage / "run_settings.lua").write_text(f'return "{policy}"\n', encoding="utf-8")
        stage.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--policy", choices=("v2", "v3", "driver"), required=True)
    parser.add_argument("--output", type=Path, required=True, help="diretório novo para o mod")
    args = parser.parse_args()
    try:
        package(args.policy, args.output)
    except (ValueError, OSError) as error:
        parser.exit(2, f"Falha no empacotamento: {error}\n")
