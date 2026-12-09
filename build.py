"""CLI runner for the mining project.

Usage (from repo root):
    python build.py export                     # write godot_project/data/*.json
    python build.py sim --days 30 --runs 25    # economy simulation report
    python build.py test                       # pytest -v python_tools/tests
    python build.py verify [--godot-bin PATH]  # pytest + export + Godot headless tests
    python build.py package --version v1.0.0   # data + Windows export + zip
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(REPO_ROOT))

GODOT_DATA_DIR = REPO_ROOT / "godot_project" / "data"
BUILDS_DIR = REPO_ROOT / "builds"
GODOT_CANDIDATES = ("godot", "godot4")


def find_godot(explicit: str | None = None) -> str | None:
    """Resolve the Godot binary: --godot-bin flag, $GODOT_BIN, then PATH."""
    if explicit:
        return explicit if Path(explicit).exists() else None
    env = os.environ.get("GODOT_BIN")
    if env and Path(env).exists():
        return env
    for candidate in GODOT_CANDIDATES:
        which = shutil.which(candidate)
        if which:
            return which
    return None


def _run(cmd: list[str], **kwargs) -> int:
    print(f"> {' '.join(cmd)}")
    return subprocess.call(cmd, cwd=REPO_ROOT, **kwargs)


def _export_data() -> int:
    from python_tools.data_pipeline.catalog import build_default_database
    from python_tools.data_pipeline.exporter import export_databases

    paths = export_databases(GODOT_DATA_DIR, build_default_database())
    for name, path in paths.items():
        print(f"wrote {path} ({name})")
    return 0


def _generate_sprites() -> int:
    from python_tools.asset_processor.pixel_sprites import generate_all_sprites

    created = generate_all_sprites(REPO_ROOT / "godot_project" / "assets" / "sprites")
    for name, path in created.items():
        print(f"[SPRITE] {name} -> {path}")
    return 0


# --- Commands -------------------------------------------------------------------


def cmd_export(args: argparse.Namespace) -> int:
    return _export_data()


def cmd_sprites(args: argparse.Namespace) -> int:
    return _generate_sprites()


def cmd_sim(args: argparse.Namespace) -> int:
    import pandas as pd

    from python_tools.data_pipeline.catalog import build_default_database
    from python_tools.economy_sim.simulator import SimConfig, run_monte_carlo, simulate_single_run

    pd.set_option("display.width", 120)
    db = build_default_database()
    cfg = SimConfig(days=args.days, seed=args.seed)

    print(f"=== Single run (days={args.days}, seed={args.seed}) — last 5 days ===")
    single = simulate_single_run(db, cfg)
    print(single.tail(5).to_string(index=False))

    print(f"\n=== Monte Carlo ({args.runs} runs) ===")
    mc = run_monte_carlo(db, cfg, runs=args.runs)
    stats = mc[["final_cash", "avg_daily_revenue",
                "min_gold_bar_price", "max_gold_bar_price"]].describe()
    print(stats.round(2).to_string())

    out_dir = REPO_ROOT / "python_tools" / "economy_sim" / "out"
    out_dir.mkdir(parents=True, exist_ok=True)
    single.to_csv(out_dir / "single_run.csv", index=False)
    mc.to_csv(out_dir / "monte_carlo.csv", index=False)
    print(f"\nCSVs written to {out_dir}")
    return 0


def cmd_test(args: argparse.Namespace) -> int:
    cmd = [sys.executable, "-m", "pytest", "-v", "python_tools/tests"]
    if args.quiet:
        cmd = [sys.executable, "-m", "pytest", "-q", "python_tools/tests"]
    return subprocess.call(cmd, cwd=REPO_ROOT)


def cmd_verify(args: argparse.Namespace) -> int:
    """Full verification: pytest, regenerate JSON, run Godot headless tests."""
    print("=== [1/3] pytest ===")
    code = subprocess.call([sys.executable, "-m", "pytest", "-q", "python_tools/tests"],
                           cwd=REPO_ROOT)
    if code != 0:
        return code

    print("=== [2/3] regenerate data exports ===")
    code = _export_data()
    if code != 0:
        return code

    godot = find_godot(args.godot_bin)
    if godot is None:
        print("Godot not found (--godot-bin / $GODOT_BIN / PATH); "
              "skipping Godot headless tests. Python checks passed.")
        return 0

    print("=== [3/3] Godot headless tests ===")
    scripts = ["phase2_smoke_test", "phase3_integration_test"]
    phase4 = REPO_ROOT / "godot_project" / "scripts" / "tests" / "phase4_upgrade_test.gd"
    if phase4.exists():
        scripts.append("phase4_upgrade_test")
    for script in scripts:
        code = _run([godot, "--headless", "--path", "godot_project",
                     "--script", f"res://scripts/tests/{script}.gd"])
        if code != 0:
            print(f"FAILED: {script} (exit {code})")
            return code
    print("verify: all checks passed")
    return 0


def cmd_package(args: argparse.Namespace) -> int:
    """Export data, build the Windows release via Godot headless, zip it."""
    godot = find_godot(args.godot_bin)
    if godot is None:
        print("ERROR: Godot binary required for packaging "
              "(--godot-bin, $GODOT_BIN, or 'godot' on PATH).")
        return 1
    version = args.version.lstrip("v")

    print("=== [1/3] regenerate data exports ===")
    code = _export_data()
    if code != 0:
        return code

    BUILDS_DIR.mkdir(exist_ok=True)
    print("=== [2/3] Godot headless export-release 'Windows Desktop' ===")
    code = _run([godot, "--headless", "--path", "godot_project",
                 "--export-release", "Windows Desktop",
                 str(BUILDS_DIR / "MiningSim_Windows_x64.exe")])
    if code != 0:
        print("ERROR: export-release failed (is the export template installed?)")
        return code

    zip_path = BUILDS_DIR / f"MiningSim_v{version}_Windows_x64.zip"
    print(f"=== [3/3] packaging {zip_path.name} ===")
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
        exe = BUILDS_DIR / "MiningSim_Windows_x64.exe"
        if exe.exists():
            zf.write(exe, arcname="MiningSim.exe")
        readme = REPO_ROOT / "README.md"
        if readme.exists():
            zf.write(readme, arcname="README.md")
    print(f"packaged: {zip_path} ({zip_path.stat().st_size // 1024} KB)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(prog="build.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("export", help="export items_db.json / recipes_db.json for Godot")

    sub.add_parser("sprites", help="regenerate pixel art sprite sheets into godot_project/assets/sprites")

    p_sim = sub.add_parser("sim", help="run the economy simulation")
    p_sim.add_argument("--days", type=int, default=14)
    p_sim.add_argument("--runs", type=int, default=25)
    p_sim.add_argument("--seed", type=int, default=42)

    p_test = sub.add_parser("test", help="run the pytest suite")
    p_test.add_argument("--quiet", action="store_true")

    p_verify = sub.add_parser("verify", help="pytest + data export + Godot headless tests")
    p_verify.add_argument("--godot-bin", default=None,
                          help="path to the Godot executable (else $GODOT_BIN or PATH)")

    p_pkg = sub.add_parser("package", help="data export + Windows release build + zip")
    p_pkg.add_argument("--version", required=True, help='version tag, e.g. "v1.0.0"')
    p_pkg.add_argument("--godot-bin", default=None)

    args = parser.parse_args()
    return {
        "export": cmd_export,
        "sprites": cmd_sprites,
        "sim": cmd_sim,
        "test": cmd_test,
        "verify": cmd_verify,
        "package": cmd_package,
    }[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
