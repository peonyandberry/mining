"""Tests for the Monte Carlo economy simulator."""
from __future__ import annotations

import random

import pandas as pd

from python_tools.data_pipeline import game_data as gd
from python_tools.economy_sim.simulate import Market, PlayerAgent, run_simulation, summarize


class TestMarket:
    def test_init_prices_equal_base(self):
        market = Market.init_from_data()
        assert market.prices == market.base_prices

    def test_selling_pulls_price_down(self):
        market = Market.init_from_data()
        before = market.prices["copper_ore"]
        for _ in range(50):
            market.sell("copper_ore", 10, random.Random(1))
        market.tick()
        assert market.prices["copper_ore"] < before

    def test_buying_pulls_price_up(self):
        market = Market.init_from_data()
        before = market.prices["coal"]
        for _ in range(20):
            market.buy("coal", 5, random.Random(1))
        market.tick()
        assert market.prices["coal"] > before

    def test_prices_stay_in_clamp_band(self):
        market = Market.init_from_data()
        # hammer the market hard
        for _ in range(200):
            market.sell("void_shard", 5, random.Random(2))
            market.buy("coal", 5, random.Random(3))
        market.tick()
        for item_id, price in market.prices.items():
            base = market.base_prices[item_id]
            assert base * 0.4 <= price <= base * 2.5


class TestPlayerAgent:
    def test_inventory_respects_cap(self):
        agent = PlayerAgent(pid=0, pickaxe=gd.ITEMS_BY_ID["pickaxe_bone"], rng=random.Random(0))
        for _ in range(100):
            agent._add_item("copper_ore", 1)
        assert agent.inventory_weight <= 60

    def test_day_of_mining_earns_coins(self):
        market = Market.init_from_data()
        agent = PlayerAgent(pid=1, pickaxe=gd.ITEMS_BY_ID["pickaxe_bone"], rng=random.Random(7))
        agent.mine_a_day(0, market)
        assert agent.coins > 0


class TestSimulation:
    def test_runs_and_produces_frame(self):
        df = run_simulation(days=5, players=6, seed=1)
        assert isinstance(df, pd.DataFrame)
        assert len(df) == 5 * 6
        assert set(df.columns) == {"day", "player", "tool", "coins"}

    def test_coins_grow_over_days(self):
        df = run_simulation(days=8, players=10, seed=3)
        summary = summarize(df)
        # economy should be net positive over a week for the synthetic player base
        assert summary["avg_coins"].iloc[-1] > summary["avg_coins"].iloc[0]

    def test_deterministic_with_seed(self):
        a = run_simulation(days=3, players=4, seed=9)["coins"].tolist()
        b = run_simulation(days=3, players=4, seed=9)["coins"].tolist()
        assert a == b
