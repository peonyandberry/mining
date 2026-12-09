class_name SmeltingMachine
extends StaticBody2D

## Refining machine (furnace / smelter). Composes InteractableComponent,
## a machine-side InventoryComponent and a ProcessorComponent.
## Interaction opens the machine panel: queue recipes from recipes_db.json
## using the player's inventory, or collect finished bars.

@export var machine_kind: String = "furnace"  # "furnace" | "smelter"
@export var machine_id: String = ""
@export var machine_slots: int = 4

@onready var interactable: InteractableComponent = $Interactable
@onready var machine_inventory: InventoryComponent = $MachineInventory
@onready var processor: ProcessorComponent = $Processor
@onready var sprite: Sprite2D = $Sprite

## Furnace sheet frames: 0=idle, 1=flame_low, 2=flame_high.
const FLAME_FPS := 4.0

## Player transfer buffer set on interaction (who is using the machine).
var current_user: Player = null

var _flame_time: float = 0.0


func _ready() -> void:
	if machine_id.is_empty():
		machine_id = "%s_%d" % [machine_kind, get_instance_id()]
	interactable.add_to_group("interactables")
	interactable.prompt_text = "Use %s" % machine_id.capitalize()
	interactable.interacted.connect(_on_interacted)
	processor.machine_type = machine_kind
	processor.machine_id = machine_id
	processor.input_inventory = machine_inventory
	machine_inventory.capacity_slots = machine_slots
	sprite.frame = 0


func _process(delta: float) -> void:
	_animate_flame(delta)


## Idle shows frame 0; while a batch is actively smelting the flame
## alternates 1 <-> 2. Elapsed catch-up counts: the finish tick may already
## have passed, so the flame goes out as soon as is_idle() is true.
func _animate_flame(delta: float) -> void:
	if processor.is_idle():
		sprite.frame = 0
		return
	_flame_time += delta * FLAME_FPS
	sprite.frame = 1 if int(_flame_time) % 2 == 0 else 2


func _on_interacted(player: Node) -> void:
	current_user = player as Player
	# Open the shared machine panel (group call keeps scenes decoupled).
	get_tree().call_group("machine_panel", "open_for", self, current_user)


## Convenience for UI/tests: recipes this machine can execute.
func available_recipes() -> Array[Dictionary]:
	return _economymanager().get_recipes_for(machine_kind)


## Live status string for the machine panel.
func status_text() -> String:
	if not processor.is_idle():
		return "%s - %d%% - %d min left" % [
			_economymanager().get_recipe(processor.active_recipe_id).get("id", "?"),
			int(processor.progress_ratio() * 100.0),
			processor.minutes_remaining()]
	if processor.output_storage.is_empty():
		return "Idle"
	var parts: Array[String] = []
	for item_id: String in processor.output_storage:
		parts.append("%dx %s" % [processor.output_storage[item_id], item_id])
	return "Ready: %s" % ", ".join(parts)


# --- Persistence ----------------------------------------------------------------------


func serialize() -> Dictionary:
	return {
		"machine_id": machine_id,
		"machine_kind": machine_kind,
		"processor": processor.serialize(),
	}


func deserialize(data: Dictionary) -> void:
	machine_id = String(data.get("machine_id", machine_id))
	machine_kind = String(data.get("machine_kind", machine_kind))
	processor.deserialize(data.get("processor", {}))

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _economymanager() -> Node:
	return get_node_or_null("/root/EconomyManager")
