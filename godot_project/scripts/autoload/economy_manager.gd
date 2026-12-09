
extends Node

## Database + dynamic market (autoload: EconomyManager).
##
## Loads the Phase-1-exported JSON (res://data/items_db.json,
## recipes_db.json) and runs the supply/demand price model that mirrors
## python_tools/economy_sim/simulator.py:
##   - each unit SOLD multiplies price down (supply pressure),
##   - each day price recovers toward base_price,
##   - prices are clamped to [base x min_price_ratio, base x max_price_ratio].

const ITEMS_PATH := "res://data/items_db.json"
const RECIPES_PATH := "res://data/recipes_db.json"

## Matching constants from SimConfig so shipped balance equals simulated balance.
const SUPPLY_ELASTICITY := 0.015      # price drop per sold unit (fraction)
const DAILY_RECOVERY_RATE := 0.15     # mean reversion toward base per day

var items: Dictionary = {}
var recipes: Dictionary = {}

## Player cash balance; changes emit _bus().cash_changed.
var cash: float = 0.0

## item_id -> current market price
var prices: Dictionary = {}
## item_id -> units sold today (reset on day end)
var _sold_today: Dictionary = {}


func _ready() -> void:
	_load_databases()
	_init_prices()
	_bus().day_ended.connect(_on_day_ended)


func _load_databases() -> void:
	items = _load_json(ITEMS_PATH, "items")
	recipes = _load_json(RECIPES_PATH, "recipes")
	if items.is_empty():
		push_error("EconomyManager: item database empty - run `python build.py export`")
	if recipes.is_empty():
		push_warning("EconomyManager: recipe database empty")


func _load_json(path: String, key: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("EconomyManager: cannot open %s (err %d)" % [path, FileAccess.get_open_error()])
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed == null or not (parsed is Dictionary):
		push_error("EconomyManager: invalid JSON in %s" % path)
		return {}
	var payload: Dictionary = parsed
	var entries: Array = payload.get(key, [])
	var result: Dictionary = {}
	for entry: Dictionary in entries:
		result[String(entry["id"])] = entry
	return result


func _init_prices() -> void:
	prices.clear()
	_sold_today.clear()
	for item_id: String in items:
		prices[item_id] = get_base_price(item_id)


# --- Queries ------------------------------------------------------------------


func get_item(item_id: String) -> Dictionary:
	return items.get(item_id, {})


func has_item(item_id: String) -> bool:
	return items.has(item_id)


func get_recipe(recipe_id: String) -> Dictionary:
	return recipes.get(recipe_id, {})


func get_base_price(item_id: String) -> float:
	return float(get_item(item_id).get("base_price", 0.0))


func get_price(item_id: String) -> float:
	return float(prices.get(item_id, 0.0))


func get_stack_size(item_id: String) -> int:
	return int(get_item(item_id).get("stack_size", 1))


## Recipes executable by a given machine_type ("furnace", ...).
func get_recipes_for(machine_type: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for recipe: Dictionary in recipes.values():
		if String(recipe.get("machine_type")) == machine_type:
			result.append(recipe)
	return result


# --- Trading ---------------------------------------------------------------------


## Sell qty units of item at current market price. Applies supply pressure
## and emits item_sold + cash_changed. Returns total earned.
func sell_item(item_id: String, quantity: int) -> float:
	if quantity <= 0 or not prices.has(item_id):
		return 0.0
	var unit_price := get_price(item_id)
	var total := snappedf(unit_price * quantity, 0.01)

	_sold_today[item_id] = int(_sold_today.get(item_id, 0)) + quantity
	_apply_supply_pressure(item_id)

	cash += total
	_bus().item_sold.emit(item_id, quantity, unit_price, total)
	_bus().cash_changed.emit(cash)
	return total


func add_cash(amount: float) -> void:
	cash = maxf(0.0, cash + amount)
	_bus().cash_changed.emit(cash)


func _apply_supply_pressure(item_id: String) -> void:
	var base := get_base_price(item_id)
	var floor := base * float(get_item(item_id).get("min_price_ratio", 0.6))
	# Elasticity applies to the cumulative per-day volume, matching the
	# simulator's end-of-day multiplier semantics.
	var dropped := base * (1.0 - SUPPLY_ELASTICITY * int(_sold_today[item_id]))
	prices[item_id] = maxf(floor, dropped)


# --- Daily cycle --------------------------------------------------------------------


func _on_day_ended(_day: int) -> void:
	recover_prices()
	_sold_today.clear()


## Mean reversion toward base_price, clamped to per-item ratio bounds.
func recover_prices() -> void:
	for item_id: String in prices:
		var base := get_base_price(item_id)
		var floor := base * float(get_item(item_id).get("min_price_ratio", 0.6))
		var ceil := base * float(get_item(item_id).get("max_price_ratio", 1.8))
		var p := get_price(item_id)
		p += (base - p) * DAILY_RECOVERY_RATE
		prices[item_id] = clampf(p, floor, ceil)
	_bus().prices_updated.emit(prices.duplicate())


## Runtime-resolved signal bus (autoload identifiers are not compile-time
## visible in `--script` runs).
func _bus() -> Node:
	return get_node_or_null("/root/EventBus")


# --- Persistence -------------------------------------------------------------------


func serialize() -> Dictionary:
	return {
		"cash": cash,
		"prices": prices.duplicate(),
		"daily_sold_volume": _sold_today.duplicate(),
	}


func deserialize(data: Dictionary) -> void:
	cash = float(data.get("cash", 0.0))
	var saved_prices: Dictionary = data.get("prices", {})
	for item_id: String in saved_prices:
		if prices.has(item_id):
			prices[item_id] = float(saved_prices[item_id])
	_sold_today.clear()
	var sold: Dictionary = data.get("daily_sold_volume", {})
	for item_id: String in sold:
		_sold_today[item_id] = int(sold[item_id])
	_bus().prices_updated.emit(prices.duplicate())
	_bus().cash_changed.emit(cash)
