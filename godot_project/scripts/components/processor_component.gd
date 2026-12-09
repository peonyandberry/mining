class_name ProcessorComponent
extends Node

## Reusable machine processor: validates recipe inputs against an
## InventoryComponent, consumes them, and converts them into output after
## `process_minutes` in-game minutes. Completion is computed against
## TimeManager.total_minutes, so batches finish correctly even when the
## machine is off-screen (catch-up on re-entry / time jumps).

signal batch_started(recipe_id: String, finish_at_minute: int)
signal batch_completed(output_item_id: String, output_qty: int)
signal rejected(reason: String)

## Machine kind matching RecipeDef.machine_type ("furnace", ...).
@export var machine_type: String = "furnace"
## Where inputs are pulled from and outputs are deposited.
@export var input_inventory: InventoryComponent

var active_recipe_id: String = ""
var started_at_minute: int = 0
var finish_at_minute: int = 0
## Output waiting to be collected: item_id -> qty.
var output_storage: Dictionary = {}

var _listening: bool = false
var _machine_id: String = ""

## Settable machine id (used by SmeltingMachine for stable save keys).
var machine_id: String = "":
	get: return _machine_id
	set(value):
		_machine_id = value


## Unique id used for EventBus machine signals. Auto-generated once.
func get_machine_id() -> String:
	if _machine_id.is_empty():
		_machine_id = "%s_%d" % [machine_type, get_instance_id()]
	return _machine_id


func _ready() -> void:
	#-minute_tick drives catch-up so processing continues off-screen.
	_bus().minute_tick.connect(_on_minute_tick)
	_listening = true


func _exit_tree() -> void:
	if _listening:
		_bus().minute_tick.disconnect(_on_minute_tick)
		_listening = false


func _on_minute_tick(total_minutes: int, _day: int, _hour: int, _minute: int) -> void:
	_check_completion(total_minutes)


## Called manually when re-entering a level, in case ticks fired while the
## node was outside the tree (save/load, scene switches).
func catch_up() -> void:
	_check_completion(_time().total_minutes)


func _check_completion(now: int) -> void:
	if active_recipe_id.is_empty():
		return
	if now >= finish_at_minute:
		var recipe: Dictionary = _db().get_recipe(active_recipe_id)
		var output_id := String(recipe.get("output", {}).get("item_id", ""))
		var output_qty := int(recipe.get("output", {}).get("quantity", 1))
		active_recipe_id = ""
		if not output_id.is_empty():
			output_storage[output_id] = int(output_storage.get(output_id, 0)) + output_qty
			_bus().machine_completed.emit(get_machine_id(), output_id, output_qty)
			batch_completed.emit(output_id, output_qty)


# --- Public API -------------------------------------------------------------------


## True when no batch is running and output storage has room.
func is_idle() -> bool:
	return active_recipe_id.is_empty()


## Validates inputs against the inventory, consumes them, and starts the
## timed conversion. Emits machine_started via EventBus.
func start_recipe(recipe_id: String) -> bool:
	var db := _db()
	var recipe: Dictionary = db.get_recipe(recipe_id)
	if recipe.is_empty():
		rejected.emit("unknown recipe '%s'" % recipe_id)
		return false
	if String(recipe.get("machine_type")) != machine_type:
		rejected.emit("recipe '%s' needs machine_type '%s'" % [recipe_id, recipe["machine_type"]])
		return false
	if not is_idle():
		rejected.emit("machine busy")
		return false

	var required: Dictionary = {}
	for ingredient: Dictionary in recipe.get("inputs", []):
		required[String(ingredient["item_id"])] = int(ingredient["quantity"])

	if input_inventory == null or not input_inventory.has_items(required):
		rejected.emit("missing inputs")
		return false

	input_inventory.remove_items(required)
	started_at_minute = _time().total_minutes
	var process_minutes := int(ceil(float(recipe.get("process_minutes", 1.0))))
	finish_at_minute = started_at_minute + maxi(1, process_minutes)
	active_recipe_id = recipe_id
	_bus().machine_started.emit(get_machine_id(), recipe_id, finish_at_minute)
	batch_started.emit(recipe_id, finish_at_minute)
	return true


## Moves finished output into `target`; returns what was collected.
func collect_output(target: InventoryComponent) -> Dictionary:
	var collected: Dictionary = {}
	for item_id: String in output_storage.keys():
		var moved: int = int(output_storage[item_id])
		var added := target.add_item(item_id, moved)
		if added > 0:
			collected[item_id] = added
		if added < moved:
			output_storage[item_id] = moved - added
		else:
			output_storage.erase(item_id)
	return collected


## Progress 0..1 of the active batch (1.0 when idle).
func progress_ratio() -> float:
	if active_recipe_id.is_empty():
		return 1.0
	var total := finish_at_minute - started_at_minute
	if total <= 0:
		return 1.0
	var elapsed: int = _time().total_minutes - started_at_minute
	return clampf(float(elapsed) / float(total), 0.0, 1.0)


func minutes_remaining() -> int:
	if active_recipe_id.is_empty():
		return 0
	return maxi(0, finish_at_minute - _time().total_minutes)


## Inputs required by a recipe as {item_id: qty} (helper for UIs).
static func required_inputs(recipe: Dictionary) -> Dictionary:
	var required: Dictionary = {}
	for ingredient: Dictionary in recipe.get("inputs", []):
		required[String(ingredient["item_id"])] = int(ingredient["quantity"])
	return required


## Runtime-resolved signal bus (see _bus() note in inventory_component.gd).
var _bus_ref: Node = null


func _bus() -> Node:
	if _bus_ref == null:
		_bus_ref = get_node_or_null("/root/EventBus")
	return _bus_ref


## Runtime-resolved TimeManager (see _bus() notes: autoload identifiers are
## not compile-time visible in `--script` runs).
func _time() -> Node:
	return get_node_or_null("/root/TimeManager")


## Runtime-resolved EconomyManager (autoload DB access).
func _db() -> Node:
	return get_node_or_null("/root/EconomyManager")


# --- Persistence ------------------------------------------------------------


## State is saved/restored raw (including absolute ticks) so that a batch
## running before the save finishes correctly after load: on deserialize we
## run catch_up() against the restored clock, exercising the elapsed-time
## catch-up path across save/load.
func serialize() -> Dictionary:
	return {
		"machine_id": _machine_id,
		"machine_type": machine_type,
		"active_recipe_id": active_recipe_id,
		"started_at_minute": started_at_minute,
		"finish_at_minute": finish_at_minute,
		"output_storage": output_storage.duplicate(true),
		"input_items": input_inventory.serialize().get("items", {}) if input_inventory != null else {},
	}


func deserialize(data: Dictionary) -> void:
	_machine_id = String(data.get("machine_id", _machine_id))
	machine_type = String(data.get("machine_type", machine_type))
	active_recipe_id = String(data.get("active_recipe_id", ""))
	started_at_minute = int(data.get("started_at_minute", 0))
	finish_at_minute = int(data.get("finish_at_minute", 0))
	output_storage = (data.get("output_storage", {}) as Dictionary).duplicate(true)
	var saved_items: Dictionary = data.get("input_items", {})
	if input_inventory != null and not saved_items.is_empty():
		input_inventory.deserialize({"items": saved_items})
	catch_up()
