# Game Design Document — Mining & Management Simulation

## Pitch
A 2D/2.5D top-down mining and management sim: dig ore in a tiered mine, haul it to
the surface base, refine it in timed machines, and sell at a market whose prices
move with real supply-and-demand. Balance is authored in Python and validated by
Monte Carlo simulation before it ever reaches the engine.

## Core Loop
1. **Descend** — pick a mine level (Surface → Level 3). Deeper levels gate on tool tier.
2. **Mine** — swing your pickaxe at rocks. Each swing costs stamina and time; rock
   durability scales with the ore inside. Rocks roll drops from a weighted loot table.
3. **Haul** — inventory has a weight cap (60 units); decide when to return to base.
4. **Refine** — furnace / crusher / workbench convert inputs to minerals over timed
   batches (TimeManager ticks, with catch-up when you're underground).
5. **Trade** — sell minerals at the market. Every unit sold depresses the price for
   that item; buying (e.g. coal) raises it. Prices mean-revert to Python-set baselines
   daily within a 40%–250% band.
6. **Upgrade** — craft higher pickaxe tiers at the workbench to unlock depth and speed.

## Time Model
- 1 real second = 2 in-game minutes at 1× speed.
- Day = 1440 game-minutes; sleep advances to 08:00 next day and restores stamina.
- All economy/machine math uses **integer game-minutes (ticks)**, never `delta`.
- Machines schedule batches against absolute ticks (`now_tick() + duration`), so
  processing completes correctly across scene changes and save/load (catch-up scan).

## Tools
| Tier | Pickaxe | Power | Durability | Unlocks |
|------|---------|-------|------------|---------|
| 1 | Bone | 2.0 | 120 | Surface, L1 |
| 2 | Copper | 3.5 | 220 | L1 |
| 3 | Iron | 5.5 | 380 | L2 |
| 4 | Steel | 8.0 | 600 | L3 |
| 5 | Mystal | 13.0 | 1000 | L3, Void Shards |

## Mine Levels & Ore
| Level | Ores (weights) | Rock durability |
|-------|----------------|-----------------|
| Surface | Copper 50, Tin 35 | 60–84 |
| L1 | Iron 45, Coal 40 | 110–154 |
| L2 | Silver 30, Gold 20 | 190–266 |
| L3 | Mystal 18, Void Shard 6 | 320–448 |

## Architecture Summary
- **Autoloads**: `EventBus` (signal hub), `TimeManager` (tick clock),
  `EconomyManager` (prices), `SaveManager` (JSON slots in `user://saves`),
  `GameData` (loads exported JSON DBs).
- **Components** (composition): `InteractableComponent`, `InventoryComponent`,
  `DurabilityComponent`, `ProcessorComponent`.
- Python pipeline (`python_tools/`) is the single source of truth for all item,
  recipe, loot and price data; Godot only consumes `godot_project/data/*.json`.
