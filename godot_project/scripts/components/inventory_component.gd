class_name InventoryComponent
extends Node

## Reusable stack-based inventory (composition component).
## items maps item_id -> quantity; per-stack caps come from
## EconomyManager.get_item(item_id)["stack_size"].

signal item_added(item_id: String, quantity: int)
signal item_removed(item_id: String, quantity: int)

@export var capacity_slots: int = 12
## item_id -> quantity
var items: Dictionary = {}

## Owner name used for EventBus.inventory_changed (set by the owning node).
@export var owner_name: String = "unnamed"

## The autoload singleton is resolved at runtime; --script runs and unit
## tests inject a stand-in via this property.
var econ: Node = null


func _ready() -> void:
	econ = get_node_or_null("/root/EconomyManager")


func _db() -> Node:
	return econ if econ != null else get_node_or_null("/root/EconomyManager")


func get_total_count() -> int:
	var total := 0
	for qty: int in items.values():
		total += qty
	return total


func get_used_slots() -> int:
	return items.size()


func get_free_slots() -> int:
	return capacity_slots - items.size()


func count(item_id: String) -> int:
	return int(items.get(item_id, 0))


## Max quantity that fits right now, given stack_size and free slots.
func can_add_item(item_id: String, quantity: int = 1) -> int:
	if quantity <= 0:
		return 0
	var db := _db()
	if db == null:
		return 0
	var stack_size: int = int(db.get_stack_size(item_id))
	if stack_size <= 0:
		return 0
	var space_in_stack := 0
	if items.has(item_id):
		space_in_stack = stack_size - count(item_id)
	else:
		if get_free_slots() <= 0:
			return 0
		space_in_stack = stack_size
	return maxi(0, mini(quantity, space_in_stack))


## Adds up to the stack/slot limit; returns the quantity actually added.
func add_item(item_id: String, quantity: int = 1) -> int:
	var added := can_add_item(item_id, quantity)
	if added <= 0:
		return 0
	items[item_id] = count(item_id) + added
	if items[item_id] == 0:
		items.erase(item_id)
	item_added.emit(item_id, added)
	_bus().inventory_changed.emit(owner_name)
	return added


func has_items(required: Dictionary) -> bool:
	## required: item_id -> quantity
	for item_id: String in required:
		if count(item_id) < int(required[item_id]):
			return false
	return true


## Removes up to `quantity`; returns the quantity actually removed.
func remove_item(item_id: String, quantity: int = 1) -> int:
	var removed := mini(quantity, count(item_id))
	if removed <= 0:
		return 0
	var left := count(item_id) - removed
	if left == 0:
		items.erase(item_id)
	else:
		items[item_id] = left
	item_removed.emit(item_id, removed)
	_bus().inventory_changed.emit(owner_name)
	return removed


## Atomically consume a required-mapping; returns false untouched if short.
func remove_items(required: Dictionary) -> bool:
	if not has_items(required):
		return false
	for item_id: String in required:
		remove_item(item_id, int(required[item_id]))
	return true


## Transfer into another inventory; returns qty actually transferred.
func transfer_to(target: InventoryComponent, item_id: String, quantity: int = 1) -> int:
	var moved := 0
	var remaining := quantity
	while remaining > 0:
		var fits := target.can_add_item(item_id, remaining)
		if fits <= 0:
			break
		var removed := remove_item(item_id, fits)
		if removed <= 0:
			break
		target.add_item(item_id, removed)
		moved += removed
		remaining -= removed
	return moved


## Runtime-resolved signal bus. Autoload identifiers are not visible at
## compile time in `--script` runs, so resolve via /root at runtime.
func _bus() -> Node:
	return get_node_or_null("/root/EventBus")


# --- Persistence -------------------------------------------------------------


func serialize() -> Dictionary:
	return {"capacity_slots": capacity_slots, "owner_name": owner_name, "items": items.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	capacity_slots = int(data.get("capacity_slots", capacity_slots))
	items = (data.get("items", {}) as Dictionary).duplicate(true)
	_bus().inventory_changed.emit(owner_name)
