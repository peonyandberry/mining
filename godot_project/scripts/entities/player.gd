class_name Player
extends CharacterBody2D

## Player controller: smooth WASD/arrow movement, interaction via E/Space,
## stamina tracking, and a stack inventory. Mining is delegated to OreNode;
## the player just exposes state (stamina costs, time costs) to the node.

const MOVE_SPEED := 160.0

## Current tool mining power (upgradeable in later phases).
@export var tool_power: float = 2.0

var stamina: float = 100.0
var max_stamina: float = 100.0

@onready var inventory: InventoryComponent = $Inventory

var _nearby_interactables: Array[InteractableComponent] = []


func _ready() -> void:
	stamina = max_stamina
	inventory.owner_name = "player"


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity = input * MOVE_SPEED
	move_and_slide()
	_update_nearby()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		_try_interact()


# --- Interaction -------------------------------------------------------------


func _update_nearby() -> void:
	for area in get_tree().get_nodes_in_group("interactables"):
		var interactable := area as InteractableComponent
		if interactable != null and interactable.in_range_of(global_position):
			if not _nearby_interactables.has(interactable):
				_nearby_interactables.append(interactable)
	# Prune out-of-range entries.
	_nearby_interactables = _nearby_interactables.filter(
		func(i: InteractableComponent) -> bool: return i.in_range_of(global_position))


## Nearest interactable in range, or null.
func get_current_interactable() -> InteractableComponent:
	var nearest: InteractableComponent = null
	var best := INF
	for i in _nearby_interactables:
		var d: float = global_position.distance_to(i.global_position)
		if d < best:
			best = d
			nearest = i
	return nearest


func _try_interact() -> void:
	var target := get_current_interactable()
	if target != null:
		target.try_interact(self)


# --- Stamina --------------------------------------------------------------------


func can_spend_stamina(amount: float) -> bool:
	return stamina >= amount


func spend_stamina(amount: float) -> void:
	stamina = maxf(0.0, stamina - amount)


func restore_stamina_to_full() -> void:
	stamina = max_stamina


# --- Persistence --------------------------------------------------------------------


func serialize() -> Dictionary:
	return {
		"position": [global_position.x, global_position.y],
		"stamina": stamina,
		"max_stamina": max_stamina,
		"tool_power": tool_power,
		"inventory": inventory.serialize(),
	}


func deserialize(data: Dictionary) -> void:
	var pos: Array = data.get("position", [global_position.x, global_position.y])
	global_position = Vector2(float(pos[0]), float(pos[1]))
	stamina = float(data.get("stamina", max_stamina))
	max_stamina = float(data.get("max_stamina", max_stamina))
	tool_power = float(data.get("tool_power", tool_power))
	inventory.deserialize(data.get("inventory", {}))
