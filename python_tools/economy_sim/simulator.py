"""Agent-based economy simulator.

Simulates a player's daily loop against a validated GameDatabase:
    - mine ores limited by daily minutes and stamina (random yields),
    - smelt bars limited by furnace count and processing minutes,
    - sell surplus inventory at dynamic prices.

Price model per item per day:
    - each unit SOLD applies supply pressure: price ×= (1 - supply_elasticity × units)
    - daily recovery toward base_price: price += (base - price) × daily_recovery_rate
    - clamped to [base×min_price_ratio, base×max_price_ratio]

All randomness flows through one ``numpy.random.default_rng(seed)``.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from python_tools.data_pipeline.schemas import GameDatabase, ItemCategory


@dataclass
class SimConfig:
    days: int = 14
    daily_minutes_budget: float = 480.0   # waking, mining-eligible minutes
    daily_stamina: float = 100.0          # restored each morning
    furnace_count: int = 2                # parallel smelting batches per day
    supply_elasticity: float = 0.015      # price drop per sold unit (fraction)
    daily_recovery_rate: float = 0.15     # mean reversion toward base per day
    seed: int = 42


@dataclass
class _PlayerState:
    cash: float = 0.0
    inventory: dict[str, int] = field(default_factory=dict)


def _mine_for_day(
    db: GameDatabase,
    rng: np.random.Generator,
    minutes_left: float,
    stamina_left: float,
    inventory: dict[str, int],
) -> None:
    """Add randomly-yielded mineable items (ores + coal fuel) to inventory
    while budget lasts. Yield weights scale inversely with hardness:
    copper is common, gold rare."""
    mineables = [
        item for item in db.items
        if item.category in (ItemCategory.ORE, ItemCategory.FUEL)
        and item.mine_time_minutes > 0.0
    ]
    if not mineables:
        return
    weights = np.array([1.0 / max(0.01, o.hardness) for o in mineables])
    weights = weights / weights.sum()

    while True:
        choice = rng.choice(len(mineables), p=weights)
        ore = mineables[int(choice)]
        # Random deposit richness: 1-3 units per find, richer finds rarer.
        qty = int(rng.integers(1, 4))
        needed_minutes = ore.mine_time_minutes * qty
        needed_stamina = ore.stamina_cost * qty
        if needed_minutes > minutes_left or needed_stamina > stamina_left:
            # Try one unit before giving up.
            if ore.mine_time_minutes <= minutes_left and ore.stamina_cost <= stamina_left:
                qty = 1
                inventory[ore.id] = inventory.get(ore.id, 0) + 1
                minutes_left -= ore.mine_time_minutes
                stamina_left -= ore.stamina_cost
            break
        inventory[ore.id] = inventory.get(ore.id, 0) + qty
        minutes_left -= needed_minutes
        stamina_left -= needed_stamina


def _max_batches(db: GameDatabase, recipe_id: str, inventory: dict[str, int]) -> int:
    recipe = next(r for r in db.recipes if r.id == recipe_id)
    possible = [
        inventory.get(ing.item_id, 0) // ing.quantity
        for ing in recipe.inputs
    ]
    return min(possible) if possible else 0


def _consume(db: GameDatabase, recipe_id: str, batches: int, inventory: dict[str, int]) -> None:
    recipe = next(r for r in db.recipes if r.id == recipe_id)
    for ing in recipe.inputs:
        inventory[ing.item_id] = inventory.get(ing.item_id, 0) - ing.quantity * batches
        if inventory[ing.item_id] == 0:
            del inventory[ing.item_id]
    inventory[recipe.output.item_id] = inventory.get(recipe.output.item_id, 0) + recipe.output.quantity * batches


def _process_furnaces(
    db: GameDatabase,
    inventory: dict[str, int],
    furnace_count: int,
) -> None:
    """Run smelting batches, preferring the most valuable output first.

    ``furnace_count`` parallel batches per day; each batch consumes one
    recipe's inputs and yields its output same-day (processing minutes fit
    inside the daily loop when the player is at base).
    """
    smelts = sorted(
        db.recipes,
        key=lambda r: -db.item(r.output.item_id).base_price,
    )
    for _batch_slot in range(furnace_count):
        for recipe in smelts:
            if _max_batches(db, recipe.id, inventory) >= 1:
                _consume(db, recipe.id, 1, inventory)
                break


def _sell_all(db: GameDatabase, inventory: dict[str, int], prices: dict[str, float]) -> float:
    """Sell everything sellable at current dynamic prices; apply supply pressure."""
    proceeds = 0.0
    for item_id in sorted(inventory.keys()):
        qty = inventory.get(item_id, 0)
        if qty <= 0 or item_id not in prices:
            continue
        proceeds += prices[item_id] * qty
        # Supply pressure: price drops per sold unit this day.
        apply_sales_pressure(db, prices, item_id, qty, SimConfig.supply_elasticity)
    inventory.clear()
    return proceeds


def apply_sales_pressure(
    db: GameDatabase,
    prices: dict[str, float],
    item_id: str,
    qty: int,
    supply_elasticity: float,
) -> None:
    """Push ``item_id``'s price down by ``qty`` sold units, clamped to the
    item's ``min_price_ratio`` floor."""
    base = db.item(item_id).base_price
    floor = base * db.item(item_id).min_price_ratio
    prices[item_id] = float(max(floor, prices[item_id] * (1.0 - supply_elasticity * qty)))


