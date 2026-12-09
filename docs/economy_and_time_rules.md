# Economy & Time Rules

These constants are mirrored between the Python simulator
(`python_tools/economy_sim/simulate.py`) and the Godot runtime
(`godot_project/scripts/autoload/economy_manager.gd` / `time_manager.gd`).
Keep them in sync; the simulator defines the shipped balance.

## Price dynamics
- Selling a unit adds to `sold` volume: price ×= (1 − 0.045 × sold) per daily tick.
- Buying a unit adds to `bought` volume: price ×= (1 + 0.035 × bought).
- Daily mean reversion: price += (base − price) × 0.15.
- Clamp band: **40%…250%** of base price.
- NPC/player sells also add pressure via `EconomyManager.sell_many()`.

## Time constants
| Constant | Value |
|----------|-------|
| Real sec per game-minute (1×) | 0.5 |
| Minutes per hour | 60 |
| Day length | 1440 game-minutes |
| Sleep restore | 7 h (420 min) skipped; stamina → 100% |
| Commute (surface↔mine, round trip) | 90 min |
| Stamina regen | 2.5 per game-minute |

## Machine timing
- Recipe `process_seconds` are in-game seconds → ticks = seconds / 60, minimum 1.
- One active batch per machine (deterministic timing); output waits in the
  machine until collected.
- Batch scheduling is absolute (`finish_tick`), so elapsed catch-up works after
  save/load or level transitions.

## Simulation findings (40 players × 14 days × 3 runs)
- Average wealth grows ~62% day 2, tapering to ~7%/day by day 14 — a healthy
  exponential-decay curve that keeps late-game upgrades meaningful but grindy.
- Sell-pressure never collapses any price below the 40% clamp during normal play.
- Coal demand from smelting keeps coal price near or above base.
