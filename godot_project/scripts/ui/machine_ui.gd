class_name MachineUI
extends CanvasLayer

## Refinery panel: shows recipes for the machine's kind, starts batches and
## collects finished output. The ProcessorComponent does all timing math.

@onready var recipe_list: ItemList = $Panel/VBox/RecipeList
@onready var status_label: Label = $Panel/VBox/StatusLabel
@onready var start_btn: Button = $Panel/VBox/Buttons/StartButton
@onready var collect_btn: Button = $Panel/VBox/Buttons/CollectButton
@onready var close_btn: Button = $Panel/VBox/Buttons/CloseButton

var _machine: RefineryMachine = null
var _open := false


func _ready() -> void:
	add_to_group("machine_ui")
	visible = false
	recipe_list.item_selected.connect(func(_i: int) -> void: _refresh_status())
	start_btn.pressed.connect(_on_start)
	collect_btn.pressed.connect(_on_collect)
	close_btn.pressed.connect(close)
	EventBus.machine_batch_finished.connect(_on_batch_finished)


func open_for(machine: RefineryMachine) -> void:
	_machine = machine
	_open = true
	visible = true
	_rebuild()


func close() -> void:
	_open = false
	visible = false
	_machine = null


func _unhandled_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_cancel"):
		close()


func _rebuild() -> void:
	if _machine == null:
		return
	recipe_list.clear()
	for recipe: Dictionary in GameData.recipes_for_refinery(_machine.machine_kind):
		var inputs: Dictionary = recipe.get("inputs", {})
		var parts: Array[String] = []
		for item_id: String in inputs:
			parts.append("%dx %s" % [inputs[item_id], GameData.item_name(item_id)])
		recipe_list.add_item("%s  [%s]" % [recipe.get("name"), " + ".join(parts)])
		recipe_list.set_item_metadata(recipe_list.item_count - 1, recipe.get("id"))
	_refresh_status()


func _selected_recipe_id() -> String:
	var selected := recipe_list.get_selected_items()
	if selected.is_empty() or _machine == null:
		return ""
	return String(recipe_list.get_item_metadata(selected[0]))


func _on_start() -> void:
	if _machine == null:
		return
	var recipe_id := _selected_recipe_id()
	if recipe_id.is_empty():
		status_label.text = "Select a recipe first."
		return
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	var player := _find_player()
	if player == null:
		return
	if not player.inventory.consume(recipe.get("inputs", {})):
		status_label.text = "Missing inputs!"
		return
	_machine.processor.start_batch(recipe_id)
	_refresh_status()


func _on_collect() -> void:
	if _machine == null:
		return
	var collected := _machine.processor.collect_output()
	if collected.is_empty():
		status_label.text = "Nothing to collect."
		return
	var player := _find_player()
	if player == null:
		return
	var parts: Array[String] = []
	for item_id: String in collected:
		player.inventory.add_item(item_id, int(collected[item_id]))
		parts.append("%dx %s" % [collected[item_id], GameData.item_name(item_id)])
	status_label.text = "Collected: %s" % ", ".join(parts)
	_refresh_status()


func _on_batch_finished(machine_id: String, _recipe_id: String, item_id: String, qty: int) -> void:
	if _machine != null and _machine.processor.machine_id == machine_id:
		status_label.text = "Finished: %dx %s" % [qty, GameData.item_name(item_id)]
		_refresh_status()


func _refresh_status() -> void:
	if _machine == null:
		return
	var processor := _machine.processor
	if processor.queue_size() == 0 and processor.output_storage.is_empty():
		status_label.text = "Idle."
	else:
		status_label.text = "Progress %d%%, queue %d, output %d kinds" % [
			int(processor.progress_ratio() * 100.0),
			processor.queue_size(),
			processor.output_storage.size()]


func _find_player() -> Player:
	for node in get_tree().get_nodes_in_group("saveable"):
		if node is Player:
			return node
	return null
