"""Single Source of Truth (SSOT) for all game data.

Every ore, mineral, refining recipe, tool tier and market item in the game is
defined here as a strict pydantic model. The Godot client never invents game
data: it only consumes the JSON exported from these models by
``python_tools/data_pipeline/export.py``.

Run ``python -m python_tools.data_pipeline.export`` from the repo root to
regenerate ``godot_project/data/items_db.json`` and ``recipes_db.json``.
"""
from __future__ import annotations

from enum import Enum

from pydantic import BaseModel, Field, model_validator

# ---------------------------------------------------------------------------
# Enums
# ---------------------------------------------------------------------------


class ItemCategory(str, Enum):
    ORE = "ore"          # raw output of mining rocks
    MINERAL = "mineral"  # refined / processed goods
    TOOL = "tool"        # pickaxes etc, have durability
    MISC = "misc"        # sellable junk, gems, supplies


class Rarity(str, Enum):
    COMMON = "common"
    UNCOMMON = "uncommon"
    RARE = "rare"
    EPIC = "epic"
    LEGENDARY = "legendary"


class MineLevel(int, Enum):
    """Mine depth tiers. Higher levels = harder rocks, richer ore."""

    SURFACE = 0
    LEVEL_1 = 1
    LEVEL_2 = 2
    LEVEL_3 = 3


# ---------------------------------------------------------------------------
# Item models
# ---------------------------------------------------------------------------


class Item(BaseModel):
    """Base item definition shared by everything sellable/usable."""

    id: str = Field(pattern=r"^[a-z][a-z0-9_]+$", description="snake_case stable id")
    name: str = Field(min_length=1, max_length=48)
    category: ItemCategory
    rarity: Rarity = Rarity.COMMON
    base_price: float = Field(gt=0, description="Average market price in coins")
    sellable: bool = True
    description: str = ""


class Ore(Item):
    """Raw ore dropped by a rock node of a given mine level."""

    mine_level: MineLevel
    hardness_contribution: float = Field(
        ge=0, description="Adds to the rock's durability when this ore is inside"
    )
    drop_weight: float = Field(gt=0, description="Relative weight in the level's loot table")


class Mineral(Item):
    """Refined output of a furnace/processor recipe."""


class Tool(Item):
    """Player tool with durability. Tools are sellable at reduced value."""

    tier: int = Field(ge=1, le=10)
    power: float = Field(gt=0, description="Damage per hit against rock durability")
    max_durability: int = Field(gt=0)
    stamina_per_swing: float = Field(gt=0)
    swing_seconds: float = Field(gt=0, le=5, description="Cooldown between swings")


class MiscItem(Item):
    """Gems, supplies, anything not covered above."""


# ---------------------------------------------------------------------------
# Recipe model
# ---------------------------------------------------------------------------


class RefineryKind(str, Enum):
    FURNACE = "furnace"
    CRUSHER = "crusher"
    WORKBENCH = "workbench"


class Recipe(BaseModel):
    """Input -> timed conversion -> output, executed by a ProcessorComponent."""

    id: str = Field(pattern=r"^[a-z][a-z0-9_]+$")
    name: str
    refinery: RefineryKind
    inputs: dict[str, int] = Field(min_length=1)
    output: str
    output_qty: int = Field(gt=0)
    process_seconds: float = Field(gt=0, description="In-game seconds for one batch")

    @model_validator(mode="after")
    def check_ids_exist(self) -> "Recipe":
        known = ITEMS_BY_ID
        for inp in self.inputs:
            if inp not in known:
                raise ValueError(f"recipe '{self.id}': unknown input item '{inp}'")
        if self.output not in known:
            raise ValueError(f"recipe '{self.id}': unknown output item '{self.output}'")
        return self


# ---------------------------------------------------------------------------
# The database itself (SSOT). Keep entries alphabetical by id.
# ---------------------------------------------------------------------------

