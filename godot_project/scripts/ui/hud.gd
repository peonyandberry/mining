extends CanvasLayer

## HUD: Day, clock, cash, stamina bar, zone/floor, compact inventory readout,
## F5/F9 save-load toast feedback, and the interaction prompt ([E] ...).

@onready var day_label: Label = $Margin/TopBar/DayLabel
@onready var clock_label: Label = $Margin/TopBar/ClockLabel
@onready var cash_label: Label = $Margin/TopBar/CashLabel
@onready var zone_label: Label = $Margin/TopBar/ZoneLabel
@onready var stamina_bar: ProgressBar = $Margin/BottomLeft/StaminaRow/StaminaBar
@onready var stamina_label: Label = $Margin/BottomLeft/StaminaRow/StaminaLabel
@onready var inventory_label: Label = $Margin/BottomLeft/InventoryLabel
@onready var prompt_label: Label = $Margin/BottomCenter/PromptLabel
@onready var toast_label: Label = $Margin/TopCenter/ToastLabel

var _toast_timer: Timer
var _player: Player


func _ready() -> void:
	add_to_group("hud")
	_toast_timer = Timer.new()
	_toast_timer.wait_time = 2.5
	_toast_timer.one_shot = true
	_toast_timer.timeout.connect(func() -> void: toast_label.visible = false)
	add_child(_toast_timer)

	_bus().minute_tick.connect(_on_minute_tick)
	_bus().cash_changed.connect(_on_cash_changed)
	_bus().inventory_changed.connect(func(_owner: String) -> void: _refresh_inventory())
	_bus().item_sold.connect(_on_item_sold)
	_refresh_inventory()
	_on_cash_changed(_economymanager().cash)


func _process(_delta: float) -> void:
	# Interaction prompt is per-frame cheap (single nearest check).
	if _player == null or not is_instance_valid(_player):
		_player = _find_player()
		return
	var target := _player.get_current_interactable()
	if target != null and target.enabled:
		prompt_label.text = "[E] %s" % target.prompt_text
		prompt_label.visible = true
	else:
		prompt_label.visible = false
	var ratio := _player.stamina / maxf(1.0, _player.max_stamina)
	stamina_bar.value = ratio * 100.0
	stamina_label.text = "Stamina %d/%d" % [int(_player.stamina), int(_player.max_stamina)]


func _on_minute_tick(total_minutes: int, day: int, hour: int, minute: int) -> void:
	day_label.text = "Day %d" % day
	clock_label.text = "%02d:%02d" % [hour, minute]


func _on_cash_changed(new_cash: float) -> void:
	cash_label.text = "%.2f c" % new_cash


func _on_item_sold(item_id: String, quantity: int, unit_price: float, total: float) -> void:
	show_toast("Sold %dx %s for %.2f c (%.2f each)" % [quantity, item_id, total, unit_price])


func set_zone(zone: String) -> void:
	var label := "Surface Base"
	if zone.begins_with("mine_"):
		label = "Mine Floor %s" % zone.substr(5)
	zone_label.text = label


func show_toast(text: String) -> void:
	toast_label.text = text
	toast_label.visible = true
	_toast_timer.start()


func _refresh_inventory() -> void:
	var player := _player if _player != null else _find_player()
	if player == null:
		inventory_label.text = "Inventory: (no player)"
		return
	var parts: Array[String] = []
	for item_id: String in player.inventory.items:
		parts.append("%dx %s" % [player.inventory.items[item_id], item_id])
	inventory_label.text = "Inventory [%d/%d slots]: %s" % [
		player.inventory.get_used_slots(), player.inventory.capacity_slots,
		", ".join(parts) if not parts.is_empty() else "empty"]


func _find_player() -> Player:
	for node in get_tree().get_nodes_in_group("main_world"):
		var main := node as Node2D
		if main != null and "player" in main:
			return main.get("player")
	return null


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_save"):
		var ok: bool = _savemanager().save_game()
		show_toast("Game saved" if ok else "Save failed!")
	elif event.is_action_pressed("ui_load"):
		var ok: bool = _savemanager().load_game()
		show_toast("Game loaded" if ok else "No save found")


func _bus() -> Node:
	return get_node_or_null("/root/EventBus")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _economymanager() -> Node:
	return get_node_or_null("/root/EconomyManager")

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _savemanager() -> Node:
	return get_node_or_null("/root/SaveManager")
