class_name InventoryComponent
extends Node

## Slot-less weight-capped inventory (composition component).
## Emits via EventBus so any UI can observe without direct wiring.

@export var capacity_weight: int = 60

## item_id -> qty
var items: Dictionary = {}


func total_weight() -> int:
	return int(items.values().reduce(
		func(acc: Variant, qty: Variant) -> int: return acc + int(qty), 0))


func is_full(extra_weight: int = 1) -> bool:
	return total_weight() + extra_weight > capacity_weight


func count(item_id: String) -> int:
	return int(items.get(item_id, 0))


func has_items(required: Dictionary) -> bool:
	for item_id: String in required:
		if count(item_id) < int(required[item_id]):
			return false
	return true


func add_item(item_id: String, qty: int) -> int:
	## Returns the qty actually added (respects the weight cap).
	var space := capacity_weight - total_weight()
	var added := mini(qty, space)
	if added <= 0:
		return 0
	items[item_id] = count(item_id) + added
	EventBus.item_added.emit(item_id, added)
	EventBus.inventory_changed.emit()
	return added


func remove_item(item_id: String, qty: int) -> int:
	## Returns the qty actually removed.
	var removed := mini(qty, count(item_id))
	if removed <= 0:
		return 0
	var left := count(item_id) - removed
	if left == 0:
		items.erase(item_id)
	else:
		items[item_id] = left
	EventBus.item_removed.emit(item_id, removed)
	EventBus.inventory_changed.emit()
	return removed


func consume(recipe_inputs: Dictionary) -> bool:
	## Atomically consume recipe inputs; fails without touching state.
	if not has_items(recipe_inputs):
		return false
	for item_id: String in recipe_inputs:
		remove_item(item_id, int(recipe_inputs[item_id]))
	return true


func clear() -> void:
	items.clear()
	EventBus.inventory_changed.emit()


# --- Persistence --------------------------------------------------------------


func serialize() -> Dictionary:
	return {"capacity_weight": capacity_weight, "items": items.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	capacity_weight = int(data.get("capacity_weight", capacity_weight))
	items = (data.get("items", {}) as Dictionary).duplicate(true)
	EventBus.inventory_changed.emit()
