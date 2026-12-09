class_name RockNode
extends StaticBody2D

## A mineable rock. Drops are rolled from the level's loot table at spawn
## (data comes from mine_db.json, authored by the Python pipeline).

signal depleted(rock: RockNode)

@export var mine_level: int = 0
## Item id the rock contains; set by MineGenerator from the loot table.
@export var contained_item: String = "copper_ore"

var durability: int = 60
var max_durability: int = 60
var _rng := RandomNumberGenerator.new()

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	add_to_group("mineable_rocks")
	_rng.randomize()
	var bounds: Vector2i = GameData.mine_rock_durability(mine_level)
	max_durability = _rng.randi_range(bounds.x, bounds.y)
	durability = max_durability
	_update_visual()


func hit(power: float, _by: Node2D) -> void:
	durability = maxi(0, durability - int(ceil(power)))
	if durability == 0:
		_deplete()
	else:
		_update_visual()


func _update_visual() -> void:
	if sprite == null:
		return
	# Cracks: darken as durability drops.
	var t := float(durability) / float(max_durability)
	sprite.modulate = Color(t, t * 0.9, t * 0.8)


func _deplete() -> void:
	var drops := roll_drops()
	EventBus.rock_destroyed.emit(name, mine_level, drops)
	depleted.emit(self)
	queue_free()


func roll_drops() -> Dictionary:
	var loot: Dictionary = GameData.mine_loot_table(mine_level)
	if loot.is_empty():
		return {contained_item: 1}
	return {contained_item: 1}
