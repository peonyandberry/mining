class_name ProcessorComponent
extends Node

## Input -> timed conversion -> output (composition component).
## Used by furnaces, crushers and the workbench. Scheduling is against
## TimeManager ticks so batches finish correctly even when the machine's
## scene is off-screen (elapsed-time catch-up on load/return).

signal queue_changed()
signal batch_started(recipe_id: String)
signal batch_finished(recipe_id: String, item_id: String, qty: int)

## One unique instance id per placed machine, used for EventBus + saves.
@export var machine_id: String = ""
@export var refinery_kind: String = "furnace"
## Game-minutes per process_seconds unit of recipe time (recipe times are
## authored in in-game seconds; 1 game-minute = 60 in-game seconds).
@export var ticks_per_in_game_second: float = 1.0 / 60.0

## Pending output waiting for the player to collect: item_id -> qty.
var output_storage: Dictionary = {}

## Queue of {recipe_id, finish_tick}; head is the active batch.
var _queue: Array[Dictionary] = []


func _ready() -> void:
	if machine_id.is_empty():
		machine_id = "machine_%d" % randi()
	EventBus.minute_ticked.connect(_on_minute_ticked)


func _on_minute_ticked(_minute_of_day: int) -> void:
	_process_queue()


## Called on load / re-entering the level so long batches complete in catch-up.
func catch_up() -> void:
	_process_queue()


func _process_queue() -> void:
	var finished: Array[Dictionary] = []
	for batch in _queue:
		if TimeManager.now_tick() >= int(batch["finish_tick"]):
			finished.append(batch)
	for batch in finished:
		_queue.erase(batch)
		_complete(batch)


func _complete(batch: Dictionary) -> void:
	var recipe: Dictionary = GameData.get_recipe(String(batch["recipe_id"]))
	var item_id := String(recipe.get("output", ""))
	var qty := int(recipe.get("output_qty", 1))
	output_storage[item_id] = int(output_storage.get(item_id, 0)) + qty
	EventBus.machine_batch_finished.emit(machine_id, String(batch["recipe_id"]), item_id, qty)
	batch_finished.emit(recipe_id_of(batch), item_id, qty)
	_start_next()


func recipe_id_of(batch: Dictionary) -> String:
	return String(batch["recipe_id"])


# --- Public API -------------------------------------------------------------------


func can_start(recipe_id: String) -> bool:
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		return false
	# head batch must be idle to keep timing deterministic
	return _queue.is_empty()


func start_batch(recipe_id: String) -> bool:
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty() or not _queue.is_empty():
		return false
	var seconds := float(recipe.get("process_seconds", 60.0))
	var ticks := maxi(1, int(round(seconds * ticks_per_in_game_second)))
	var finish := TimeManager.now_tick() + ticks
	_queue.append({"recipe_id": recipe_id, "finish_tick": finish})
	EventBus.machine_batch_started.emit(machine_id, recipe_id, finish)
	batch_started.emit(recipe_id)
	return true


func collect_output() -> Dictionary:
	var collected := output_storage.duplicate(true)
	output_storage.clear()
	return collected


func progress_ratio() -> float:
	if _queue.is_empty():
		return 1.0
	var head: Dictionary = _queue[0]
	var recipe: Dictionary = GameData.get_recipe(String(head["recipe_id"]))
	var total := maxi(1, int(round(float(recipe.get("process_seconds", 60.0)) * ticks_per_in_game_second)))
	var elapsed := TimeManager.elapsed_minutes(TimeManager.now_tick() - total)
	return clampf(float(TimeManager.now_tick() - (int(head["finish_tick"]) - total)) / float(total), 0.0, 1.0)


func queue_size() -> int:
	return _queue.size()


# --- Persistence ---------------------------------------------------------------------


func serialize() -> Dictionary:
	return {
		"machine_id": machine_id,
		"refinery_kind": refinery_kind,
		"queue": _queue.duplicate(true),
		"output": output_storage.duplicate(true),
	}


func deserialize(data: Dictionary) -> void:
	machine_id = String(data.get("machine_id", machine_id))
	refinery_kind = String(data.get("refinery_kind", refinery_kind))
	var queue: Array = data.get("queue", [])
	_queue.clear()
	for batch: Dictionary in queue:
		_queue.append(batch)
	output_storage = (data.get("output", {}) as Dictionary).duplicate(true)
	catch_up()