def _recover_prices(db: GameDatabase, prices: dict[str, float], cfg: SimConfig) -> None:
    """Daily mean reversion toward base, clamped to per-item ratio bounds."""
    for item in db.items:
        base = item.base_price
        floor = base * item.min_price_ratio
        ceil = base * item.max_price_ratio
        p = prices.get(item.id, base)
        p += (base - p) * cfg.daily_recovery_rate
        prices[item.id] = float(np.clip(p, floor, ceil))


def simulate_single_run(db: GameDatabase, cfg: SimConfig) -> pd.DataFrame:
    """Simulate one economy run; returns one row per day with cash, sales,
    bar output and the day's gold bar price."""
    rng = np.random.default_rng(cfg.seed)
    state = _PlayerState()
    prices = {item.id: item.base_price for item in db.items}

    rows: list[dict] = []
    for day in range(1, cfg.days + 1):
        start_cash = state.cash

        minutes = cfg.daily_minutes_budget
        stamina = cfg.daily_stamina
        _mine_for_day(db, rng, minutes, stamina, state.inventory)
        _process_furnaces(db, state.inventory, cfg.furnace_count)
        proceeds = _sell_all(db, state.inventory, prices)
        state.cash += proceeds
        _recover_prices(db, prices, cfg)

        rows.append({
            "day": day,
            "cash": round(state.cash, 2),
            "revenue": round(state.cash - start_cash, 2),
            "gold_bar_price": round(prices["gold_bar"], 2),
        })

    return pd.DataFrame(rows)


def run_monte_carlo(db: GameDatabase, cfg: SimConfig, runs: int = 25) -> pd.DataFrame:
    """Run ``runs`` independent simulations (varied seeds) and summarize
    outcome distribution per run."""
    summaries: list[dict] = []
    for run in range(runs):
        cfg_i = SimConfig(**{**cfg.__dict__, "seed": cfg.seed + run})
        df = simulate_single_run(db, cfg_i)
        summaries.append({
            "run": run,
            "final_cash": round(float(df["cash"].iloc[-1]), 2),
            "avg_daily_revenue": round(float(df["revenue"].mean()), 2),
            "min_gold_bar_price": round(float(df["gold_bar_price"].min()), 2),
            "max_gold_bar_price": round(float(df["gold_bar_price"].max()), 2),
        })
    return pd.DataFrame(summaries)
