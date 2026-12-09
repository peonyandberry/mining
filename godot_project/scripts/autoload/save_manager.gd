extends Node

## Save & Load orchestration (autoload: SaveManager).
##
## Persists the full game state to user://savegame.json:
##   time (clock), economy (cash/prices/volumes), player (position, stamina,
##   tool, inventory), surface machines (processors + machine inventories)
##   and mine rock state (durability, harvested flags).
##
## World entities join the "saveable" group and expose serialize()/
## deserialize(data) plus a `save_key` string that is unique per entity.
## On load, matching entities are restored; on save, the whole tree state
## is captured. After loading, EventBus signals are re-emitted so HUD,
## inventory, clock and prices refresh immediately.

const SAVE_PATH := "user://savegame.json"
const SAVE_VERSION := 1

## Registered by Main when zones are built.
var world: Node = null


func _ready() -> void:
	pass


func set_world(world_node: Node) -> void:
	world = world_node


# --- Save -------------------------------------------------------------------


func save_game() -> bool:
	var payload := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"time": _timemanager().serialize(),
		"economy": _economymanager().serialize(),
		"player": {},
		"machines": [],
		"mine": {},
	}

	if world != null and is_instance_valid(world):
		payload["player"] = world.serialize_player()
		payload["machines"] = world.serialize_machines()
		payload["mine"] = world.serialize_mine()

	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: cannot write %s (err %d)" % [SAVE_PATH, FileAccess.get_open_error()])
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	_bus().inventory_changed.emit("save")
	return true


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


# --- Load ---------------------------------------------------------------------


func load_game() -> bool:
	if not has_save():
		push_warning("SaveManager: no save file at %s" % SAVE_PATH)
		return false
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_error("SaveManager: cannot read %s" % SAVE_PATH)
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed == null or not (parsed is Dictionary):
		push_error("SaveManager: corrupt save file")
		return false
	var payload: Dictionary = parsed
	var version := int(payload.get("version", 0))
	if version > SAVE_VERSION:
		push_error("SaveManager: save version %d newer than supported %d" % [version, SAVE_VERSION])
		return false

	_timemanager().deserialize(payload.get("time", {}))
	_economymanager().deserialize(payload.get("economy", {}))

	if world != null and is_instance_valid(world):
		world.deserialize_player(payload.get("player", {}))
		world.deserialize_machines(payload.get("machines", []))
		world.deserialize_mine(payload.get("mine", {}))

	# Refresh listeners: clock, cash/prices were emitted by their
	# deserialize(); inventory/HUD state re-emitted here.
	_bus().prices_updated.emit(_economymanager().prices.duplicate())
	_bus().cash_changed.emit(_economymanager().cash)
	return true


func _bus() -> Node:
	return get_node_or_null("/root/EventBus")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _timemanager() -> Node:
	return get_node_or_null("/root/TimeManager")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _economymanager() -> Node:
	return get_node_or_null("/root/EconomyManager")
