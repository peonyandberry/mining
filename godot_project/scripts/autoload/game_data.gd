class_name GameData
extends Node

## Static database access (autoload: GameData).
## Loads the JSON databases exported by python_tools/data_pipeline/export.py
## and provides typed lookups. The Python pipeline is the single source of
## truth; this node never invents balance numbers.

const ITEMS_PATH := "res://data/items_db.json"
const RECIPES_PATH := "res://data/recipes_db.json"
const MINE_PATH := "res://data/mine_db.json"

var items: Dictionary = {}
var recipes: Dictionary = {}
var mine_levels: Dictionary = {}


func _ready() -> void:
	items = _load_json(ITEMS_PATH)
	recipes = _load_json(RECIPES_PATH)
	mine_levels = _load_json(MINE_PATH).get("levels", {})


func _load_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("GameData: cannot open %s (err %d)" % [path, FileAccess.get_open_error()])
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("GameData: invalid JSON in %s" % path)
		return {}
	return parsed


# --- Item lookups ------------------------------------------------------------


func get_item(item_id: String) -> Dictionary:
	return items.get(item_id, {})


func item_name(item_id: String) -> String:
	return String(get_item(item_id).get("name", item_id))


func item_base_price(item_id: String) -> float:
	return float(get_item(item_id).get("base_price", 0.0))


func items_by_category(category: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: Dictionary in items.values():
		if String(item.get("category")) == category:
			result.append(item)
	return result


# --- Recipe lookups -----------------------------------------------------------


func get_recipe(recipe_id: String) -> Dictionary:
	return recipes.get(recipe_id, {})


func recipes_for_refinery(refinery: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for recipe: Dictionary in recipes.values():
		if String(recipe.get("refinery")) == refinery:
			result.append(recipe)
	return result


# --- Mine data ------------------------------------------------------------------


func mine_loot_table(level: int) -> Dictionary:
	var data: Dictionary = mine_levels.get(str(level), {})
	return data.get("loot_table", {})


func mine_rock_durability(level: int) -> Vector2i:
	var data: Dictionary = mine_levels.get(str(level), {})
	var range_arr: Array = data.get("rock_durability_range", [60, 90])
	return Vector2i(int(range_arr[0]), int(range_arr[1]))
