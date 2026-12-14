"""Empacota o controlador natural com os mesmos módulos de combate do piloto."""
import argparse
from pathlib import Path
import shutil
import tempfile


def package(policy: str, output: Path, *, break_poop: bool = False, selective_poop: bool = False,
            first_hit_poop: bool = False) -> None:
    if policy not in {"v2", "v3", "driver"}:
        raise ValueError("política inválida")
    if sum((break_poop, selective_poop, first_hit_poop)) > 1:
        raise ValueError("escolha uma única política de obstáculos")
    if output.exists():
        raise FileExistsError(f"o destino já existe: {output}")
    source = Path(__file__).resolve().parent
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        stage = Path(temp) / "mod"
        stage.mkdir()
        for name in ("main.lua", "metadata.xml", "run_nav.lua", "run_breach.lua", "run_motion.lua"):
            shutil.copyfile(source / "run_mod" / name, stage / name)
        if policy == "driver":
            # Resolve the table at build time, outside the engine's callback loader.
            controller = stage / "main.lua"
            code = controller.read_text(encoding="utf-8")
            weights = (stage / "run_motion.lua").read_text(encoding="utf-8")
            if code.count('include("run_motion")') != 1:
                raise ValueError("missing or ambiguous motion module")
            inline = "(function()\n" + weights + "\nend)()"
            controller.write_text(code.replace('include("run_motion")', inline), encoding="utf-8")
        shutil.copyfile(source / "room_mod" / "firelane.lua", stage / "run_firelane.lua")
        shutil.copyfile(source / "room_mod" / "short_search.lua", stage / "run_short_search.lua")
        settings = f'{{policy="{policy}", break_poop=true}}' if break_poop else f'"{policy}"'
        if selective_poop:
            settings = f'{{policy="{policy}", selective_poop=true}}'
        if first_hit_poop:
            settings = f'{{policy="{policy}", first_hit_poop=true}}'
        (stage / "run_settings.lua").write_text(f'return {settings}\n', encoding="utf-8")
        stage.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--policy", choices=("v2", "v3", "driver"), required=True)
    parser.add_argument("--output", type=Path, required=True, help="diretório novo para o mod")
    obstacles = parser.add_mutually_exclusive_group()
    obstacles.add_argument("--break-poop", action="store_true", help="atirar em cocô comum que bloqueia o inimigo")
    obstacles.add_argument("--selective-poop", action="store_true", help="comparar custo do contorno com o da abertura")
    obstacles.add_argument("--first-hit-poop", action="store_true", help="comparar tempo estimado até o primeiro acerto")
    args = parser.parse_args()
    try:
        package(args.policy, args.output, break_poop=args.break_poop, selective_poop=args.selective_poop,
                first_hit_poop=args.first_hit_poop)
    except (ValueError, OSError) as error:
        parser.exit(2, f"Falha no empacotamento: {error}\n")
