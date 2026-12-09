class_name MineGenerator
extends Node2D

## Procedurally spawns rock nodes for a mine level using loot tables from
## mine_db.json. Keeps a lightweight registry of alive rocks for persistence.

const RockScene := preload("res://scenes/world/rock_node.tscn")

@export var mine_level: int = 0
@export var rock_count: int = 14
@export var spawn_area: Rect2 = Rect2(-400, -250, 800, 500)

## alive rocks: global_position -> contained_item (for save/load)
var _rocks: Dictionary = {}


func generate() -> void:
	var loot: Dictionary = GameData.mine_loot_table(mine_level)
	if loot.is_empty():
		push_warning("MineGenerator: empty loot table for level %d" % mine_level)
		return
	var ids: Array = loot.keys()
	var weights: Array = loot.values()
	for i in rock_count:
		var item_id := String(ids[_weighted_index(weights)])
		var pos := _random_position(i)
		spawn_rock(pos, item_id)


func _weighted_index(weights: Array) -> int:
	var total := 0.0
	for w: Variant in weights:
		total += float(w)
	var roll := randf() * total
	for i in weights.size():
		roll -= float(weights[i])
		if roll <= 0.0:
			return i
	return weights.size() - 1


func _random_position(index: int) -> Vector2:
	# Deterministic-ish spread with jitter so rocks don't overlap.
	var grid_x := spawn_area.size.x / 7.0
	var grid_y := spawn_area.size.y / 3.0
	var col := index % 7
	var row := index / 7
	return spawn_area.position + Vector2(
		col * grid_x + randf_range(8.0, grid_x - 8.0),
		row * grid_y + randf_range(8.0, grid_y - 8.0))


func spawn_rock(pos: Vector2, item_id: String) -> RockNode:
	var rock: RockNode = RockScene.instantiate()
	rock.position = pos
	rock.mine_level = mine_level
	rock.contained_item = item_id
	add_child(rock)
	rock.depleted.connect(_on_rock_depleted.bind(rock))
	_rocks[str(pos)] = item_id
	return rock


func _on_rock_depleted(rock: RockNode) -> void:
	_rocks.erase(str(rock.position))


func alive_rock_count() -> int:
	return _rocks.size()


# --- Persistence --------------------------------------------------------------


func serialize() -> Dictionary:
	var rocks: Array = []
	for rock in get_children():
		if rock is RockNode:
			rocks.append({"pos": [rock.position.x, rock.position.y], "item": rock.contained_item})
	return {"mine_level": mine_level, "rocks": rocks}


func deserialize(data: Dictionary) -> void:
	for child in get_children():
		if child is RockNode:
			child.queue_free()
	_rocks.clear()
	mine_level = int(data.get("mine_level", mine_level))
	var rocks: Array = data.get("rocks", [])
	if rocks.is_empty():
		generate()
		return
	for entry: Dictionary in rocks:
		var pos: Array = entry.get("pos", [0, 0])
		spawn_rock(Vector2(float(pos[0]), float(pos[1])), String(entry.get("item", "copper_ore")))