_ORES: list[Ore] = [
    Ore(id="copper_ore", name="Copper Ore", category=ItemCategory.ORE, rarity=Rarity.COMMON,
        base_price=6.0, mine_level=MineLevel.SURFACE, hardness_contribution=1.0, drop_weight=50),
    Ore(id="tin_ore", name="Tin Ore", category=ItemCategory.ORE, rarity=Rarity.COMMON,
        base_price=5.0, mine_level=MineLevel.SURFACE, hardness_contribution=0.8, drop_weight=35),
    Ore(id="iron_ore", name="Iron Ore", category=ItemCategory.ORE, rarity=Rarity.COMMON,
        base_price=10.0, mine_level=MineLevel.LEVEL_1, hardness_contribution=1.6, drop_weight=45),
    Ore(id="coal", name="Coal", category=ItemCategory.ORE, rarity=Rarity.COMMON,
        base_price=8.0, mine_level=MineLevel.LEVEL_1, hardness_contribution=1.0, drop_weight=40),
    Ore(id="silver_ore", name="Silver Ore", category=ItemCategory.ORE, rarity=Rarity.UNCOMMON,
        base_price=22.0, mine_level=MineLevel.LEVEL_2, hardness_contribution=2.2, drop_weight=30),
    Ore(id="gold_ore", name="Gold Ore", category=ItemCategory.ORE, rarity=Rarity.UNCOMMON,
        base_price=34.0, mine_level=MineLevel.LEVEL_2, hardness_contribution=2.6, drop_weight=20),
    Ore(id="mystal_ore", name="Mystal Ore", category=ItemCategory.ORE, rarity=Rarity.RARE,
        base_price=75.0, mine_level=MineLevel.LEVEL_3, hardness_contribution=3.8, drop_weight=18),
    Ore(id="void_shard", name="Void Shard", category=ItemCategory.ORE, rarity=Rarity.EPIC,
        base_price=180.0, mine_level=MineLevel.LEVEL_3, hardness_contribution=5.0, drop_weight=6),
]

_MINERALS: list[Mineral] = [
    Mineral(id="copper_bar", name="Copper Bar", category=ItemCategory.MINERAL, base_price=16.0),
    Mineral(id="bronze_bar", name="Bronze Bar", category=ItemCategory.MINERAL, rarity=Rarity.UNCOMMON, base_price=20.0),
    Mineral(id="iron_bar", name="Iron Bar", category=ItemCategory.MINERAL, rarity=Rarity.UNCOMMON, base_price=27.0),
    Mineral(id="steel_bar", name="Steel Bar", category=ItemCategory.MINERAL, rarity=Rarity.RARE, base_price=44.0),
    Mineral(id="silver_bar", name="Silver Bar", category=ItemCategory.MINERAL, rarity=Rarity.RARE, base_price=58.0),
    Mineral(id="gold_bar", name="Gold Bar", category=ItemCategory.MINERAL, rarity=Rarity.EPIC, base_price=92.0),
    Mineral(id="mystal_ingot", name="Mystal Ingot", category=ItemCategory.MINERAL, rarity=Rarity.EPIC, base_price=205.0),
    Mineral(id="crushed_gravel", name="Crushed Gravel", category=ItemCategory.MINERAL, base_price=3.0),
    Mineral(id="polished_gem", name="Polished Gem", category=ItemCategory.MINERAL, rarity=Rarity.RARE, base_price=120.0),
]

_TOOLS: list[Tool] = [
    Tool(id="pickaxe_bone", name="Bone Pickaxe", category=ItemCategory.TOOL, base_price=40.0,
         tier=1, power=2.0, max_durability=120, stamina_per_swing=4.0, swing_seconds=1.0),
    Tool(id="pickaxe_copper", name="Copper Pickaxe", category=ItemCategory.TOOL, base_price=110.0,
         tier=2, power=3.5, max_durability=220, stamina_per_swing=3.5, swing_seconds=0.9),
    Tool(id="pickaxe_iron", name="Iron Pickaxe", category=ItemCategory.TOOL, rarity=Rarity.UNCOMMON,
         base_price=260.0, tier=3, power=5.5, max_durability=380, stamina_per_swing=3.0, swing_seconds=0.8),
    Tool(id="pickaxe_steel", name="Steel Pickaxe", category=ItemCategory.TOOL, rarity=Rarity.RARE,
         base_price=520.0, tier=4, power=8.0, max_durability=600, stamina_per_swing=2.6, swing_seconds=0.7),
    Tool(id="pickaxe_mystal", name="Mystal Pickaxe", category=ItemCategory.TOOL, rarity=Rarity.EPIC,
         base_price=1400.0, tier=5, power=13.0, max_durability=1000, stamina_per_swing=2.2, swing_seconds=0.6),
]

