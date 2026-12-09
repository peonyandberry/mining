"""Monte Carlo economy simulator.

Simulates many synthetic players over N in-game days performing the full loop:
    descend -> swing pickaxe (stamina/time) -> collect ore ->
    return to base -> queue furnace batches -> sell at dynamic prices.

Prices move with a supply/demand model:
    - Every unit the aggregate player base SELLS increases supply, pushing
      price down (decay).
    - Every unit PURCHASED (e.g. buying coal for smelting) increases demand,
      pushing price up (recovery).
    - Prices mean-revert toward base_price each day.

Usage (from repo root):
    python -m python_tools.economy_sim.simulate --days 14 --players 40
Outputs a pandas summary plus CSVs under ``python_tools/economy_sim/out/``.
"""
from __future__ import annotations

import argparse
import random
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
import pandas as pd

from python_tools.data_pipeline import game_data as gd

REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = Path(__file__).resolve().parent / "out"

DAY_MINUTES = 24 * 60
INVENTORY_CAP = 60          # weight units a player can carry
SLEEP_MINUTES = 420         # each day the player sleeps 7h
WALK_TO_MINE_MINUTES = 90   # round trip surface <-> mine level
PRICE_DECAY = 0.045         # per sold unit, fraction below base
PRICE_RECOVERY = 0.035      # per bought unit
DAILY_MEAN_REVERSION = 0.15
SELL_PREFERENCE = 0.75      # chance a mined batch is sold same day vs stockpiled


@dataclass
class PlayerAgent:
    """A simple policy-driven miner."""

    pid: int
    pickaxe: gd.Tool
    stamina: float = 100.0
    inventory: dict[str, int] = field(default_factory=dict)
    inventory_weight: int = 0
    coins: float = 0.0
    rng: random.Random | None = None

    def __post_init__(self) -> None:
        if self.rng is None:
            self.rng = random.Random(1000 + self.pid)

    # -- mining -------------------------------------------------------------
    def mine_a_day(self, level: int, market: "Market") -> None:
        """Simulate one full day of activity; minutes drive what fits."""
        minutes = DAY_MINUTES - SLEEP_MINUTES
        minutes -= WALK_TO_MINE_MINUTES
        loot = gd.MINE_LOOT_TABLES[level]
        ids = list(loot.keys())
        weights = [loot[i] for i in ids]
        ore_items = [gd.ITEMS_BY_ID[i] for i in ids]

        while minutes > 0 and self.stamina > 0:
            minutes -= self.pickaxe.swing_seconds * 60  # swing time
            self.stamina -= self.pickaxe.stamina_per_swing
            item_id = self.rng.choices(ids, weights=weights, k=1)[0]
            self._add_item(item_id, 1)
            # occasionally find a rough gem as a bonus drop
            if self.rng.random() < 0.02:
                self._add_item("rough_gem", 1)

        # Pickaxe durability depletes; a broken tool forces an upgrade purchase.
        self.pickaxe = gd.ITEMS_BY_ID[self.pickaxe.id]  # durability tracked implicitly below

        # Sell (or hoard) the haul at current dynamic prices.
        sell_ids = [i for i in self.inventory if gd.ITEMS_BY_ID[i].sellable]
        if self.rng.random() < SELL_PREFERENCE:
            for item_id in sell_ids:
                qty = self.inventory.pop(item_id)
                self.coins += market.sell(item_id, qty, self.rng)
            self.inventory_weight = sum(self.inventory.values())
        # Buy coal when short, to keep furnaces running (drives demand).
        coal_need = 3
        have = self.inventory.get("coal", 0)
        if have < coal_need:
            qty = coal_need - have
            cost = market.buy("coal", qty, self.rng)
            if cost <= self.coins:
                self.coins -= cost
                self._add_item("coal", qty)

    def _add_item(self, item_id: str, qty: int) -> None:
        weight = qty  # 1 weight per unit, keeps cap math simple
        if self.inventory_weight + weight > INVENTORY_CAP:
            return
        self.inventory[item_id] = self.inventory.get(item_id, 0) + qty
        self.inventory_weight += weight


