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

@onready var _sprite: Sprite2D = $Sprite

## item_id -> sprite sheet frame (coal=0, copper=1, iron=2, gold=3).
const ORE_FRAMES := {
	"coal": 0,
	"copper_ore": 1,
	"iron_ore": 2,
	"gold_ore": 3,
}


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
	# Tool tiers reduce the effective stamina cost of each swing.
	var swing_cost := p.effective_stamina_cost(_stamina_cost())
	if not p.can_spend_stamina(swing_cost):
		get_tree().call_group("hud", "show_toast", "Too tired - rest at the bed!")
		return

	# Each swing costs discounted stamina and advances in-game time.
	p.spend_stamina(swing_cost)
	_timemanager().advance_minutes(int(ceil(_mine_minutes())))

	# Mining power scales damage; keep the value sane regardless of DB data.
	var power := maxf(0.5, p.tool_power)
	_progress += power
	durability.apply_damage(power)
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
	_sprite.frame = ORE_FRAMES.get(item_id, 1)
	if harvested_flag:
		# Depleted husk: dim + flatten via modulate, frame stays for identity.
		_sprite.modulate = Color(0.35, 0.32, 0.3, 0.85)
	else:
		# Damage darkens the rock gradually as durability drops.
		var t := durability.ratio()
		_sprite.modulate = Color(t, t, t)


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
