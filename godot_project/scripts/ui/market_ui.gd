class_name MarketUI
extends CanvasLayer

## Sell/buy panel. Opens when the player interacts with the MarketStall.
## Prices come from EconomyManager (dynamic), item data from GameData.

@onready var item_list: ItemList = $Panel/VBox/ItemList
@onready var info_label: Label = $Panel/VBox/InfoLabel
@onready var sell_btn: Button = $Panel/VBox/Buttons/SellButton
@onready var buy_btn: Button = $Panel/VBox/Buttons/BuyButton
@onready var close_btn: Button = $Panel/VBox/Buttons/CloseButton

var _open := false
var _selected_id := ""


func _ready() -> void:
	add_to_group("market_ui")
	visible = false
	item_list.item_selected.connect(_on_item_selected)
	sell_btn.pressed.connect(_on_sell)
	buy_btn.pressed.connect(_on_buy)
	close_btn.pressed.connect(close)


func open() -> void:
	_open = true
	visible = true
	_rebuild()


func close() -> void:
	_open = false
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_cancel"):
		close()


func _rebuild() -> void:
	item_list.clear()
	var player := _find_player()
	for item_id: String in GameData.items:
		var item: Dictionary = GameData.get_item(item_id)
		var price := EconomyManager.get_price(item_id)
		var owned := player.inventory.count(item_id) if player != null else 0
		var icon := "sellable" if bool(item.get("sellable", true)) else "tool"
		item_list.add_item("%s  (%s)  %.2f c  x%d" % [item["name"], icon, price, owned])
		item_list.set_item_metadata(item_list.item_count - 1, item_id)


func _on_item_selected(index: int) -> void:
	_selected_id = String(item_list.get_item_metadata(index))
	var price := EconomyManager.get_price(_selected_id)
	var ratio := EconomyManager.price_ratio(_selected_id)
	var trend := "demand up" if ratio > 1.05 else ("oversupplied" if ratio < 0.95 else "stable")
	info_label.text = "%s - %.2f coins (%.0f%% of base, %s)" % [
		GameData.item_name(_selected_id), price, ratio * 100.0, trend]


func _on_sell() -> void:
	var player := _find_player()
	if player == null or _selected_id.is_empty():
		return
	var qty := player.inventory.count(_selected_id)
	if qty == 0:
		flash("Nothing to sell.")
		return
	player.inventory.remove_item(_selected_id, qty)
	var total := EconomyManager.player_sell(_selected_id, qty)
	player.set("coins", float(player.get("coins", 0.0)) + total)
	flash("Sold %dx %s for %.2f coins" % [qty, GameData.item_name(_selected_id), total])
	_rebuild()


func _on_buy() -> void:
	var player := _find_player()
	if player == null or _selected_id.is_empty():
		return
	var qty := 1
	var total := EconomyManager.player_buy(_selected_id, qty)
	var coins := float(player.get("coins", 0.0))
	if coins < total:
		flash("Not enough coins.")
		return
	player.set("coins", coins - total)
	player.inventory.add_item(_selected_id, qty)
	flash("Bought %dx %s for %.2f coins" % [qty, GameData.item_name(_selected_id), total])
	_rebuild()


func flash(text: String) -> void:
	info_label.text = text


func _find_player() -> Player:
	for node in get_tree().get_nodes_in_group("saveable"):
		if node is Player:
			return node
	return null