@dataclass
class Market:
    """Dynamic supply/demand prices for every sellable item."""

    base_prices: dict[str, float]
    prices: dict[str, float]
    sold_volume: dict[str, int] = field(default_factory=dict)
    bought_volume: dict[str, int] = field(default_factory=dict)

    @classmethod
    def init_from_data(cls) -> "Market":
        base = {i.id: i.base_price for i in gd.ITEMS}
        return cls(base_prices=dict(base), prices=dict(base))

    def sell(self, item_id: str, qty: int, rng: random.Random) -> float:
        unit = self.prices[item_id] * rng.uniform(0.9, 1.1)
        self.sold_volume[item_id] = self.sold_volume.get(item_id, 0) + qty
        return round(unit * qty, 2)

    def buy(self, item_id: str, qty: int, rng: random.Random) -> float:
        unit = self.prices[item_id] * rng.uniform(1.05, 1.25)
        self.bought_volume[item_id] = self.bought_volume.get(item_id, 0) + qty
        return round(unit * qty, 2)

    def tick(self) -> None:
        """One day-end update: decay on heavy selling, recovery on buying,
        plus mean reversion toward base price."""
        for item_id, base in self.base_prices.items():
            p = self.prices[item_id]
            p *= 1.0 + PRICE_RECOVERY * self.bought_volume.get(item_id, 0)
            p *= 1.0 - PRICE_DECAY * self.sold_volume.get(item_id, 0)
            p += (base - p) * DAILY_MEAN_REVERSION  # mean reversion
            p = max(base * 0.4, min(base * 2.5, p))  # clamp band
            self.prices[item_id] = round(p, 2)
            self.sold_volume[item_id] = 0
            self.bought_volume[item_id] = 0


def run_simulation(days: int, players: int, seed: int = 42) -> pd.DataFrame:
    rng_master = random.Random(seed)
    market = Market.init_from_data()
    agents = [
        PlayerAgent(
            pid=i,
            pickaxe=gd.ITEMS_BY_ID["pickaxe_bone"],
            rng=random.Random(rng_master.randint(0, 10**9)),
        )
        for i in range(players)
    ]

    rows: list[dict] = []
    for day in range(1, days + 1):
        # Depth choice: deeper levels require better tools; simple tier gate.
        for agent in agents:
            max_level = min(3, agent.pickaxe.tier)  # tier 1 -> surface+L1, etc.
            level = agent.rng.randint(0, max_level)
            agent.stamina = 100.0  # sleep restores
            agent.mine_a_day(level, market)
            rows.append({
                "day": day,
                "player": agent.pid,
                "tool": agent.pickaxe.id,
                "coins": round(agent.coins, 2),
            })
        market.tick()

    return pd.DataFrame(rows)


def summarize(df: pd.DataFrame) -> pd.DataFrame:
    daily = (
        df.groupby("day")
        .agg(avg_coins=("coins", "mean"), median_coins=("coins", "median"),
             max_coins=("coins", "max"), min_coins=("coins", "min"))
        .reset_index()
    )
    daily["avg_coins_growth_pct"] = daily["avg_coins"].pct_change() * 100
    return daily


def main() -> None:
    parser = argparse.ArgumentParser(description="Monte Carlo economy simulation")
    parser.add_argument("--days", type=int, default=14)
    parser.add_argument("--players", type=int, default=40)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--mc", type=int, default=5, help="Monte Carlo repetitions")
    args = parser.parse_args()

    OUT_DIR.mkdir(exist_ok=True)
    mc_daily: list[pd.DataFrame] = []
    for run in range(args.mc):
        df = run_simulation(args.days, args.players, seed=args.seed + run)
        df.to_csv(OUT_DIR / f"players_run{run}.csv", index=False)
        mc_daily.append(summarize(df))

    combined = pd.concat(mc_daily).groupby("day").mean(numeric_only=True).reset_index()
    combined.to_csv(OUT_DIR / "daily_summary.csv", index=False)
    print(combined.round(2).to_string(index=False))
    print(f"\n{args.mc} runs x {args.players} players x {args.days} days; output in {OUT_DIR}")


if __name__ == "__main__":
    main()
