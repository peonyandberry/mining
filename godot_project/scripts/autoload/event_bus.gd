class_name EventBus
extends Node

## Global decoupled signal bus (autoload: EventBus).
## Systems communicate only through these signals - no direct node references.

# --- Time -----------------------------------------------------------------
signal minute_ticked(minute_of_day: int)
signal hour_ticked(hour: int)
signal day_started(day: int)
signal day_ended(day: int)

# --- Items / inventory ----------------------------------------------------
signal item_added(item_id: String, qty: int)
signal item_removed(item_id: String, qty: int)
signal inventory_changed()

# --- Machines / processing ------------------------------------------------
signal machine_input_changed(machine_id: String)
signal machine_batch_started(machine_id: String, recipe_id: String, finish_tick: int)
signal machine_batch_finished(machine_id: String, recipe_id: String, item_id: String, qty: int)

# --- Economy ---------------------------------------------------------------
signal price_updated(item_id: String, new_price: float)
signal player_sold_item(item_id: String, qty: int, total_coins: float)
signal player_bought_item(item_id: String, qty: int, total_coins: float)
signal economy_day_reset()

# --- Mining / interaction ---------------------------------------------------
signal rock_destroyed(rock_id: String, mine_level: int, drops: Dictionary)
signal player_level_changed(mine_level: int)

# --- Save / load -------------------------------------------------------------
signal game_saved(slot: String)
signal game_loaded(slot: String)
signal save_requested()
