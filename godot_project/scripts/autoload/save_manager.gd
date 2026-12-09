class_name SaveManager
extends Node

## Save/load orchestration (autoload: SaveManager).
##
## Any system that wants persistence implements serialize()/deserialize()
## and registers itself here. Player, TimeManager, EconomyManager, machines
## and world state are all captured into one JSON file per slot.

const SAVE_DIR := "user://saves"
const AUTOSAVE_SLOT := "autosave"


func _ready() -> void:
	EventBus.save_requested.connect(func() -> void: save_game(AUTOSAVE_SLOT))


func _slot_path(slot: String) -> String:
	return "%s/%s.json" % [SAVE_DIR, slot]


# --- Save --------------------------------------------------------------


func save_game(slot: String) -> bool:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var payload := {
		"version": 1,
		"saved_at": Time.get_datetime_string_from_system(),
		"time": TimeManager.serialize(),
		"economy": EconomyManager.serialize(),
		"player": {},
		"world": {},
	}
	# Player + world (machines, rocks) register their saveable nodes.
	for node in get_tree().get_nodes_in_group("saveable"):
		var section := String(node.get("save_section"))
		var data: Dictionary = node.call("serialize")
		match section:
			"player":
				payload["player"] = data
			"world":
				payload["world"] = data
			_:
				payload.setdefault("extra", {})[section] = data
	var file := FileAccess.open(_slot_path(slot), FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: cannot write %s" % _slot_path(slot))
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	EventBus.game_saved.emit(slot)
	return true


# --- Load -----------------------------------------------------------------


func has_save(slot: String) -> bool:
	return FileAccess.file_exists(_slot_path(slot))


func load_game(slot: String) -> bool:
	var file := FileAccess.open(_slot_path(slot), FileAccess.READ)
	if file == null:
		push_error("SaveManager: cannot read %s" % _slot_path(slot))
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed == null or not (parsed is Dictionary):
		push_error("SaveManager: corrupt save in slot %s" % slot)
		return false
	var payload: Dictionary = parsed
	TimeManager.deserialize(payload.get("time", {}))
	EconomyManager.deserialize(payload.get("economy", {}))
	for node in get_tree().get_nodes_in_group("saveable"):
		var section := String(node.get("save_section"))
		var data: Dictionary = payload.get(section, {})
		if not data.is_empty():
			node.call("deserialize", data)
	EventBus.game_loaded.emit(slot)
	return true


func list_slots() -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return result
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.ends_with(".json"):
			result.append(entry.trim_suffix(".json"))
		entry = dir.get_next()
	dir.list_dir_end()
	return result
