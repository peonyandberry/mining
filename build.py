"""CLI runner for the mining project.

Usage (from repo root):
    python build.py export                  # write godot_project/data/*.json
    python build.py sim --days 30 --runs 25 # economy simulation report
    python build.py test                    # pytest -v python_tools/tests
"""
from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(REPO_ROOT))

GODOT_DATA_DIR = REPO_ROOT / "godot_project" / "data"


def cmd_export(args: argparse.Namespace) -> int:
    from python_tools.data_pipeline.catalog import build_default_database
    from python_tools.data_pipeline.exporter import export_databases

    paths = export_databases(GODOT_DATA_DIR, build_default_database())
    for name, path in paths.items():
        print(f"wrote {path} ({name})")
    return 0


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


def main() -> int:
    parser = argparse.ArgumentParser(prog="build.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("export", help="export items_db.json / recipes_db.json for Godot")

    p_sim = sub.add_parser("sim", help="run the economy simulation")
    p_sim.add_argument("--days", type=int, default=14)
    p_sim.add_argument("--runs", type=int, default=25)
    p_sim.add_argument("--seed", type=int, default=42)

    p_test = sub.add_parser("test", help="run the pytest suite")
    p_test.add_argument("--quiet", action="store_true")

    args = parser.parse_args()
    return {"export": cmd_export, "sim": cmd_sim, "test": cmd_test}[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
