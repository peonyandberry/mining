"""Agent-based economy simulator with tool-tier progression and mine depth.

Simulates a player's daily loop against a validated GameDatabase:
    - mine ores limited by daily minutes and stamina (random yields),
      weighted by the active mine floor (deeper floors = richer, harder rock),
    - smelt bars limited by furnace count and processing minutes,
    - auto-upgrade the pickaxe when cash + reserved bars allow,
    - sell surplus inventory at dynamic prices.

Price model per item per day:
    - each unit SOLD applies supply pressure: price ×= (1 - supply_elasticity × units)
    - daily recovery toward base_price: price += (base - price) × daily_recovery_rate
    - clamped to [base×min_price_ratio, base×max_price_ratio]

All randomness flows through one ``numpy.random.default_rng(seed)``.
"""
from __future__ import annotations

from dataclasses import dataclass
import math

import numpy as np
import pandas as pd

from python_tools.data_pipeline.schemas import GameDatabase


@dataclass
class SimConfig:
    days: int = 30
    daily_minutes_budget: int = 720      # 12 jam aktif sehari dalam minit game
    daily_stamina: float = 100.0
    furnace_count: int = 2
    supply_elasticity: float = 0.015     # Kadar penurunan harga bila jualan banyak
    daily_recovery_rate: float = 0.25    # Pemulihan harga ke arah harga asas setiap hari
    max_mine_floor: int = 3              # Bilangan tingkat lombong (1 = cetek, 3 = paling dalam)
    auto_upgrade_tools: bool = True      # Naik taraf beliung bila tunai + bar mencukupi
    reserve_bars_for_upgrade: int = 2    # Simpan sekurang-kurangnya N bar setiap jenis untuk beliung
    seed: int = 42


@dataclass(frozen=True)
class FloorProfile:
    floor: int
    required_tier_level: int
    hardness_multiplier: float
    weights: dict[str, float]


def _clamp_price(base_price: float, price: float, min_ratio: float, max_ratio: float) -> float:
    low = base_price * min_ratio
    high = base_price * max_ratio
    return float(np.clip(price, low, high))


def _get_sorted_tool_tiers(db: GameDatabase) -> list:
    raw_tiers = getattr(db, "tool_tiers", None) or {}
    if isinstance(raw_tiers, dict):
        tiers = list(raw_tiers.values())
    else:
        tiers = list(raw_tiers)
    tiers.sort(key=lambda t: getattr(t, "tier_level", 1))
    return tiers


def _build_floor_profiles(db: GameDatabase, max_floor: int) -> list[FloorProfile]:
    """Bina profil tingkat lombong: tingkat lebih dalam membuka bijih bernilai tinggi & batu lebih keras."""
    available_ores = [
        item.id for item in db.items
        if item.category.value in ("ore", "fuel") and item.mine_time_minutes > 0
    ]
    if not available_ores:
        available_ores = [item.id for item in db.items]

    profiles: list[FloorProfile] = []
    for floor in range(1, max(1, max_floor) + 1):
        required_tier = 1 if floor == 1 else (2 if floor == 2 else 3)
        hardness_mult = 1.0 + (floor - 1) * 0.35

        raw_weights: dict[str, float] = {}
        for item_id in available_ores:
            base_val = max(db.item(item_id).base_price, 1.0)
            if floor == 1:
                # Tingkat 1: dominan arang & kuprum, sedikit besi
                w = 1.0 / (math.sqrt(base_val) * 0.25 + 0.4)
            elif floor == 2:
                # Tingkat 2: seimbang antara kuprum, besi, dan emas awal
                w = 1.0 / abs(math.log1p(base_val) - 3.6 + 0.6)
            else:
                # Tingkat 3+: bijoh bernilai tinggi (emas/besi) lebih kerap muncul
                w = math.sqrt(base_val)
            raw_weights[item_id] = max(0.05, float(w))

        total_w = sum(raw_weights.values())
        norm_weights = {k: v / total_w for k, v in raw_weights.items()}
        profiles.append(
            FloorProfile(
                floor=floor,
                required_tier_level=required_tier,
                hardness_multiplier=hardness_mult,
                weights=norm_weights,
            )
        )
    return profiles


