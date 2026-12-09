"""CLI runner for the mining project.

Usage (from repo root, any of):
    python build.py export     # regenerate Godot JSON databases from SSOT
    python build.py test       # run the pytest suite
    python build.py simulate   # run the Monte Carlo economy simulation
    python build.py validate   # headless Godot import+script check (if godot is on PATH)
    python build.py all        # export + test + simulate
"""
from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent

GODOT_CANDIDATES = ("godot", "godot4", r"C:\Program Files\Godot\Godot_v4.3-stable_win64.exe")


def _run(cmd: list[str]) -> int:
    print(f"> {' '.join(cmd)}")
    return subprocess.call(cmd, cwd=REPO_ROOT)


def export() -> int:
    return _run([sys.executable, "-m", "python_tools.data_pipeline.export"])


def test() -> int:
    return _run([sys.executable, "-m", "pytest", "python_tools/tests", "-q"])


def simulate() -> int:
    return _run([sys.executable, "-m", "python_tools.economy_sim.simulate",
                 "--days", "14", "--players", "40", "--mc", "3"])


def find_godot() -> str | None:
    for candidate in GODOT_CANDIDATES:
        path = shutil.which(candidate)
        if path:
            return path
        if Path(candidate).exists():
            return candidate
    return None


def validate() -> int:
    godot = find_godot()
    if godot is None:
        print("Godot not found on PATH; skipping headless validation.")
        print("Set GODOT_BIN or add godot4 to PATH to enable it.")
        return 0
    return _run([godot, "--headless", "--path", str(REPO_ROOT / "godot_project"),
                 "--import", "--quit"])


def all() -> int:
    for step in (export, test, simulate):
        code = step()
        if code != 0:
            return code
    return 0


COMMANDS = {
    "export": export,
    "test": test,
    "simulate": simulate,
    "validate": validate,
    "all": all,
}


def main() -> int:
    task = sys.argv[1] if len(sys.argv) > 1 else "all"
    if task not in COMMANDS:
        print(__doc__)
        return 1
    return COMMANDS[task]()


if __name__ == "__main__":
    sys.exit(main())