_MISC: list[MiscItem] = [
    MiscItem(id="rough_gem", name="Rough Gem", category=ItemCategory.MISC, rarity=Rarity.UNCOMMON, base_price=48.0),
    MiscItem(id="fossil", name="Fossil", category=ItemCategory.MISC, rarity=Rarity.UNCOMMON, base_price=35.0),
]

# Lookup tables used by validators and the exporter.
# These must exist before _RECIPES because Recipe's validator resolves item ids.
ITEMS: list[Item] = _ORES + _MINERALS + _TOOLS + _MISC
ITEMS_BY_ID: dict[str, Item] = {item.id: item for item in ITEMS}

_RECIPES: list[Recipe] = [
    Recipe(id="smelt_copper", name="Smelt Copper Bar", refinery=RefineryKind.FURNACE,
           inputs={"copper_ore": 2, "coal": 1}, output="copper_bar", output_qty=1, process_seconds=40),
    Recipe(id="smelt_bronze", name="Smelt Bronze Bar", refinery=RefineryKind.FURNACE,
           inputs={"copper_ore": 2, "tin_ore": 1, "coal": 1}, output="bronze_bar", output_qty=2, process_seconds=55),
    Recipe(id="smelt_iron", name="Smelt Iron Bar", refinery=RefineryKind.FURNACE,
           inputs={"iron_ore": 3, "coal": 1}, output="iron_bar", output_qty=1, process_seconds=60),
    Recipe(id="smelt_steel", name="Smelt Steel Bar", refinery=RefineryKind.FURNACE,
           inputs={"iron_bar": 2, "coal": 2}, output="steel_bar", output_qty=1, process_seconds=90),
    Recipe(id="smelt_silver", name="Smelt Silver Bar", refinery=RefineryKind.FURNACE,
           inputs={"silver_ore": 3, "coal": 1}, output="silver_bar", output_qty=1, process_seconds=80),
    Recipe(id="smelt_gold", name="Smelt Gold Bar", refinery=RefineryKind.FURNACE,
           inputs={"gold_ore": 3, "coal": 2}, output="gold_bar", output_qty=1, process_seconds=110),
    Recipe(id="smelt_mystal", name="Smelt Mystal Ingot", refinery=RefineryKind.FURNACE,
           inputs={"mystal_ore": 4, "coal": 3}, output="mystal_ingot", output_qty=1, process_seconds=150),
    Recipe(id="crush_gravel", name="Crush Rock Waste", refinery=RefineryKind.CRUSHER,
           inputs={"copper_ore": 1, "tin_ore": 1}, output="crushed_gravel", output_qty=3, process_seconds=25),
    Recipe(id="polish_gem", name="Polish Rough Gem", refinery=RefineryKind.WORKBENCH,
           inputs={"rough_gem": 1}, output="polished_gem", output_qty=1, process_seconds=70),
]

RECIPES_BY_ID: dict[str, Recipe] = {recipe.id: recipe for recipe in _RECIPES}
# Tool tiers craftable at the workbench (tier -> recipe inputs -> tool id).
TOOL_RECIPES: dict[str, dict[str, int]] = {
    "pickaxe_copper": {"copper_bar": 3, "tin_ore": 2},
    "pickaxe_iron": {"iron_bar": 4, "coal": 2},
    "pickaxe_steel": {"steel_bar": 4, "silver_ore": 2},
    "pickaxe_mystal": {"mystal_ingot": 3, "void_shard": 1},
}

# Mine level loot tables: item id -> weight (ores only, referenced by drop_weight).
MINE_LOOT_TABLES: dict[int, dict[str, float]] = {
    MineLevel.SURFACE: {o.id: o.drop_weight for o in _ORES if o.mine_level == MineLevel.SURFACE},
    MineLevel.LEVEL_1: {o.id: o.drop_weight for o in _ORES if o.mine_level == MineLevel.LEVEL_1},
    MineLevel.LEVEL_2: {o.id: o.drop_weight for o in _ORES if o.mine_level == MineLevel.LEVEL_2},
    MineLevel.LEVEL_3: {o.id: o.drop_weight for o in _ORES if o.mine_level == MineLevel.LEVEL_3},
}
