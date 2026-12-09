extends CanvasLayer

## Market panel: sell items at live dynamic prices (with trend vs base),
## view supply-and-demand shifts, and buy coal (demand side example).

@onready var item_list: ItemList = $Panel/VBox/ItemList
@onready var detail_label: Label = $Panel/VBox/DetailLabel
@onready var sell_one_btn: Button = $Panel/VBox/Buttons/SellOneButton
@onready var sell_all_btn: Button = $Panel/VBox/Buttons/SellAllButton
@onready var buy_coal_btn: Button = $Panel/VBox/Buttons/BuyCoalButton
@onready var close_btn: Button = $Panel/VBox/Buttons/CloseButton
@onready var upgrade_info: Label = $Panel/VBox/UpgradeSection/UpgradeInfoLabel
@onready var upgrade_btn: Button = $Panel/VBox/UpgradeSection/Buttons/UpgradeButton

var _player: Player = null
var _open := false
var _selected_id := ""


func _ready() -> void:
	add_to_group("market_panel")
	visible = false
	item_list.item_selected.connect(_on_item_selected)
	sell_one_btn.pressed.connect(func() -> void: _sell(1))
	sell_all_btn.pressed.connect(_sell_all)
	buy_coal_btn.pressed.connect(_buy_coal)
	close_btn.pressed.connect(close)
	upgrade_btn.pressed.connect(_on_upgrade_pickaxe)


func open(player: Player) -> void:
	_player = player
	_open = true
	visible = true
	_rebuild()
	_refresh_upgrade_info()


## Upgrades section: current tier, next tier stats + cost, affordability.
func _refresh_upgrade_info() -> void:
	if _player == null:
		return
	var tier: Dictionary = _economymanager().get_tool_tier(_player.tool_tier_id)
	var next: Dictionary = _economymanager().get_next_tool_tier(_player.tool_tier_id)
	if next.is_empty():
		upgrade_info.text = "%s (tier %d) - MAX TIER" % [
			String(tier.get("name", "?")), int(tier.get("tier_level", 1))]
		upgrade_btn.disabled = true
		return
	var materials: Array[String] = []
	for material: Dictionary in next.get("required_materials", []):
		materials.append("%dx %s" % [material["quantity"], material["item_id"]])
	upgrade_info.text = "%s (tier %d, power %.1f, stamina -%d%%)
Next: %s - %d c + %s" % [
		String(tier.get("name", "?")), int(tier.get("tier_level", 1)),
		float(tier.get("mining_power", 1.0)),
		int(float(tier.get("stamina_discount", 0.0)) * 100.0),
		String(next.get("name", "?")), int(next.get("upgrade_cost_cash", 0.0)),
		", ".join(materials) if not materials.is_empty() else "no materials"]
	upgrade_btn.disabled = not _economymanager().can_upgrade_tool(
		_player.tool_tier_id, _economymanager().cash, _player.inventory)


func _on_upgrade_pickaxe() -> void:
	if _player == null:
		return
	var new_tier: String = _player.purchase_tool_upgrade()
	if new_tier.is_empty():
		_flash("Upgrade refused - need cash + materials.")
	else:
		var tier: Dictionary = _economymanager().get_tool_tier(new_tier)
		_flash("Upgraded to %s! (power %.1f, stamina -%d%%)" % [
			String(tier.get("name", new_tier)),
			float(tier.get("mining_power", 1.0)),
			int(float(tier.get("stamina_discount", 0.0)) * 100.0)])
	_refresh_upgrade_info()


func close() -> void:
	_open = false
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_panel"):
		close()


func _rebuild() -> void:
	item_list.clear()
	if _player == null:
		return
	for item_id: String in _economymanager().items:
		var def: Dictionary = _economymanager().get_item(item_id)
		var price: float = _economymanager().get_price(item_id)
		var base: float = _economymanager().get_base_price(item_id)
		var trend := "->" if absf(price - base) / maxf(0.01, base) < 0.03 else ("UP" if price > base else "DOWN")
		var owned := _player.inventory.count(item_id)
		item_list.add_item("%-14s  %7.2f c  (%s %+.0f%%)  owned: %d" % [
			String(def.get("name", item_id)), price, trend,
			(price - base) / base * 100.0, owned])
		item_list.set_item_metadata(item_list.item_count - 1, item_id)
	_refresh_detail()


func _on_item_selected(index: int) -> void:
	_selected_id = String(item_list.get_item_metadata(index))
	_refresh_detail()


func _refresh_detail() -> void:
	if _selected_id.is_empty():
		detail_label.text = "Select an item to trade."
		return
	var def: Dictionary = _economymanager().get_item(_selected_id)
	var price: float = _economymanager().get_price(_selected_id)
	var base: float = _economymanager().get_base_price(_selected_id)
	detail_label.text = "%s\nPrice: %.2f c (base %.2f)\nDaily recovery pulls prices back toward base;\nheavy selling pushes them down toward %.0f%% of base." % [
		String(def.get("name", "")), price, base,
		float(def.get("min_price_ratio", 0.6)) * 100.0]


func _sell(quantity: int) -> void:
	if _player == null or _selected_id.is_empty():
		return
	var qty := mini(quantity, _player.inventory.count(_selected_id))
	if qty <= 0:
		_flash("Nothing to sell.")
		return
	_player.inventory.remove_item(_selected_id, qty)
	var total: float = _economymanager().sell_item(_selected_id, qty)
	_flash("Sold %dx %s for %.2f c" % [qty, _selected_id, total])
	_rebuild()


func _sell_all() -> void:
	if _player == null or _selected_id.is_empty():
		return
	_sell(_player.inventory.count(_selected_id))


func _buy_coal() -> void:
	if _player == null:
		return
	var price: float = _economymanager().get_price("coal") * 1.15  # buyer premium
	if _economymanager().cash < price:
		_flash("Not enough cash for coal (%.2f c)." % price)
		return
	var added: int = _player.inventory.add_item("coal", 1)
	if added == 0:
		_flash("Inventory full.")
		return
	_economymanager().add_cash(-price)
	_flash("Bought 1 coal for %.2f c" % price)
	_rebuild()


func _flash(text: String) -> void:
	detail_label.text = text

## Runtime-resolved autoload (identifiers are not compile-time visible in
## `--script` runs).
func _economymanager() -> Node:
	return get_node_or_null("/root/EconomyManager")
