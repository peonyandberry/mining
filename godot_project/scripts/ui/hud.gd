class_name HUD
extends CanvasLayer

## Top bar: day, clock, stamina, coins. Listens only to EventBus.

@onready var labels := {
	"day": $Margin/TopBar/DayLabel,
	"time": $Margin/TopBar/TimeLabel,
	"stamina": $Margin/TopBar/StaminaLabel,
	"message": $Margin/Bottom/MessageLabel,
}

var _message_timer: Timer


func _ready() -> void:
	add_to_group("hud")
	EventBus.day_started.connect(_on_day)
	EventBus.minute_ticked.connect(func(_m: int) -> void: _refresh_clock())
	EventBus.day_started.connect(func(_d: int) -> void: flash_message("A new day begins."))
	_message_timer = Timer.new()
	_message_timer.wait_time = 2.5
	_message_timer.one_shot = true
	_message_timer.timeout.connect(func() -> void: labels["message"].text = "")
	add_child(_message_timer)
	_refresh_clock()


func _on_day(day: int) -> void:
	labels["day"].text = "Day %d" % day


func _refresh_clock() -> void:
	labels["time"].text = TimeManager.time_string()
	var player := _find_player()
	if player != null:
		labels["stamina"].text = "Stamina %d%%" % int(player.stamina / player.max_stamina * 100.0)


func flash_message(text: String) -> void:
	labels["message"].text = text
	_message_timer.start()


func _find_player() -> Player:
	var nodes := get_tree().get_nodes_in_group("saveable")
	for node in nodes:
		if node is Player:
			return node
	return null
