"""Tests for the SSOT data models and the exporter output."""
from __future__ import annotations

import json
from pathlib import Path

import pytest
from pydantic import ValidationError

from python_tools.data_pipeline import export, game_data as gd

REPO_ROOT = Path(__file__).resolve().parents[2]


# ---------------------------------------------------------------------------
# SSOT validation
# ---------------------------------------------------------------------------


class TestGameData:
    def test_item_ids_unique(self):
        ids = [i.id for i in gd.ITEMS]
        assert len(ids) == len(set(ids))

    def test_recipe_ids_unique(self):
        ids = list(gd.RECIPES_BY_ID)
        assert len(ids) == len(set(ids))

    def test_recipe_inputs_reference_known_items(self):
        # game_data's model_validator enforces this at construction; re-assert
        for recipe in gd.RECIPES_BY_ID.values():
            assert recipe.output in gd.ITEMS_BY_ID
            for inp in recipe.inputs:
                assert inp in gd.ITEMS_BY_ID

    def test_loot_table_weights_positive(self):
        for level, table in gd.MINE_LOOT_TABLES.items():
            assert table, f"level {level} has empty loot table"
            assert all(w > 0 for w in table.values())

    def test_invalid_item_rejected(self):
        with pytest.raises(ValidationError):
            gd.Item(id="Bad Id", name="x", category=gd.ItemCategory.MISC, base_price=-5)

    def test_tool_tier_bounds(self):
        with pytest.raises(ValidationError):
            gd.Tool(id="bad_tool", name="Bad", category=gd.ItemCategory.TOOL,
                    base_price=1, tier=99, power=1, max_durability=1,
                    stamina_per_swing=1, swing_seconds=1)


# ---------------------------------------------------------------------------
# Exporter
# ---------------------------------------------------------------------------


class TestExporter:
    def test_export_writes_valid_json(self, tmp_path: Path, monkeypatch):
        monkeypatch.setattr(export, "GODOT_DATA_DIR", tmp_path)
        export.export_all()
        for name in ("items_db.json", "recipes_db.json", "mine_db.json"):
            path = tmp_path / name
            assert path.exists()
            json.loads(path.read_text(encoding="utf-8"))

    def test_items_db_matches_ssot_count(self, tmp_path: Path, monkeypatch):
        monkeypatch.setattr(export, "GODOT_DATA_DIR", tmp_path)
        export.export_all()
        items = json.loads((tmp_path / "items_db.json").read_text(encoding="utf-8"))
        assert len(items) == len(gd.ITEMS)
        assert set(items) == set(gd.ITEMS_BY_ID)

    def test_recipes_db_includes_tool_recipes(self, tmp_path: Path, monkeypatch):
        monkeypatch.setattr(export, "GODOT_DATA_DIR", tmp_path)
        export.export_all()
        recipes = json.loads((tmp_path / "recipes_db.json").read_text(encoding="utf-8"))
        assert "craft_pickaxe_copper" in recipes
        assert recipes["craft_pickaxe_copper"]["output"] == "pickaxe_copper"


# ---------------------------------------------------------------------------
# Real exported files (regenerate via `python -m python_tools.data_pipeline.export`)
# ---------------------------------------------------------------------------


class TestExportedFilesOnDisk:
    @pytest.fixture
    def items_db(self) -> dict:
        path = REPO_ROOT / "godot_project" / "data" / "items_db.json"
        assert path.exists(), "run `python -m python_tools.data_pipeline.export` first"
        return json.loads(path.read_text(encoding="utf-8"))

    def test_committed_items_db_current(self, items_db: dict):
        assert set(items_db) == set(gd.ITEMS_BY_ID)
