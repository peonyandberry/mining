class_name MineZone
extends Node2D

## Underground mine floor container: spawns ore nodes with depth-weighted
## loot and tracks rock state for save/load + daily reset.
## Floor weights (per spec): deeper floors spawn more Iron and Gold.

const OreScene := preload("res://scenes/entities/ore_node.tscn")

## Per-floor spawn tables: item_id -> weight.
const FLOOR_WEIGHTS := {
	1: {"copper_ore": 10.0, "coal": 6.0, "iron_ore": 3.0, "gold_ore": 0.4},
	2: {"copper_ore": 6.0, "coal": 6.0, "iron_ore": 8.0, "gold_ore": 2.0},
	3: {"coal": 4.0, "iron_ore": 8.0, "gold_ore": 6.0},
}

@export var floor_index: int = 1
@export var rock_count: int = 10
@export var spawn_area: Rect2 = Rect2(-420, -260, 840, 520)

## Spawned ore nodes, position-keyed for stable save/load.
var _nodes: Dictionary = {}


func _ready() -> void:
	if _nodes.is_empty():
		generate()


func generate() -> void:
	var weights: Dictionary = FLOOR_WEIGHTS.get(floor_index, FLOOR_WEIGHTS[1])
	var ids: Array = weights.keys()
	var vals: Array = weights.values()
	var total := 0.0
	for v: Variant in vals:
		total += float(v)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in rock_count:
		var roll := rng.randf() * total
		var chosen := String(ids[ids.size() - 1])
		for j in ids.size():
			roll -= float(vals[j])
			if roll <= 0.0:
				chosen = String(ids[j])
				break
		var grid_x := spawn_area.size.x / 5.0
		var grid_y := spawn_area.size.y / 2.0
		var col := i % 5
		var row := i / 5
		var pos := spawn_area.position + Vector2(
			col * grid_x + rng.randf_range(20.0, grid_x - 20.0),
			row * grid_y + rng.randf_range(20.0, grid_y - 20.0))
		spawn_ore(pos, chosen)


func spawn_ore(pos: Vector2, ore_item_id: String) -> OreNode:
	var node: OreNode = OreScene.instantiate()
	node.position = pos
	node.item_id = ore_item_id
	node.floor_index = floor_index
	add_child(node)
	node.harvested.connect(_on_harvested)
	_nodes[_key(pos)] = node
	return node


func _key(pos: Vector2) -> String:
	return "%d,%d" % [int(pos.x), int(pos.y)]


func _on_harvested(_ore: OreNode, _qty: int) -> void:
	pass  # state lives on the node; serialize reads harvested_flag


## Reset all rocks on this floor for a new day.
func reset_for_new_day() -> void:
	for node: OreNode in get_children().filter(func(c: Node) -> bool: return c is OreNode):
		node.reset_for_new_day()


# --- Persistence ----------------------------------------------------------------


func serialize() -> Dictionary:
	var rocks: Array = []
	for node: OreNode in get_children().filter(func(c: Node) -> bool: return c is OreNode):
		rocks.append(node.serialize())
	return {"floor_index": floor_index, "rocks": rocks}


func deserialize(data: Dictionary) -> void:
	for child in get_children().filter(func(c: Node) -> bool: return c is OreNode):
		child.queue_free()
	_nodes.clear()
	floor_index = int(data.get("floor_index", floor_index))
	var rocks: Array = data.get("rocks", [])
	if rocks.is_empty():
		generate()
		return
	for entry: Dictionary in rocks:
		var pos_arr: Array = entry.get("position", [0, 0])
		var node := spawn_ore(Vector2(float(pos_arr[0]), float(pos_arr[1])), String(entry.get("item_id", "copper_ore")))
		node.deserialize(entry)