def prio_is_upgrade(recipe, next_tier_materials: dict[str, int]) -> bool:
    """Resipi ini keutamaan naik taraf jika outputnya ialah bahan naik taraf."""
    return next_tier_materials.get(recipe.output.item_id, 0) > 0


def _select_active_floor(profiles: list[FloorProfile], current_tier_level: int) -> FloorProfile:
    unlocked = [p for p in profiles if p.required_tier_level <= current_tier_level]
    return unlocked[-1] if unlocked else profiles[0]


def _try_upgrade_tool(
    tiers: list,
    current_idx: int,
    cash: float,
    inventory: dict[str, int],
    reserve_bars: int,
) -> tuple[int, float, bool]:
    """Cuba naik taraf ke beliung seterusnya jika kos tunai dan bahan mencukupi."""
    if current_idx + 1 >= len(tiers):
        return current_idx, cash, False

    next_tier = tiers[current_idx + 1]
    cost_cash = float(getattr(next_tier, "upgrade_cost_cash", 0.0))
    required_mats = {
        ing.item_id: ing.quantity for ing in getattr(next_tier, "required_materials", []) or []
    }

    if cash < cost_cash:
        return current_idx, cash, False

    for mat_id, req_qty in required_mats.items():
        available_for_upgrade = max(0, inventory.get(mat_id, 0) - reserve_bars)
        if available_for_upgrade < int(req_qty):
            return current_idx, cash, False

    for mat_id, req_qty in required_mats.items():
        inventory[mat_id] = inventory.get(mat_id, 0) - int(req_qty)

    return current_idx + 1, cash - cost_cash, True


