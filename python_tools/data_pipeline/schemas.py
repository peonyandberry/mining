"""Pydantic schemas: the strict, validated Single Source of Truth for all
mining-game data. The exporter turns these into JSON for the Godot client;
the economy simulator consumes the same validated objects.
"""
from __future__ import annotations

import re
from enum import Enum

from pydantic import BaseModel, ConfigDict, Field, model_validator

_ID_PATTERN = re.compile(r"^[a-z0-9_]+$")


class ItemCategory(str, Enum):
    ORE = "ore"
    BAR = "bar"
    FUEL = "fuel"
    TOOL = "tool"
    MATERIAL = "material"


class ItemDef(BaseModel):
    """A single item definition. Price bounds are ratios of ``base_price``
    that the dynamic economy clamps to (e.g. 0.6..1.8)."""

    model_config = ConfigDict(extra="forbid")

    id: str = Field(pattern=r"^[a-z0-9_]+$")
    name: str = Field(min_length=1, max_length=64)
    category: ItemCategory
    base_price: float = Field(gt=0)
    min_price_ratio: float = Field(gt=0, default=0.6)
    max_price_ratio: float = Field(gt=1, default=1.8)
    stack_size: int = Field(gt=0, default=50)
    mine_time_minutes: float = Field(ge=0, default=0.0)
    stamina_cost: float = Field(ge=0, default=0.0)
    hardness: float = Field(ge=0, default=0.0)

    @model_validator(mode="after")
    def check_price_bounds(self) -> "ItemDef":
        if self.min_price_ratio >= self.max_price_ratio:
            raise ValueError(
                f"item '{self.id}': min_price_ratio ({self.min_price_ratio}) "
                f"must be < max_price_ratio ({self.max_price_ratio})"
            )
        return self


class RecipeIngredient(BaseModel):
    model_config = ConfigDict(extra="forbid")

    item_id: str = Field(pattern=r"^[a-z0-9_]+$")
    quantity: int = Field(gt=0)


class ToolTierDef(BaseModel):
    """A pickaxe upgrade tier. Progression: each tier points at the next.

    ``mining_power`` scales damage per swing against ore hardness;
    ``stamina_discount`` (0.0..0.35) reduces the ore's stamina_cost;
    upgrading requires ``upgrade_cost_cash`` plus the listed bar materials.
    """

    model_config = ConfigDict(extra="forbid")

    id: str = Field(pattern=r"^[a-z0-9_]+$")
    name: str = Field(min_length=1, max_length=48)
    tier_level: int = Field(ge=1, le=10)
    mining_power: float = Field(gt=0)
    stamina_discount: float = Field(ge=0, le=0.35)
    upgrade_cost_cash: float = Field(ge=0, default=0.0)
    required_materials: list[RecipeIngredient] = Field(default_factory=list)


class RecipeDef(BaseModel):
    """Input -> timed conversion -> output, executed by a machine of
    ``machine_type`` (e.g. furnace)."""

    model_config = ConfigDict(extra="forbid")

    id: str = Field(pattern=r"^[a-z0-9_]+$")
    machine_type: str = Field(min_length=1)
    inputs: list[RecipeIngredient] = Field(min_length=1)
    output: RecipeIngredient
    process_minutes: float = Field(gt=0)

    @model_validator(mode="after")
    def check_reference_ids(self) -> "RecipeDef":
        for ing in self.inputs:
            if not _ID_PATTERN.match(ing.item_id):
                raise ValueError(f"recipe '{self.id}': bad ingredient id '{ing.item_id}'")
        if not _ID_PATTERN.match(self.output.item_id):
            raise ValueError(f"recipe '{self.id}': bad output id '{self.output.item_id}'")
        return self


class GameDatabase(BaseModel):
    """Container validating that every recipe input/output refers to a known item,
    and that tool tiers form a clean 1..N progression chain."""

    model_config = ConfigDict(extra="forbid")

    version: int = Field(default=1, ge=1)
    items: list[ItemDef]
    recipes: list[RecipeDef] = Field(default_factory=list)
    tool_tiers: list[ToolTierDef] = Field(default_factory=list)

    @model_validator(mode="after")
    def check_item_references(self) -> "GameDatabase":
        known_ids = {item.id for item in self.items}
        if len(known_ids) != len(self.items):
            raise ValueError("duplicate item ids in database")
        for recipe in self.recipes:
            for ing in [*recipe.inputs, recipe.output]:
                if ing.item_id not in known_ids:
                    raise ValueError(
                        f"recipe '{recipe.id}': references unknown item '{ing.item_id}'"
                    )
        # Tool tiers: levels must be a dense 1..N chain, ascending order.
        for index, tier in enumerate(self.tool_tiers):
            if tier.tier_level != index + 1:
                raise ValueError(
                    f"tool tier '{tier.id}' has tier_level {tier.tier_level}; "
                    f"expected {index + 1} (dense ascending chain)"
                )
        for tier in self.tool_tiers:
            for ing in tier.required_materials:
                if ing.item_id not in known_ids:
                    raise ValueError(
                        f"tool tier '{tier.id}': references unknown item '{ing.item_id}'"
                    )
        # Each tier must be strictly stronger than the previous one.
        for prev, curr in zip(self.tool_tiers, self.tool_tiers[1:]):
            if curr.mining_power <= prev.mining_power:
                raise ValueError(
                    f"tool tier '{curr.id}' mining_power {curr.mining_power} "
                    f"must exceed tier '{prev.id}' ({prev.mining_power})"
                )
        return self

    def item(self, item_id: str) -> ItemDef:
        for item in self.items:
            if item.id == item_id:
                return item
        raise KeyError(item_id)

    def tool_tier(self, tier_id: str) -> ToolTierDef:
        for tier in self.tool_tiers:
            if tier.id == tier_id:
                return tier
        raise KeyError(tier_id)
