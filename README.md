# Mining & Management Simulation

A 2D/2.5D mining & management simulation game built in **Godot 4.3**, with a
**Python 3.11+** data pipeline and Monte Carlo economy simulator acting as the
single source of truth for all game balance.

```
python_tools/            # SSOT data models, exporters, economy sim, tests
godot_project/           # Godot 4.3 game (autoloads, components, scenes, UI)
docs/                    # GDD, economy/time rules, save schema
build.py                 # one-stop CLI runner
.github/workflows/       # CI: pytest + Godot headless validation
```

## Quick start (Windows PowerShell / CMD)

```powershell
# 1. Install Python dependencies (use a venv if you like)
python -m pip install -r python_tools/requirements.txt

# 2. Regenerate the Godot JSON databases from the Python SSOT
python build.py export

# 3. Run the test suite (data + economy)
python build.py test

# 4. Run a 14-day Monte Carlo economy simulation
python build.py simulate

# 5. Open the game in Godot 4.3+
#    Import godot_project/project.godot, then press F5.
```

Git workflow:

```powershell
git remote add origin https://github.com/peonyandberry/mining.git
git push -u origin main
```

## Architecture

### Python side (`python_tools/`)
- `data_pipeline/game_data.py` — pydantic models: ores, minerals, tools,
  recipes, mine loot tables. Every id is validated (recipes must reference
  known items).
- `data_pipeline/export.py` — writes `godot_project/data/items_db.json`,
  `recipes_db.json`, `mine_db.json`.
- `economy_sim/simulate.py` — multi-day agent simulation (stamina/time costs,
  weight-capped hauls, dynamic prices), pandas summaries in
  `economy_sim/out/`.
- `tests/` — pytest suite (19 tests) covering model validation, exporter
  output, market dynamics, and simulation determinism.

### Godot side (`godot_project/`)
- **Autoloads**: `EventBus` (all cross-system signals), `TimeManager`
  (tick-based clock + catch-up), `EconomyManager` (supply/demand prices),
  `SaveManager` (JSON slots), `GameData` (JSON DB access).
- **Components** (composition, attach to any node):
  `InteractableComponent`, `InventoryComponent`, `DurabilityComponent`,
  `ProcessorComponent`.
- **Scenes**: `Main.tscn` wires the base (market stall, furnace, workbench,
  crusher), the mine level (`MineGenerator`), player, HUD and panels.
- All economy math runs on **integer game-minutes**, never `delta` — machines
  complete correctly across level changes and save/load.

## Controls (default)
| Key | Action |
|-----|--------|
| Arrows / WASD (ui_*) | Move |
| Enter / Space (ui_accept) | Swing pickaxe at nearby rock |
| Esc (ui_cancel) | Close panels |
| F5-style saves via `ui_save` / `ui_load` | Quick save / load |

See `docs/` for the full GDD, balance rules, and save schema.
