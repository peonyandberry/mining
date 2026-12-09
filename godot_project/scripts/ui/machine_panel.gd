extends CanvasLayer

## Machine panel: shows the selected machine's recipes (from recipes_db.json),
## starts batches pulling inputs from the player's inventory, displays live
## progress % + remaining game minutes, and collects finished bars.

@onready var title_label: Label = $Panel/VBox/TitleLabel
@onready var status_label: Label = $Panel/VBox/StatusLabel
@onready var recipe_list: ItemList = $Panel/VBox/RecipeList
@onready var start_btn: Button = $Panel/VBox/Buttons/StartButton
@onready var collect_btn: Button = $Panel/VBox/Buttons/CollectButton
@onready var close_btn: Button = $Panel/VBox/Buttons/CloseButton

var _machine: SmeltingMachine = null
var _player: Player = null
var _open := false


func _ready() -> void:
	add_to_group("machine_panel")
	visible = false
	recipe_list.item_selected.connect(func(_i: int) -> void: _refresh_recipes())
	start_btn.pressed.connect(_on_start)
	collect_btn.pressed.connect(_on_collect)
	close_btn.pressed.connect(close)
	_bus().machine_completed.connect(_on_machine_completed)


func open_for(machine: SmeltingMachine, player: Player) -> void:
	_machine = machine
	_player = player
	_open = true
	visible = true
	title_label.text = machine.machine_id.capitalize()
	_refresh_recipes()
	_refresh_status()


func close() -> void:
	_open = false
	visible = false
	_machine = null


func _unhandled_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_panel"):
		close()


func _process(_delta: float) -> void:
	if _open and _machine != null:
		_refresh_status()


func _refresh_recipes() -> void:
	recipe_list.clear()
	if _machine == null:
		return
	for recipe: Dictionary in _machine.available_recipes():
		var inputs: Array = recipe.get("inputs", [])
		var parts: Array[String] = []
		var missing := false
		for ingredient: Dictionary in inputs:
			var item_id := String(ingredient["item_id"])
			var qty := int(ingredient["quantity"])
			var have := _player.inventory.count(item_id) if _player != null else 0
			parts.append("%dx %s (%d)" % [qty, item_id, have])
			if have < qty:
				missing = true
		var marker := " [MISSING]" if missing else ""
		recipe_list.add_item("%s  |  %s%s" % [recipe.get("id"), " + ".join(parts), marker])
		recipe_list.set_item_metadata(recipe_list.item_count - 1, recipe.get("id"))


func _selected_recipe_id() -> String:
	var selected := recipe_list.get_selected_items()
	if selected.is_empty():
		return ""
	return String(recipe_list.get_item_metadata(selected[0]))


func _on_start() -> void:
	if _machine == null or _player == null:
		return
	var recipe_id := _selected_recipe_id()
	if recipe_id.is_empty():
		_flash("Select a recipe first.")
		return
	var recipe: Dictionary = _economymanager().get_recipe(recipe_id)
	var required := ProcessorComponent.required_inputs(recipe)
	if not _player.inventory.has_items(required):
		_flash("Missing inputs in your inventory.")
		_refresh_recipes()
		return
	# Pull inputs from the player into the machine, then start the batch.
	for item_id: String in required:
		_player.inventory.transfer_to(_machine.machine_inventory, item_id, int(required[item_id]))
	if _machine.processor.start_recipe(recipe_id):
		_flash("Batch started - finish at minute %d." % _machine.processor.finish_at_minute)
	else:
		# Return inputs if the machine refused (busy etc.).
		for item_id: String in required:
			_machine.machine_inventory.transfer_to(_player.inventory, item_id, int(required[item_id]))
		_flash("Machine refused the batch (busy?).")
	_refresh_recipes()
	_refresh_status()


func _on_collect() -> void:
	if _machine == null or _player == null:
		return
	var collected := _machine.processor.collect_output(_player.inventory)
	if collected.is_empty():
		_flash("Nothing to collect.")
	else:
		var parts: Array[String] = []
		for item_id: String in collected:
			parts.append("%dx %s" % [collected[item_id], item_id])
		_flash("Collected: %s" % ", ".join(parts))
	_refresh_status()


func _on_machine_completed(machine_id: String, output_item_id: String, output_qty: int) -> void:
	if _open and _machine != null and _machine.machine_id == machine_id:
		_flash("Batch done: %dx %s" % [output_qty, output_item_id])


func _refresh_status() -> void:
	if _machine == null:
		return
	status_label.text = _machine.status_text()


func _flash(text: String) -> void:
	status_label.text = text


func _bus() -> Node:
	return get_node_or_null("/root/EventBus")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _economymanager() -> Node:
	return get_node_or_null("/root/EconomyManager")