def simulate_single_run(db: GameDatabase, cfg: SimConfig) -> pd.DataFrame:
    rng = np.random.default_rng(cfg.seed)

    prices: dict[str, float] = {
        item.id: item.base_price for item in db.items
    }
    cash = 100.0
    banked_bars: dict[str, int] = {
        item.id: 0 for item in db.items if item.category.value == "bar"
    }

    tiers = _get_sorted_tool_tiers(db)
    tier_idx = 0
    floor_profiles = _build_floor_profiles(db, cfg.max_mine_floor)

    records: list[dict] = []

    for day in range(1, cfg.days + 1):
        minutes_left = cfg.daily_minutes_budget
        stamina_left = cfg.daily_stamina
        inventory: dict[str, int] = {item.id: 0 for item in db.items}
        for bar_id, b_qty in banked_bars.items():
            inventory[bar_id] = b_qty

        current_tier = tiers[tier_idx] if tiers else None
        tier_id = getattr(current_tier, "id", "rusty_pickaxe") if current_tier else "rusty_pickaxe"
        tier_level = int(getattr(current_tier, "tier_level", 1)) if current_tier else 1
        mining_power = float(getattr(current_tier, "mining_power", 2.0)) if current_tier else 2.0
        stamina_discount = float(np.clip(getattr(current_tier, "stamina_discount", 0.0), 0.0, 0.85)) if current_tier else 0.0

        active_floor = _select_active_floor(floor_profiles, tier_level)
        # Bahan beliung seterusnya dikira awal untuk lombong bersasar (lihat Fasa 1).
        next_tier = tiers[tier_idx + 1] if (cfg.auto_upgrade_tools and tier_idx + 1 < len(tiers)) else None
        next_tier_materials: dict[str, int] = {}
        if next_tier is not None:
            for mat in getattr(next_tier, "required_materials", None) or []:
                m_id = getattr(mat, "item_id", None) or (mat.get("item_id") if isinstance(mat, dict) else None)
                m_qty = getattr(mat, "quantity", None) or (mat.get("quantity") if isinstance(mat, dict) else 0)
                if m_id:
                    next_tier_materials[str(m_id)] = int(m_qty)
        # Lombong bersasar: tiup berat coal jika beliung seterusnya perlukan coal
        # (lombong tingkat 2 mempunyai berat coal rendah, menyebabkan kebuluran coal).
        effective_weights = dict(active_floor.weights)
        coal_need = next_tier_materials.get("coal", 0)
        if coal_need > 0 and "coal" in effective_weights:
            effective_weights["coal"] = effective_weights["coal"] * (2.0 + coal_need)
        total_eff = sum(effective_weights.values())
        ore_ids = list(effective_weights.keys())
        ore_probs = [effective_weights[oid] / total_eff for oid in ore_ids]

        # Fasa 1: Melombong bijih mengikut tingkat lombong aktif, kuasa beliung, dan diskaun stamina
        while minutes_left > 0 and stamina_left > 0 and ore_ids:
            chosen_id = str(rng.choice(ore_ids, p=ore_probs))
            ore = db.item(chosen_id)

            effective_hardness = ore.hardness * active_floor.hardness_multiplier
            swings_needed = max(1, math.ceil(effective_hardness / max(mining_power, 0.5)))

            # Kuasa beliung lebih tinggi mempercepatkan pecahan batu (minimum 40% masa asal)
            speed_factor = max(0.4, 1.0 - (mining_power - 2.0) * 0.06)
            total_mine_minutes = max(5, int(round(ore.mine_time_minutes * swings_needed * 0.45 * speed_factor)))
            total_stamina_cost = ore.stamina_cost * swings_needed * 0.45 * (1.0 - stamina_discount)

            if minutes_left < total_mine_minutes or stamina_left < total_stamina_cost:
                # Cuba cari bijih yang lebih ringan jika bijih terpilih melebihi baki masa/stamina
                affordable_ores = [
                    db.item(oid) for oid in ore_ids
                    if minutes_left >= max(5, int(round(db.item(oid).mine_time_minutes * 0.45 * speed_factor)))
                    and stamina_left >= db.item(oid).stamina_cost * 0.45 * (1.0 - stamina_discount)
                ]
                if not affordable_ores:
                    break
                ore = min(affordable_ores, key=lambda x: x.stamina_cost)
                total_mine_minutes = max(5, int(round(ore.mine_time_minutes * 0.45 * speed_factor)))
                total_stamina_cost = ore.stamina_cost * 0.45 * (1.0 - stamina_discount)

            minutes_left -= total_mine_minutes
            stamina_left = max(0.0, stamina_left - total_stamina_cost)

            bonus_roll = rng.random()
            if mining_power >= 6.0 and bonus_roll < 0.35:
                yield_qty = 2
            elif bonus_roll < 0.15 + (tier_level - 1) * 0.05:
                yield_qty = 2
            else:
                yield_qty = 1

            inventory[ore.id] += yield_qty

        # Fasa 2: Peleburan bijih kepada jongkong (utamakan bar untuk beliung seterusnya)
        furnace_minutes_pool = cfg.daily_minutes_budget * cfg.furnace_count
        smelt_order = sorted(
            db.recipes,
            key=lambda r: (
                1 if next_tier_materials.get(r.output.item_id, 0) > 0 else 0,
                db.item(r.output.item_id).base_price,
            ),
            reverse=True,
        )

        for recipe in smelt_order:
            # Cap bar jongkong bahan naik taraf pada jumlah diperlukan + rizik
            # supaya coal tidak habis dibakar untuk bar berlebihan.
            upgrade_target = next_tier_materials.get(recipe.output.item_id, 0)
            upgrade_cap = (
                upgrade_target + cfg.reserve_bars_for_upgrade
                if upgrade_target > 0
                else None
            )
            while furnace_minutes_pool >= recipe.process_minutes:
                can_craft = all(
                    inventory[ing.item_id] >= ing.quantity for ing in recipe.inputs
                )
                if not can_craft:
                    break
                if upgrade_cap is not None and inventory[recipe.output.item_id] >= upgrade_cap:
                    break
                # Lindungi coal untuk naik taraf: resipi bukan keutamaan berhenti
                # jika coal yang ada diperlukan untuk bahan naik taraf seterusnya.
                needs_coal = any(ing.item_id == "coal" for ing in recipe.inputs)
                if needs_coal and inventory.get("coal", 0) <= next_tier_materials.get("coal", 0):
                    # Berhenti jika coal tinggal hanya untuk rizik naik taraf -
                    # termasuk resipi keutamaan (jangan makan rizik sendiri).
                    break
                for ing in recipe.inputs:
                    inventory[ing.item_id] -= ing.quantity
                inventory[recipe.output.item_id] += recipe.output.quantity
                furnace_minutes_pool -= recipe.process_minutes

        # Fasa 3: Naik taraf beliung jika diaktifkan
        upgraded_today = False
        if cfg.auto_upgrade_tools and tiers:
            new_idx, cash, upgraded_today = _try_upgrade_tool(
                tiers=tiers,
                current_idx=tier_idx,
                cash=cash,
                inventory=inventory,
                reserve_bars=cfg.reserve_bars_for_upgrade,
            )
            if upgraded_today:
                tier_idx = new_idx

        # Fasa 4: Jual lebihan bar & bijih di pasaran (simpan sedikit bar untuk naik taraf esok)
        # Simpan bahan untuk naik taraf seterusnya: coal diperlukan oleh kebanyakan resipi jongkong.
        coal_keep = 4 + (next_tier_materials.get("coal", 0) if next_tier is not None else 0)
        daily_revenue = 0.0
        for item_id, qty in inventory.items():
            if qty <= 0:
                continue
            item_def = db.item(item_id)
            sell_qty = qty
            if item_id == "coal":
                sell_qty = max(0, qty - coal_keep)
            elif item_def.category.value == "bar":
                sell_qty = max(0, qty - cfg.reserve_bars_for_upgrade)

            if sell_qty <= 0:
                continue

            revenue = sell_qty * prices[item_id]
            cash += revenue
            daily_revenue += revenue
            inventory[item_id] -= sell_qty

            drop_factor = 1.0 - min(0.45, sell_qty * cfg.supply_elasticity)
            prices[item_id] = _clamp_price(
                item_def.base_price,
                prices[item_id] * drop_factor,
                item_def.min_price_ratio,
                item_def.max_price_ratio,
            )

        # Simpan baki bar ke hari berikutnya
        for bar_id in banked_bars:
            banked_bars[bar_id] = inventory.get(bar_id, 0)

        records.append(
            {
                "day": day,
                "tool_tier": tier_id,
                "tier_level": tier_level,
                "mine_floor": active_floor.floor,
                "upgraded_today": int(upgraded_today),
                "daily_revenue": round(daily_revenue, 2),
                "cash_end": round(cash, 2),
                "stamina_remaining": round(stamina_left, 2),
                "copper_bar_price": round(prices.get("copper_bar", 0.0), 2),
                "iron_bar_price": round(prices.get("iron_bar", 0.0), 2),
                "gold_bar_price": round(prices.get("gold_bar", 0.0), 2),
            }
        )

        # Pemulihan harga pasaran menuju harga asas menjelang hari esok
        for item_def in db.items:
            recovered = prices[item_def.id] + (item_def.base_price - prices[item_def.id]) * cfg.daily_recovery_rate
            prices[item_def.id] = _clamp_price(
                item_def.base_price,
                recovered,
                item_def.min_price_ratio,
                item_def.max_price_ratio,
            )

    return pd.DataFrame(records)


