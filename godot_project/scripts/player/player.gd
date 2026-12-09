class_name Player
extends CharacterBody2D

## Player controller: movement, stamina, tool durability, mining swings.
## Registered in the "saveable" group (save_section = "player").

@export var move_speed: float = 140.0
@export var max_stamina: float = 100.0
@export var stamina_regen_per_minute: float = 2.5

var stamina: float = 100.0
var mine_level: int = 0

## Equipped tool item id (from items_db.json, category == "tool").
var equipped_tool: String = "pickaxe_bone"

@onready var inventory: InventoryComponent = $InventoryComponent
@onready var tool_durability: DurabilityComponent = $ToolDurability
@onready var interact_zone: InteractableComponent = $InteractableComponent
@onready var sprite: Sprite2D = $Sprite2D

var _swing_cooldown: float = 0.0
var _swing_target: Node2D = null


func _ready() -> void:
	add_to_group("saveable")
	set_meta("save_section", "player")
	stamina = max_stamina
	_apply_tool_stats()
	EventBus.minute_ticked.connect(_on_minute_ticked)


func _apply_tool_stats() -> void:
	var tool: Dictionary = GameData.get_item(equipped_tool)
	if tool.is_empty():
		return
	tool_durability.setup(int(tool.get("max_durability", 100)))


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	velocity = input * move_speed
	move_and_slide()

	if _swing_cooldown > 0.0:
		_swing_cooldown -= delta


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		_try_swing()


# --- Mining -------------------------------------------------------------------


func _try_swing() -> void:
	if _swing_cooldown > 0.0 or tool_durability.is_broken() or stamina < 1.0:
		return
	var target := _nearest_rock()
	if target == null:
		return
	var tool: Dictionary = GameData.get_item(equipped_tool)
	_swing_cooldown = float(tool.get("swing_seconds", 1.0))
	stamina = maxf(0.0, stamina - float(tool.get("stamina_per_swing", 4.0)))
	tool_durability.apply_damage(1.0)
	target.call("hit", float(tool.get("power", 2.0)), self)


func _nearest_rock() -> Node2D:
	var nearest: Node2D = null
	var best := INF
	for rock in get_tree().get_nodes_in_group("mineable_rocks"):
		var dist: float = global_position.distance_to((rock as Node2D).global_position)
		if dist < 36.0 and dist < best:
			best = dist
			nearest = rock
	return nearest


func _on_minute_ticked(_minute: int) -> void:
	stamina = minf(max_stamina, stamina + stamina_regen_per_minute)


func switch_tool(item_id: String) -> void:
	if GameData.get_item(item_id).get("category") == "tool":
		equipped_tool = item_id
		_apply_tool_stats()


# --- Persistence -----------------------------------------------------------------


func serialize() -> Dictionary:
	return {
		"position": [global_position.x, global_position.y],
		"stamina": stamina,
		"mine_level": mine_level,
		"equipped_tool": equipped_tool,
		"tool_durability": tool_durability.serialize(),
		"inventory": inventory.serialize(),
	}


func deserialize(data: Dictionary) -> void:
	var pos: Array = data.get("position", [0, 0])
	global_position = Vector2(float(pos[0]), float(pos[1]))
	stamina = float(data.get("stamina", max_stamina))
	mine_level = int(data.get("mine_level", 0))
	equipped_tool = String(data.get("equipped_tool", equipped_tool))
	_apply_tool_stats()
	tool_durability.deserialize(data.get("tool_durability", {}))
	inventory.deserialize(data.get("inventory", {}))
