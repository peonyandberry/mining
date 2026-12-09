# Game Design Document — Mining Sim

Author: Ilham Haizi (`peonyandberry`) · Engine: Godot 4.3 · Balance source: Python pipeline

## 1. Pitch

A lightweight 2D mining-and-management sim: dig ore on weighted mine floors, smelt
it into bars in timed machines, and sell at a market whose prices move with real
supply and demand. All balance numbers are authored and Monte-Carlo-tested in
Python before they reach the engine.

## 2. Core Gameplay Loop

```
   ┌──────────────────────────── Surface Base ───────────────────────────┐
   │  Bed (sleep)   Market Terminal (sell/buy)   Furnaces / Gold Smelter │
   └────────────▲───────────────────────────────────▲────────────────────┘
                │ rest / sell / collect bars        │ queue smelting
   ┌────────────┴───────────────────────────────────┴────────────────────┐
   │  Mine floors 1–3:  mine ore nodes (E key)                           │
   │  floor 1: copper-heavy   floor 2: iron-rich   floor 3: gold-rich    │
   └─────────────────────────────────────────────────────────────────────┘
```

**Mine → Refine → Dynamic Market → Rest/Upgrade**

1. **Mine** — approach a rock, press E repeatedly. Each swing consumes the
   item's `stamina_cost` and advances the clock by its `mine_time_minutes`.
   Rock HP = `hardness × 10`; swings deal the tool's `tool_power` (2.0).
   Depleted rocks drop 1–2 units and stay harvested until the next day.
2. **Refine** — bring ore + coal to a machine. Recipes are timed conversions
   (e.g. `smelt_copper_bar`: 2 copper_ore + 1 coal → 1 copper_bar in 90
   game-minutes). Machines run on absolute clock ticks — see §4.
3. **Dynamic Market** — sell at prices that drop under supply pressure and
   recover daily (formulas in §5). The market panel shows live trends vs base.
4. **Rest/Upgrade** — sleep at the bed (jumps to 08:00, full stamina) and
   craft higher tool tiers to mine harder ore faster (upgrade path in Phase 5).

## 3. Time & Stamina Rules

| Rule | Value |
|------|-------|
| Real sec per in-game minute (1×) | 0.5 |
| Day length | 1440 game-minutes |
| Day starts (after sleeping) | 08:00 |
| Sleep effect | `sleep_until_next_day()` fast-forwards the tick clock; emits every intermediate tick so machines/prices stay exact |
| Stamina | 100 max; restored to full by sleeping; mining is the only sink |
| Guard rail | mining refuses (HUD toast) when stamina < the swing's cost |

## 4. Off-Screen Machine Catch-Up Math

Machines never sample wall-clock deltas. Every duration is anchored to the
integer tick clock:

```
finish_at_minute = started_at_minute + ceil(recipe.process_minutes)
```

`ProcessorComponent` listens to `EventBus.minute_tick` and completes a batch
the first tick where `TimeManager.total_minutes >= finish_at_minute`. Because
`advance_minutes(n)` (sleep, zone changes) emits **every intermediate tick**,
a batch started on the surface finishes correctly even while the player is two
mine floors down, and after save/load (deserialize replays `catch_up()`
against the restored `total_minutes`). Progress UI:
`progress_ratio = (now − started) / (finish − started)`.

## 5. Supply-and-Demand Pricing

Mirrors `python_tools/economy_sim/simulator.py` exactly
(`SUPPLY_ELASTICITY = 0.015`, `DAILY_RECOVERY_RATE = 0.15`):

```
supply pressure (on each sale, cumulative daily volume v):
    price = max(base × min_price_ratio,  base × (1 − 0.015 × v))

daily recovery (on EventBus.day_ended):
    price += (base − price) × 0.15
    price  = clamp(price,  base × min_price_ratio,  base × max_price_ratio)
```

Per-item clamps from `items_db.json` (e.g. gold bars 0.7×–1.8× of 78.0 c).
Buyer purchases pay a 15% premium and add demand-side volume. Monte-Carlo
runs (25 × 30 days) show gold bar price oscillating ≈70–78 c — inside the
band — with mean final cash ≈6,400 c.

## 6. Save Schema — `user://savegame.json`

Written by `SaveManager` (F5 / autosave hooks), JSON with tabs:

```json
{
  "version": 1,
  "saved_at": "2026-12-09T20:15:00",
  "time":       { "total_minutes": 1543 },
  "economy":    { "cash": 1250.5, "prices": {"gold_bar": 76.2, "...": 0},
                  "daily_sold_volume": {"gold_bar": 5} },
  "player":     { "position": [12.0, -3.0], "zone": "surface",
                  "stamina": 82.5, "max_stamina": 100.0, "tool_power": 2.0,
                  "inventory": {"capacity_slots": 12, "items": {"copper_ore": 12}} },
  "machines":   [ { "machine_id": "copper_furnace", "machine_kind": "furnace",
                    "processor": { "active_recipe_id": "smelt_copper_bar",
                                   "started_at_minute": 1500,
                                   "finish_at_minute": 1590,
                                   "output_storage": {}, "input_items": {} } } ],
  "mine":       { "floors": { "mine_1": { "floor_index": 1, "rocks": [
                    { "item_id": "copper_ore", "harvested": false,
                      "position": [60.0, 40.0],
                      "durability": {"max_durability": 12.0, "current_durability": 8.0} } ] } } }
}
```

Load rules: unknown item ids are skipped (forward-compatible), machine
batches re-check completion against the restored clock, and version numbers
above the supported one are rejected.
