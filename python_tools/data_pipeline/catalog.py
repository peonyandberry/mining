"""Default catalog: the Single Source of Truth for game data.

All items and recipes in the shipped game are defined here. Changing balance
means changing this file, re-exporting, and re-running the simulator.
"""
from __future__ import annotations

from python_tools.data_pipeline.schemas import (
    GameDatabase,
    ItemCategory,
    ItemDef,
    RecipeDef,
    RecipeIngredient,
    ToolTierDef,
)


def build_default_database() -> GameDatabase:
    """Construct the validated default GameDatabase."""
    items: list[ItemDef] = [
        # Fuels
        ItemDef(
            id="coal", name="Coal", category=ItemCategory.FUEL,
            base_price=8.0, min_price_ratio=0.6, max_price_ratio=2.0,
            stack_size=99,
            mine_time_minutes=1.6, stamina_cost=2.5, hardness=1.0,
        ),
        # Ores
        ItemDef(
            id="copper_ore", name="Copper Ore", category=ItemCategory.ORE,
            base_price=6.0, min_price_ratio=0.6, max_price_ratio=1.8,
            stack_size=50,
            mine_time_minutes=1.4, stamina_cost=3.0, hardness=1.2,
        ),
        ItemDef(
            id="iron_ore", name="Iron Ore", category=ItemCategory.ORE,
            base_price=12.0, min_price_ratio=0.6, max_price_ratio=1.8,
            stack_size=50,
            mine_time_minutes=2.2, stamina_cost=4.5, hardness=2.0,
        ),
        ItemDef(
            id="gold_ore", name="Gold Ore", category=ItemCategory.ORE,
            base_price=28.0, min_price_ratio=0.5, max_price_ratio=2.2,
            stack_size=50,
            mine_time_minutes=3.4, stamina_cost=6.5, hardness=3.2,
        ),
        # Bars (refined)
        ItemDef(
            id="copper_bar", name="Copper Bar", category=ItemCategory.BAR,
            base_price=17.0, min_price_ratio=0.7, max_price_ratio=1.6,
            stack_size=50,
        ),
        ItemDef(
            id="iron_bar", name="Iron Bar", category=ItemCategory.BAR,
            base_price=32.0, min_price_ratio=0.7, max_price_ratio=1.6,
            stack_size=50,
        ),
        ItemDef(
            id="gold_bar", name="Gold Bar", category=ItemCategory.BAR,
            base_price=78.0, min_price_ratio=0.7, max_price_ratio=1.8,
            stack_size=50,
        ),
    ]

    recipes: list[RecipeDef] = [
        RecipeDef(
            id="smelt_copper_bar",
            machine_type="furnace",
            inputs=[
                RecipeIngredient(item_id="copper_ore", quantity=2),
                RecipeIngredient(item_id="coal", quantity=1),
            ],
            output=RecipeIngredient(item_id="copper_bar", quantity=1),
            process_minutes=90.0,
        ),
        RecipeDef(
            id="smelt_iron_bar",
            machine_type="furnace",
            inputs=[
                RecipeIngredient(item_id="iron_ore", quantity=3),
                RecipeIngredient(item_id="coal", quantity=2),
            ],
            output=RecipeIngredient(item_id="iron_bar", quantity=1),
            process_minutes=120.0,
        ),
        RecipeDef(
            id="smelt_gold_bar",
            machine_type="furnace",
            inputs=[
                RecipeIngredient(item_id="gold_ore", quantity=3),
                RecipeIngredient(item_id="coal", quantity=2),
            ],
            output=RecipeIngredient(item_id="gold_bar", quantity=1),
            process_minutes=180.0,
        ),
    ]

    return GameDatabase(
        version=1,
        items=items,
        recipes=recipes,
        tool_tiers=build_tool_tiers(),
    )


def build_tool_tiers() -> list[ToolTierDef]:
    """Pickaxe upgrade chain: rusty -> copper -> iron -> gold.

    Balance notes (mirrors Godot usage):
      - mining_power: damage per swing vs ore hardness (rusty = 2.0 baseline).
      - stamina_discount: fraction off each ore's stamina_cost.
      - Costs scale so copper is an early goal, gold a mid-game one.
    """
    return [
        ToolTierDef(
            id="rusty_pickaxe", name="Rusty Pickaxe", tier_level=1,
            mining_power=2.0, stamina_discount=0.0,
            upgrade_cost_cash=0.0, required_materials=[],
        ),
        ToolTierDef(
            id="copper_pickaxe", name="Copper Pickaxe", tier_level=2,
            mining_power=3.5, stamina_discount=0.10,
            upgrade_cost_cash=150.0,
            required_materials=[RecipeIngredient(item_id="copper_bar", quantity=3)],
        ),
        ToolTierDef(
            id="iron_pickaxe", name="Iron Pickaxe", tier_level=3,
            mining_power=5.5, stamina_discount=0.22,
            upgrade_cost_cash=450.0,
            required_materials=[
                RecipeIngredient(item_id="iron_bar", quantity=4),
                RecipeIngredient(item_id="coal", quantity=2),
            ],
        ),
        ToolTierDef(
            id="gold_pickaxe", name="Gold Pickaxe", tier_level=4,
            mining_power=8.5, stamina_discount=0.35,
            upgrade_cost_cash=1200.0,
            required_materials=[RecipeIngredient(item_id="gold_bar", quantity=3)],
        ),
    ]
