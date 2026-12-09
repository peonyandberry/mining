class_name EconomyManager
extends Node

## Dynamic supply/demand economy (autoload: EconomyManager).
##
## Mirrors python_tools/economy_sim.simulate.Market so the shipped balance
## matches offline simulation results:
##   - selling a unit pushes its price down (supply pressure),
##   - buying a unit pushes its price up (demand pressure),
##   - daily mean reversion toward the Python-defined base price,
##   - prices clamped to [40%, 250%] of base.

const PRICE_DECAY := 0.045
const PRICE_RECOVERY := 0.035
const DAILY_MEAN_REVERSION := 0.15
const CLAMP_LOW := 0.4
const CLAMP_HIGH := 2.5

## item_id -> { "base": float, "price": float, "sold": int, "bought": int }
var _market: Dictionary = {}


func _ready() -> void:
	for item_id: String in GameData.items:
		var base := GameData.item_base_price(item_id)
		_market[item_id] = {"base": base, "price": base, "sold": 0, "bought": 0}
	EventBus.day_started.connect(_on_day_started)


func _on_day_started(_day: int) -> void:
	tick_day()
	EventBus.economy_day_reset.emit()


# --- Queries ----------------------------------------------------------------


func get_price(item_id: String) -> float:
	return float(_market.get(item_id, {}).get("price", 0.0))


func get_base_price(item_id: String) -> float:
	return float(_market.get(item_id, {}).get("base", 0.0))


func price_ratio(item_id: String) -> float:
	var base := get_base_price(item_id)
	return get_price(item_id) / base if base > 0.0 else 1.0


# --- Transactions --------------------------------------------------------------


## Player sells qty units at current price (with small per-sale jitter).
## Returns total coins earned and pushes the price down.
func player_sell(item_id: String, qty: int) -> float:
	var total := sell_many(item_id, qty)
	EventBus.player_sold_item.emit(item_id, qty, total)
	return total


## Player buys qty units at price with a buyer premium.
## Returns total coins spent and pushes the price up.
func player_buy(item_id: String, qty: int) -> float:
	var entry: Dictionary = _market.get(item_id, {})
	if entry.is_empty():
		return 0.0
	var total: float = snappedf(float(entry["price"]) * qty * 1.15, 0.01)
	entry["bought"] = int(entry["bought"]) + qty
	EventBus.player_bought_item.emit(item_id, qty, total)
	return total


## Internal volume-based sell (no premium); also used by NPC sales pressure.
func sell_many(item_id: String, qty: int) -> float:
	var entry: Dictionary = _market.get(item_id, {})
	if entry.is_empty():
		return 0.0
	var total: float = snappedf(float(entry["price"]) * qty, 0.01)
	entry["sold"] = int(entry["sold"]) + qty
	return total


# --- Daily update ---------------------------------------------------------------


func tick_day() -> void:
	for item_id: String in _market:
		var entry: Dictionary = _market[item_id]
		var price := float(entry["price"])
		var base := float(entry["base"])
		price *= 1.0 + PRICE_RECOVERY * float(entry["bought"])
		price *= 1.0 - PRICE_DECAY * float(entry["sold"])
		price += (base - price) * DAILY_MEAN_REVERSION
		price = clampf(price, base * CLAMP_LOW, base * CLAMP_HIGH)
		entry["price"] = snappedf(price, 0.01)
		entry["sold"] = 0
		entry["bought"] = 0
		EventBus.price_updated.emit(item_id, float(entry["price"]))


# --- Persistence ------------------------------------------------------------------


func serialize() -> Dictionary:
	return {"market": _market.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	var market: Dictionary = data.get("market", {})
	for item_id: String in market:
		if _market.has(item_id):
			_market[item_id] = market[item_id]
