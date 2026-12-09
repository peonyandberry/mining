"""Tests for the Phase 1 data pipeline and economy simulator."""
from __future__ import annotations

import json
from pathlib import Path

import pandas as pd
import pytest
from pydantic import ValidationError

from python_tools.data_pipeline.catalog import build_default_database
from python_tools.data_pipeline.exporter import export_databases
from python_tools.data_pipeline.schemas import (
    GameDatabase,
    ItemCategory,
    ItemDef,
    RecipeDef,
    RecipeIngredient,
)
from python_tools.economy_sim.simulator import SimConfig, run_monte_carlo, simulate_single_run


@pytest.fixture
def db() -> GameDatabase:
    return build_default_database()


# ---------------------------------------------------------------------------
# Data pipeline
# ---------------------------------------------------------------------------


class TestDatabaseIntegrity:
    def test_database_integrity(self, db: GameDatabase):
        # Every recipe input/output resolves to a known item.
        known = {item.id for item in db.items}
        assert known >= {"coal", "copper_ore", "copper_bar",
                         "iron_ore", "iron_bar", "gold_ore", "gold_bar"}
        recipe_ids = {r.id for r in db.recipes}
        assert {"smelt_copper_bar", "smelt_iron_bar", "smelt_gold_bar"} <= recipe_ids
        for recipe in db.recipes:
            for ing in [*recipe.inputs, recipe.output]:
                assert ing.item_id in known
                assert ing.quantity > 0

    def test_unknown_recipe_reference_rejected(self):
        with pytest.raises(ValidationError):
            GameDatabase(
                items=[ItemDef(id="coal", name="Coal", category=ItemCategory.FUEL,
                               base_price=8.0)],
                recipes=[RecipeDef(
                    id="smelt_unobtainium", machine_type="furnace",
                    inputs=[RecipeIngredient(item_id="missing_ore", quantity=1)],
                    output=RecipeIngredient(item_id="coal", quantity=1),
                    process_minutes=10.0,
                )],
            )

    def test_bad_id_pattern_rejected(self):
        with pytest.raises(ValidationError):
            ItemDef(id="Copper Ore!", name="Bad", category=ItemCategory.ORE,
                    base_price=1.0)

    def test_price_bounds_validated(self):
        with pytest.raises(ValidationError):
            ItemDef(id="bad_item", name="Bad", category=ItemCategory.ORE,
                    base_price=1.0, min_price_ratio=2.0, max_price_ratio=1.0)


class TestExport:
    def test_export_creates_json_files(self, db: GameDatabase, tmp_path: Path):
        paths = export_databases(tmp_path, db)
        assert set(paths) == {"items_db", "recipes_db", "tool_tiers_db"}
        for path in paths.values():
            assert path.exists()
        items = json.loads((tmp_path / "items_db.json").read_text(encoding="utf-8"))
        recipes = json.loads((tmp_path / "recipes_db.json").read_text(encoding="utf-8"))
        assert items["version"] == 1
        assert len(items["items"]) == len(db.items)
        assert recipes["version"] == 1
        assert len(recipes["recipes"]) == len(db.recipes)

    def test_export_creates_missing_dir(self, tmp_path: Path):
        nested = tmp_path / "deep" / "nested"
        paths = export_databases(nested)
        assert paths["items_db"].exists()


# ---------------------------------------------------------------------------
# Economy simulation
# ---------------------------------------------------------------------------


