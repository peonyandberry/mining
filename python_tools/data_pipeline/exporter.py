"""Export validated GameDatabase objects to JSON for the Godot client."""
from __future__ import annotations

import json
from pathlib import Path

from python_tools.data_pipeline.schemas import GameDatabase


def _dump(db: GameDatabase) -> dict:
    return {
        "version": db.version,
        "items": [item.model_dump(mode="json") for item in db.items],
        "recipes": [recipe.model_dump(mode="json") for recipe in db.recipes],
        "tool_tiers": [tier.model_dump(mode="json") for tier in db.tool_tiers],
    }


def export_databases(
    output_dir: Path,
    db: GameDatabase | None = None,
) -> dict[str, Path]:
    """Write ``items_db.json`` and ``recipes_db.json`` into ``output_dir``.

    Creates ``output_dir`` if needed. Returns a mapping of artifact name to
    written path.
    """
    if db is None:
        from python_tools.data_pipeline.catalog import build_default_database
        db = build_default_database()

    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    payload = _dump(db)
    paths: dict[str, Path] = {}

    items_path = output_dir / "items_db.json"
    items_path.write_text(
        json.dumps({"version": payload["version"], "items": payload["items"]}, indent=2),
        encoding="utf-8",
    )
    paths["items_db"] = items_path

    tool_tiers_path = output_dir / "tool_tiers_db.json"
    tool_tiers_path.write_text(
        json.dumps(
            {"version": payload["version"], "tool_tiers": payload["tool_tiers"]},
            indent=2,
        ),
        encoding="utf-8",
    )
    paths["tool_tiers_db"] = tool_tiers_path

    recipes_path = output_dir / "recipes_db.json"
    recipes_path.write_text(
        json.dumps({"version": payload["version"], "recipes": payload["recipes"]}, indent=2),
        encoding="utf-8",
    )
    paths["recipes_db"] = recipes_path

    return paths
