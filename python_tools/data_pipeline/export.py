"""Export validated game data to JSON for the Godot client.

Usage (from repo root):
    python -m python_tools.data_pipeline.export
"""
from __future__ import annotations

import json
from pathlib import Path

from python_tools.data_pipeline import game_data as gd

REPO_ROOT = Path(__file__).resolve().parents[2]
GODOT_DATA_DIR = REPO_ROOT / "godot_project" / "data"


def build_items_db() -> dict:
    """All items keyed by id, flattened to plain dicts the Godot client parses."""
    return {item.id: item.model_dump(mode="json") for item in gd.ITEMS}


def build_recipes_db() -> dict:
    recipes = {r.id: r.model_dump(mode="json") for r in gd._RECIPES}
    # Workbench tool-crafting recipes use the same schema as refinery recipes.
    for tool_id, inputs in gd.TOOL_RECIPES.items():
        tool = gd.ITEMS_BY_ID[tool_id]
        recipes[f"craft_{tool_id}"] = {
            "id": f"craft_{tool_id}",
            "name": f"Craft {tool.name}",
            "refinery": gd.RefineryKind.WORKBENCH.value,
            "inputs": inputs,
            "output": tool_id,
            "output_qty": 1,
            "process_seconds": 120.0,
        }
    return recipes


def build_mine_db() -> dict:
    """Loot tables + rock difficulty per mine level, consumed by Godot's MineGenerator."""
    return {
        "levels": {
            str(level): {
                "loot_table": table,
                "total_weight": sum(table.values()),
                "rock_durability_range": _durability_range(level),
            }
            for level, table in gd.MINE_LOOT_TABLES.items()
        }
    }


def _durability_range(level: gd.MineLevel) -> list[int]:
    base = [60, 110, 190, 320][int(level)]
    return [base, base + int(base * 0.4)]


def export_all() -> None:
    GODOT_DATA_DIR.mkdir(parents=True, exist_ok=True)
    targets = {
        "items_db.json": build_items_db(),
        "recipes_db.json": build_recipes_db(),
        "mine_db.json": build_mine_db(),
    }
    for filename, payload in targets.items():
        path = GODOT_DATA_DIR / filename
        path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        try:
            display = path.relative_to(REPO_ROOT)
        except ValueError:
            display = path
        print(f"wrote {display} ({len(payload)} entries)")


if __name__ == "__main__":
    export_all()