class TestEconomy:
    def test_economy_simulation_progression(self, db: GameDatabase):
        cfg = SimConfig(days=14, seed=7)
        df = simulate_single_run(db, cfg)
        assert isinstance(df, pd.DataFrame)
        assert list(df["day"]) == list(range(1, 15))
        # Every day earns revenue and cash ends higher than it started.
        assert (df["daily_revenue"] > 0).all()
        assert df["cash_end"].iloc[-1] > 100.0  # started with 100.0

    def test_simulation_deterministic(self, db: GameDatabase):
        a = simulate_single_run(db, SimConfig(days=6, seed=3))["cash_end"].tolist()
        b = simulate_single_run(db, SimConfig(days=6, seed=3))["cash_end"].tolist()
        assert a == b

    def test_supply_pressure_lowens_prices(self, db: GameDatabase):
        # Directly exercise the price mechanic: heavy selling pushes the
        # gold bar price down toward its floor.
        from python_tools.economy_sim.simulator import apply_sales_pressure

        gold = db.item("gold_bar")
        prices = {"gold_bar": gold.base_price}
        apply_sales_pressure(db, prices, "gold_bar", qty=100,
                             supply_elasticity=0.02)
        assert prices["gold_bar"] < gold.base_price
        assert prices["gold_bar"] >= gold.base_price * gold.min_price_ratio
        # ...and daily recovery pulls it back toward base.
        cfg = SimConfig(daily_recovery_rate=0.5)
        _recover = __import__(
            "python_tools.economy_sim.simulator",
            fromlist=["_recover_prices"])._recover_prices
        recovered = dict(prices)
        _recover(db, recovered, cfg)
        assert recovered["gold_bar"] > prices["gold_bar"]

    def test_monte_carlo_bounds(self, db: GameDatabase):
        cfg = SimConfig(days=14)
        summary = run_monte_carlo(db, cfg, runs=10)
        assert len(summary) == 10
        gold = db.item("gold_bar")
        floor = gold.base_price * gold.min_price_ratio
        ceil = gold.base_price * gold.max_price_ratio
        assert (summary["min_gold_bar_price"] >= floor - 0.01).all()
        assert (summary["max_gold_bar_price"] <= ceil + 0.01).all()
        assert (summary["final_cash"] > 0).all()


# ---------------------------------------------------------------------------
# Tool tiers (Phase 6)
# ---------------------------------------------------------------------------


class TestToolTiers:
    def test_tool_tiers_export(self, db: GameDatabase, tmp_path: Path):
        paths = export_databases(tmp_path, db)
        assert "tool_tiers_db" in paths
        tiers = json.loads(
            (tmp_path / "tool_tiers_db.json").read_text(encoding="utf-8"))
        assert tiers["version"] == 1
        assert len(tiers["tool_tiers"]) == len(db.tool_tiers)
        ids = [t["id"] for t in tiers["tool_tiers"]]
        assert ids == ["rusty_pickaxe", "copper_pickaxe", "iron_pickaxe", "gold_pickaxe"]

    def test_tier_progression_monotonic(self, db: GameDatabase):
        powers = [t.mining_power for t in db.tool_tiers]
        discounts = [t.stamina_discount for t in db.tool_tiers]
        levels = [t.tier_level for t in db.tool_tiers]
        assert powers == sorted(powers) and len(set(powers)) == len(powers)
        assert discounts == sorted(discounts)
        assert levels == [1, 2, 3, 4]

    def test_first_tier_is_free_default(self, db: GameDatabase):
        rusty = db.tool_tier("rusty_pickaxe")
        assert rusty.upgrade_cost_cash == 0.0
        assert rusty.required_materials == []
        assert rusty.stamina_discount == 0.0

    def test_upgrade_materials_reference_known_items(self, db: GameDatabase):
        known = {item.id for item in db.items}
        for tier in db.tool_tiers:
            for ing in tier.required_materials:
                assert ing.item_id in known

    def test_invalid_tier_chain_rejected(self):
        from python_tools.data_pipeline.schemas import ToolTierDef

        with pytest.raises(ValidationError):
            GameDatabase(
                items=[ItemDef(id="coal", name="Coal", category=ItemCategory.FUEL,
                               base_price=8.0)],
                tool_tiers=[
                    ToolTierDef(id="a", name="A", tier_level=1, mining_power=2.0),
                    ToolTierDef(id="b", name="B", tier_level=3, mining_power=3.0),
                ],
            )

    def test_weaker_tier_rejected(self):
        from python_tools.data_pipeline.schemas import ToolTierDef

        with pytest.raises(ValidationError):
            GameDatabase(
                items=[ItemDef(id="coal", name="Coal", category=ItemCategory.FUEL,
                               base_price=8.0)],
                tool_tiers=[
                    ToolTierDef(id="a", name="A", tier_level=1, mining_power=5.0),
                    ToolTierDef(id="b", name="B", tier_level=2, mining_power=3.0),
                ],
            )


