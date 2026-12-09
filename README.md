# Mining Sim

A lightweight 2D mining & management simulation game built in **Godot 4.3**, with a
**Python 3.11+ data pipeline** as the single source of truth for all balance
(items, recipes, prices, mining costs) and a **Monte Carlo economy simulator**
that validates that balance before it ever reaches the engine.

Author: Ilham Haizi ([peonyandberry](https://github.com/peonyandberry))

## Architecture at a Glance

```
python_tools/      pydantic SSOT → JSON export → economy simulator → pytest
godot_project/     Godot 4.3 game: 4 autoloads + composable components
docs/              GDD (design & balance math) + ARCHITECTURE (systems map)
build.py           one CLI for export / sim / test / verify / package
.github/workflows/ CI (pytest + data-diff + Godot headless) and tag releases
```

- **Data-driven**: the engine never hard-codes balance — it consumes
  `godot_project/data/items_db.json` and `recipes_db.json` exported from
  pydantic models. CI fails if the JSON drifts from the Python source.
- **Tick-based time**: all durations use integer game-minutes, so machines
  finish correctly off-screen, across zone switches, and after save/load.
- **Dynamic economy**: selling pushes prices down, daily recovery pulls them
  back toward base, clamped per-item — the same formulas the simulator tests.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/GDD.md](docs/GDD.md).

## Quick Start (Windows)

```powershell
cd "path\to\mining"

# 1. Virtual environment + dependencies
python -m venv .venv
.\.venv\Scripts\activate
pip install -r requirements.txt

# 2. Export game data for Godot
python build.py export

# 3. Open godot_project/project.godot in Godot 4.3+ and press F5,
#    or launch directly:
#    & "C:\path\to\Godot_v4.3-stable_win64.exe" --path godot_project
```

## Controls

| Key | Action |
|-----|--------|
| `WASD` / Arrows | Move |
| `E` / `Space` | Interact (mine rocks, use machines, bed, market terminal) |
| `F5` / `F9` | Quick save / quick load |
| `Esc` | Close market/machine panels |

## CLI Reference (`build.py`)

| Command | What it does |
|---------|--------------|
| `python build.py export` | Regenerate `godot_project/data/items_db.json` + `recipes_db.json` from the Python SSOT |
| `python build.py sim --days 30 --runs 25` | Monte Carlo economy report (CSVs in `python_tools/economy_sim/out/`) |
| `python build.py test` | pytest suite (data integrity, exporter, economy) |
| `python build.py verify` | `test` + `export` + Godot headless tests (`phase2_smoke_test.gd`, `phase3_integration_test.gd`). Finds Godot via `--godot-bin PATH`, `$env:GODOT_BIN`, or `PATH` |
| `python build.py package --version v1.0.0` | Data export + headless `--export-release "Windows Desktop"` + zip into `builds/` |

Example:

```powershell
$env:GODOT_BIN = "C:\Godot\Godot_v4.3-stable_win64.exe"
python build.py verify
python build.py package --version v1.0.0
```

## CI / CD

- **CI** (`.github/workflows/ci.yml`) — runs on push/PR to `main` and `dev`:
  1. `python-pipeline`: pytest → data export → `git diff --exit-code godot_project/data/`
     (exported JSON must match the Python SSOT) → 30-day economy simulation.
  2. `godot-headless-tests`: Godot 4.3 container runs both headless test
     scripts (35 smoke checks + 30 integration checks).
- **Release** (`.github/workflows/release.yml`) — triggered by tags `v*`:
  verifies the pipeline, exports the Windows Desktop build headlessly, and
  publishes `MiningSim_<tag>_Windows_x64.zip` to GitHub Releases automatically.

Releasing:

```powershell
git tag v1.0.0
git push origin main --tags   # Release workflow builds & publishes the zip
```

## Project Layout

```
python_tools/
  data_pipeline/    schemas.py (pydantic) · catalog.py (SSOT) · exporter.py
  economy_sim/      simulator.py (SimConfig, Monte Carlo)
  tests/            pytest suite
godot_project/
  data/             items_db.json · recipes_db.json   (generated, tracked)
  scripts/autoload/ event_bus · time_manager · economy_manager · save_manager
  scripts/components/ interactable · inventory · durability · processor
  scripts/entities/ player · ore_node · smelting_machine · interaction_hotspot
  scripts/ui/       hud · market_panel · machine_panel
  scripts/tests/    phase2_smoke_test.gd · phase3_integration_test.gd
  scenes/           main.tscn · entities/ · components/ · ui/
```

## Verification Status

- `python build.py test` — 10/10 pytest passing
- `phase2_smoke_test.gd` — 35/35 headless checks passing
- `phase3_integration_test.gd` — 30/30 headless checks passing
  (mine → smelt → off-screen catch-up → sell → save → load-exact)
