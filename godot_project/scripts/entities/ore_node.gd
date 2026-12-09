class_name OreNode
extends StaticBody2D

## A mineable rock node. Composes InteractableComponent (player finds it via
## E/Space) and DurabilityComponent (hardness-derived HP). Stats come from
## the Phase-1 JSON DB via _economymanager().get_item(item_id).

signal harvested(ore: OreNode, yielded_qty: int)

## Item id from items_db.json (e.g. "copper_ore", "iron_ore", "gold_ore").
@export var item_id: String = "copper_ore"
## Floor this node belongs to (0 = surface, 1..3 = mine floors).
@export var floor_index: int = 1

@onready var durability: DurabilityComponent = $Durability
@onready var interactable: InteractableComponent = $Interactable

## Set when mined out; restored the next day / floor reset.
var harvested_flag: bool = false

## Mining progress accumulated from the player's last hit (0..hardness).
var _progress: float = 0.0

@onready var _sprite: Polygon2D = $Visual


func _ready() -> void:
	add_to_group("ore_nodes")
	interactable.add_to_group("interactables")
	interactable.prompt_text = "Mine %s" % _item_name()
	interactable.interacted.connect(_on_interacted)
	durability.setup(_hardness() * 10.0)
	#-depletion path is driven by _on_interacted; no separate handler needed.
	interactable.enabled = false if harvested_flag else true
	_refresh_visual()


func _item_def() -> Dictionary:
	return _economymanager().get_item(item_id)


func _item_name() -> String:
	return String(_item_def().get("name", item_id))


func _hardness() -> float:
	return float(_item_def().get("hardness", 1.0))


func _mine_minutes() -> float:
	return float(_item_def().get("mine_time_minutes", 1.0))


func _stamina_cost() -> float:
	return float(_item_def().get("stamina_cost", 2.0))


# --- Mining -------------------------------------------------------------------


func _on_interacted(player: Node) -> void:
	if harvested_flag:
		return
	var p := player as Player
	if p == null:
		return
	if not p.can_spend_stamina(_stamina_cost()):
		get_tree().call_group("hud", "show_toast", "Too tired - rest at the bed!")
		return

	# Each swing costs stamina and advances in-game time.
	p.spend_stamina(_stamina_cost())
	_timemanager().advance_minutes(int(ceil(_mine_minutes())))
	p.tool_power = maxf(0.5, p.tool_power)

	_progress += p.tool_power
	durability.apply_damage(p.tool_power)
	_refresh_visual()

	if durability.is_depleted():
		_deplete(p)


func _deplete(player: Player) -> void:
	harvested_flag = true
	interactable.enabled = false
	# Random 1-2 units of ore into the player's inventory.
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var qty := rng.randi_range(1, 2)
	var added: int = player.inventory.add_item(item_id, qty)
	if added < qty:
		get_tree().call_group("hud", "show_toast", "Inventory full! %dx %s lost" % [qty - added, _item_name()])
	harvested.emit(self, added)
	get_tree().call_group("hud", "show_toast", "+%dx %s" % [added, _item_name()])
	_refresh_visual()


## Reset for a new day: rocks replenish.
func reset_for_new_day() -> void:
	harvested_flag = false
	_progress = 0.0
	durability.setup(_hardness() * 10.0)
	interactable.enabled = true
	_refresh_visual()


func _refresh_visual() -> void:
	if _sprite == null:
		return
	if harvested_flag:
		_sprite.color = Color(0.16, 0.14, 0.12)  # depleted husk
		_sprite.scale = Vector2(0.6, 0.6)
	else:
		var t := durability.ratio()
		var tint: Color = _ore_tint()
		_sprite.color = Color(tint.r * t, tint.g * t, tint.b * t)


func _ore_tint() -> Color:
	match item_id:
		"copper_ore":
			return Color(0.85, 0.5, 0.3)
		"iron_ore":
			return Color(0.7, 0.7, 0.75)
		"gold_ore":
			return Color(0.95, 0.8, 0.25)
		"coal":
			return Color(0.15, 0.15, 0.17)
	return Color(0.5, 0.45, 0.4)


# --- Persistence ------------------------------------------------------------------


func serialize() -> Dictionary:
	return {
		"item_id": item_id,
		"floor_index": floor_index,
		"position": [global_position.x, global_position.y],
		"harvested": harvested_flag,
		"durability": durability.serialize(),
	}


func deserialize(data: Dictionary) -> void:
	item_id = String(data.get("item_id", item_id))
	harvested_flag = bool(data.get("harvested", false))
	var pos: Array = data.get("position", [global_position.x, global_position.y])
	global_position = Vector2(float(pos[0]), float(pos[1]))
	durability.deserialize(data.get("durability", {}))
	interactable.enabled = not harvested_flag
	_refresh_visual()

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _timemanager() -> Node:
	return get_node_or_null("/root/TimeManager")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _economymanager() -> Node:
	return get_node_or_null("/root/EconomyManager")