def run_monte_carlo(db: GameDatabase, cfg: SimConfig, runs: int = 25) -> pd.DataFrame:
    run_summaries: list[dict] = []
    for i in range(runs):
        run_cfg = SimConfig(
            days=cfg.days,
            daily_minutes_budget=cfg.daily_minutes_budget,
            daily_stamina=cfg.daily_stamina,
            furnace_count=cfg.furnace_count,
            supply_elasticity=cfg.supply_elasticity,
            daily_recovery_rate=cfg.daily_recovery_rate,
            max_mine_floor=cfg.max_mine_floor,
            auto_upgrade_tools=cfg.auto_upgrade_tools,
            reserve_bars_for_upgrade=cfg.reserve_bars_for_upgrade,
            seed=cfg.seed + i,
        )
        df = simulate_single_run(db, run_cfg)
        run_summaries.append(
            {
                "run": i + 1,
                "final_tool_tier": str(df["tool_tier"].iloc[-1]),
                "max_tier_level": int(df["tier_level"].max()),
                "max_mine_floor": int(df["mine_floor"].max()),
                "final_cash": float(df["cash_end"].iloc[-1]),
                "avg_daily_revenue": float(df["daily_revenue"].mean()),
                "min_gold_bar_price": float(df["gold_bar_price"].min()),
                "max_gold_bar_price": float(df["gold_bar_price"].max()),
            }
        )
    return pd.DataFrame(run_summaries)


# ---------------------------------------------------------------------------
# Price mechanics used directly by unit tests (kept from the previous
# simulator revision so the existing pytest suite stays green).
# ---------------------------------------------------------------------------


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
