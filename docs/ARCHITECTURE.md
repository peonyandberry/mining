# Architecture — Mining Sim

## 1. System Diagram

```
                    ┌────────────────────────────────────────────────┐
                    │              Python (SSOT & balance)           │
                    │  data_pipeline/schemas.py    (pydantic models) │
                    │  data_pipeline/catalog.py    (game database)   │
                    │  data_pipeline/exporter.py   (JSON writer)     │
                    │  economy_sim/simulator.py    (Monte Carlo)     │
                    │  tests/                      (pytest)          │
                    └───────────────┬────────────────────────────────┘
                          python build.py export
                                    ▼
        ┌───────────────── godot_project/data/ ──────────────────┐
        │  items_db.json        recipes_db.json                  │
        └───────────────┬────────────────────────────────────────┘
                        ▼ (loaded once at boot by EconomyManager)
   ┌────────────────────────────── Godot 4.3 ──────────────────────────────┐
   │                                                                        │
   │  AUTOLOADS                    COMPONENTS (composition)                 │
   │  EventBus    signal hub  ◄── InteractableComponent   (Area2D zone)     │
   │  TimeManager tick clock  ◄── InventoryComponent     (stacks)           │
   │  EconomyManager market   ◄── DurabilityComponent    (rocks/tools)      │
   │  SaveManager  save/load  ◄── ProcessorComponent     (timed batches)    │
   │                                                                        │
   │  ENTITIES                     UI                 WORLD                 │
   │  Player (stamina, move)  ──►  HUD               main.gd (zones)        │
   │  OreNode ─┤ Interactable   ──►  MarketPanel     MineZone (floors 1-3)  │
   │           ├ Durability     ──►  MachinePanel    Hotspots (bed/market)  │
   │  SmeltingMachine ─┤ Interactable                                          │
   │                   ├ Inventory                                          │
   │                   └ Processor                                          │
   └────────────────────────────────────────────────────────────────────────┘
```

All cross-system communication flows through `EventBus` signals — entities,
UI and autoloads never reference each other directly.

## 2. Python → Godot Data Pipeline Contract

| Step | Producer | Consumer | Guarantee |
|------|----------|----------|-----------|
| Define | `catalog.build_default_database()` (pydantic-validated) | — | ids match `^[a-z0-9_]+$`; every recipe input/output resolves to a known item; `min_price_ratio < max_price_ratio` |
| Export | `python build.py export` → `items_db.json`, `recipes_db.json` (`version: 1`) | `EconomyManager._load_json()` at boot | CI runs `git diff --exit-code godot_project/data/` — a stale export fails the build |
| Balance | `economy_sim.simulator` (`SimConfig`) | `EconomyManager` constants | `SUPPLY_ELASTICITY`/`DAILY_RECOVERY_RATE` identical on both sides |

The JSON files are the **only** balance channel: the engine never hard-codes
prices, stack sizes, mining times or recipes.

## 3. Autoload Responsibilities

### `EventBus` (`scripts/autoload/event_bus.gd`)
Pure signal declarations — no logic. Contract groups:
- **Time/calendar**: `minute_tick(total_minutes, day, hour, minute)`, `hour_passed`, `day_started`, `day_ended`
- **Economy/market**: `prices_updated(prices)`, `item_sold(item_id, quantity, unit_price, total_earned)`, `cash_changed(new_cash)`
- **Inventory/machines**: `inventory_changed(owner_name)`, `machine_started(machine_id, recipe_id, finish_total_minutes)`, `machine_completed(machine_id, output_item_id, output_qty)`

### `TimeManager` (`scripts/autoload/time_manager.gd`)
Integer tick clock (`total_minutes`); `_process` only accumulates real time
into ticks (0.5 s per game-minute). Owns `advance_minutes(n)` (emits every
intermediate tick — the mechanism behind off-screen catch-up and sleeping)
and `sleep_until_next_day()`. Day/hour/minute are computed getters.

### `EconomyManager` (`scripts/autoload/economy_manager.gd`)
Loads the JSON DBs into `items`/`recipes` dictionaries; query helpers
(`get_item`, `get_recipe`, `get_price`, `get_stack_size`,
`get_recipes_for`). Tracks `cash`, dynamic `prices`, and per-day sold
volume; applies supply pressure on sale and mean-reversion recovery on
`day_ended`. Emits `prices_updated`/`cash_changed`/`item_sold`.

### `SaveManager` (`scripts/autoload/save_manager.gd`)
Orchestrates serialization to `user://savegame.json` via `Main`
(`serialize_player/machines/mine` bridges). Re-emits refresh signals after
load. Version-checked, forward-compatible with unknown ids.

## 4. Component Composition Guide

Components are self-contained `Node`/`Area2D` scripts attached as children —
no inheritance chains. Compose:

| Need | Attach | Notes |
|------|--------|-------|
| Interact with E key | `InteractableComponent` (Area2D) | set `prompt_text`, `interaction_range`; connect `interacted(interactor)` |
| Hold items | `InventoryComponent` | stack caps from `items_db.json`; `owner_name` for `inventory_changed` |
| Wear out | `DurabilityComponent` | `setup(hp)`, `apply_damage(x)`, emits `durability_changed`/`depleted` |
| Timed conversion | `ProcessorComponent` | point `input_inventory` at an InventoryComponent; `start_recipe(id)` validates machine_type + inputs |

Instance the pre-made scenes in `scenes/components/*.tscn`, or compose in
code (`OreNode` and `SmeltingMachine` do exactly this). Each component also
implements `serialize()/deserialize()` so any owning entity is save-ready.

**OreNode** = StaticBody2D + Interactable + Durability. Reads all mining
stats from the DB; on depletion drops 1–2 units into the interactor's
inventory and sets `harvested_flag` until the daily reset.

**SmeltingMachine** = StaticBody2D + Interactable + Inventory + Processor.
The MachinePanel drives it: transfers player inputs in, calls
`processor.start_recipe()`, polls `progress_ratio()`/`minutes_remaining()`,
collects `output_storage` back into the player.

## 5. Zone & Catch-Up Flow

`main.gd` owns zone switching (`surface`, `mine_1..3`). Inactive zones are
hidden, not freed, so `ProcessorComponent` tick listeners keep running;
`MineZone.reset_for_new_day()` restores rocks on `day_started`. The
integration test (`phase3_integration_test.gd`) exercises the full loop:
mine → smelt → switch zones → advance 200 ticks → collect → sell →
save → mutate → load-exact.
