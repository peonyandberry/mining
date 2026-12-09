# Save Schema (v1)

Saves are JSON at `user://saves/<slot>.json`, written by `SaveManager`.

```json
{
  "version": 1,
  "saved_at": "2026-12-09T18:30:00",
  "time": {
    "total_minutes": 1543,
    "time_scale": 1.0
  },
  "economy": {
    "market": {
      "copper_ore": {"base": 6.0, "price": 5.72, "sold": 0, "bought": 0}
    }
  },
  "player": {
    "position": [12.5, -3.0],
    "stamina": 82.5,
    "mine_level": 1,
    "equipped_tool": "pickaxe_bone",
    "tool_durability": {"max": 120, "current": 96},
    "inventory": {"capacity_weight": 60, "items": {"copper_ore": 12, "coal": 3}}
  },
  "world": {
    "mine_level": 1,
    "rocks": [{"pos": [-320.0, -180.0], "item": "copper_ore"}]
  },
  "machines": [
    {
      "machine_id": "furnace_2814",
      "refinery_kind": "furnace",
      "queue": [{"recipe_id": "smelt_copper", "finish_tick": 1620}],
      "output": {"copper_bar": 2}
    }
  ]
}
```

## Sections
| Key | Producer | Notes |
|-----|----------|-------|
| `time` | `TimeManager.serialize()` | absolute tick count; catch-up runs on load |
| `economy` | `EconomyManager.serialize()` | per-item base/price/volumes |
| `player` | `Player.serialize()` | joins the `saveable` group with meta `save_section = "player"` |
| `world` | `MineGenerator.serialize()` | alive rocks with loot assignment |
| `machines` | `ProcessorComponent.serialize()` | pending queue + stored output |

## Rules
- Unknown item ids are skipped on deserialize (forward compatibility).
- Version bump = migration required; `SaveManager` refuses slots above the
  supported version.
- Machines serialize only their `ProcessorComponent`; IDs are stable across saves.
