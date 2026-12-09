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
    """Container validating that every recipe input/output refers to a known item."""

    model_config = ConfigDict(extra="forbid")

    version: int = Field(default=1, ge=1)
    items: list[ItemDef]
    recipes: list[RecipeDef] = Field(default_factory=list)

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
        return self

    def item(self, item_id: str) -> ItemDef:
        for item in self.items:
            if item.id == item_id:
                return item
        raise KeyError(item_id)
