extends Node

## Global decoupled signal bus (autoload: EventBus, class name omitted to avoid hiding the singleton).
## Systems communicate only through these signals - no direct node references.
## Signal signatures are the contract for the whole project.

# --- Time & calendar --------------------------------------------------------
## Emitted once per in-game minute.
signal minute_tick(total_minutes: int, day: int, hour: int, minute: int)
## Emitted whenever the hour advances.
signal hour_passed(day: int, hour: int)
## Emitted at 00:00 when a new day begins (after day_ended of the old day).
signal day_started(day: int)
## Emitted when the last minute of a day elapses.
signal day_ended(day: int)

# --- Economy & market ---------------------------------------------------------
## Emitted after the market re-evaluates prices (day end, trades).
signal prices_updated(prices: Dictionary)
## Emitted when the player sells items at the market.
signal item_sold(item_id: String, quantity: int, unit_price: float, total_earned: float)
## Emitted whenever the player's cash balance changes.
signal cash_changed(new_cash: float)

# --- Inventory & world interactions ---------------------------------------------
## Emitted when any tracked inventory changes (owner_name e.g. "player", "furnace_1").
signal inventory_changed(owner_name: String)
## Emitted when a machine starts a batch (finish_total_minutes is an absolute tick).
signal machine_started(machine_id: String, recipe_id: String, finish_total_minutes: int)
## Emitted when a machine batch completes (immediately or via catch-up).
signal machine_completed(machine_id: String, output_item_id: String, output_qty: int)
