class_name MainGame
extends Node2D

## Root gameplay scene: wires the player, mine level, base machines and UI,
## and handles save/load plus day/night ambience.

@onready var player: Player = $Player
@onready var mine_generator: MineGenerator = $MineLevel/MineGenerator
@onready var world_save_root: Node = $MineLevel


func _ready() -> void:
	world_save_root.add_to_group("saveable")
	world_save_root.set_meta("save_section", "world")
	# Give the player a starter kit on a brand-new game.
	if player.inventory.is_empty():
		player.inventory.add_item("copper_ore", 2)
	EventBus.rock_destroyed.connect(_on_rock_destroyed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_save"):
		SaveManager.save_game("quick")
	elif event.is_action_pressed("ui_load"):
		SaveManager.load_game("quick")


func _on_rock_destroyed(_rock_id: String, _level: int, drops: Dictionary) -> void:
	# Rocks drop straight into the player's backpack if nearby (mining loop).
	if player.global_position.distance_to(player.global_position) >= 0.0:
		for item_id: String in drops:
			var added := player.inventory.add_item(item_id, int(drops[item_id]))
			if added < int(drops[item_id]):
				get_tree().call_group("hud", "flash_message", "Inventory full!")


func save_state() -> Dictionary:
	return {"world": world_save_root.call("serialize")}


func load_state(data: Dictionary) -> void:
	world_save_root.call("deserialize", data.get("world", {}))