# ---------------------------------------------------------------------------
# Tool-tier & mine-floor progression (Phase 6 simulator v2)
# ---------------------------------------------------------------------------


def _build_test_db_with_tiers() -> GameDatabase:
    base_db = build_default_database()
    if getattr(base_db, "tool_tiers", None):
        return base_db

    # Sandaran jika skema semasa belum mempunyai medan tool_tiers secara lalai
    from python_tools.data_pipeline.schemas import ToolTierDef

    data = base_db.model_dump()
    data["tool_tiers"] = [
        ToolTierDef(
            id="rusty_pickaxe", name="Rusty Pickaxe", tier_level=1,
            mining_power=2.0, stamina_discount=0.0,
            upgrade_cost_cash=0.0, required_materials=[],
        ).model_dump(mode="json"),
        ToolTierDef(
            id="copper_pickaxe", name="Copper Pickaxe", tier_level=2,
            mining_power=3.5, stamina_discount=0.10,
            upgrade_cost_cash=120.0,
            required_materials=[RecipeIngredient(item_id="copper_bar", quantity=2)],
        ).model_dump(mode="json"),
        ToolTierDef(
            id="iron_pickaxe", name="Iron Pickaxe", tier_level=3,
            mining_power=5.5, stamina_discount=0.22,
            upgrade_cost_cash=320.0,
            required_materials=[RecipeIngredient(item_id="iron_bar", quantity=2)],
        ).model_dump(mode="json"),
        ToolTierDef(
            id="gold_pickaxe", name="Gold Pickaxe", tier_level=4,
            mining_power=8.5, stamina_discount=0.35,
            upgrade_cost_cash=750.0,
            required_materials=[RecipeIngredient(item_id="gold_bar", quantity=2)],
        ).model_dump(mode="json"),
    ]
    return GameDatabase.model_validate(data)


def test_tool_tiers_and_mine_floor_progression():
    db = _build_test_db_with_tiers()
    cfg = SimConfig(
        days=30,
        max_mine_floor=3,
        auto_upgrade_tools=True,
        reserve_bars_for_upgrade=2,
        seed=77,
    )
    df = simulate_single_run(db, cfg)

    assert {"tool_tier", "tier_level", "mine_floor", "upgraded_today"}.issubset(df.columns)
    assert df["tier_level"].iloc[0] == 1
    assert df["mine_floor"].iloc[0] == 1
    assert df["tier_level"].max() >= 2
    assert df["mine_floor"].max() >= 2
    assert df["mine_floor"].between(1, 3).all()
    assert int(df["upgraded_today"].sum()) >= 1


def test_auto_upgrade_toggle_affects_tier_and_floor():
    db = _build_test_db_with_tiers()
    cfg_no_upgrade = SimConfig(
        days=20,
        max_mine_floor=3,
        auto_upgrade_tools=False,
        seed=88,
    )
    df_no_upgrade = simulate_single_run(db, cfg_no_upgrade)

    assert (df_no_upgrade["tier_level"] == 1).all()
    assert (df_no_upgrade["mine_floor"] == 1).all()
    assert int(df_no_upgrade["upgraded_today"].sum()) == 0


def test_monte_carlo_includes_tool_and_floor_columns():
    db = _build_test_db_with_tiers()
    cfg = SimConfig(days=20, max_mine_floor=3, auto_upgrade_tools=True, seed=303)
    summary = run_monte_carlo(db, cfg, runs=8)

    assert {"final_tool_tier", "max_tier_level", "max_mine_floor", "final_cash"}.issubset(summary.columns)
    assert len(summary) == 8
    assert (summary["max_tier_level"] >= 1).all()
    assert (summary["max_mine_floor"].between(1, 3)).all()
