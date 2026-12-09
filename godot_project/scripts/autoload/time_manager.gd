class_name TimeManager
extends Node

## Controlled clock (autoload: TimeManager).
##
## IMPORTANT: all duration math uses integer game-minutes ("ticks"), never
## raw _process(delta). _process only advances real->game minute accumulation,
## so machines and economy stay consistent even across scene changes, mine
## level transitions, or when the game window loses focus (with catch-up).

signal _dummy  # keeps GDScript happy; real signals live on EventBus

const MINUTES_PER_HOUR := 60
const HOURS_PER_DAY := 24
const MINUTES_PER_DAY := MINUTES_PER_HOUR * HOURS_PER_DAY
## Real-world seconds per in-game minute at 1x speed.
const SECONDS_PER_MINUTE := 0.5

## Game state -----------------------------------------------------------
var total_minutes: int = 8 * MINUTES_PER_HOUR  # start at 08:00, day 1
var time_scale: float = 1.0
var paused: bool = false

## Real seconds accumulated toward the next game-minute.
var _accumulator: float = 0.0

var _last_minute_of_day: int
var _last_hour: int
var _last_day: int


func _ready() -> void:
	_last_minute_of_day = current_minute_of_day()
	_last_hour = current_hour()
	_last_day = current_day()


func _process(delta: float) -> void:
	if paused:
		return
	_accumulator += delta * time_scale / SECONDS_PER_MINUTE
	while _accumulator >= 1.0:
		_accumulator -= 1.0
		_advance_one_minute()


func _advance_one_minute() -> void:
	total_minutes += 1
	var minute_of_day := current_minute_of_day()
	if minute_of_day != _last_minute_of_day:
		_last_minute_of_day = minute_of_day
		EventBus.minute_ticked.emit(minute_of_day)
	var hour := current_hour()
	if hour != _last_hour:
		_last_hour = hour
		EventBus.hour_ticked.emit(hour)
	var day := current_day()
	if day != _last_day:
		EventBus.day_ended.emit(_last_day)
		_last_day = day
		EventBus.day_started.emit(day)


# --- Queries ------------------------------------------------------------


func current_day() -> int:
	return int(total_minutes / MINUTES_PER_DAY) + 1


func current_hour() -> int:
	return int(total_minutes % MINUTES_PER_DAY / MINUTES_PER_HOUR)


func current_minute_of_day() -> int:
	return int(total_minutes % MINUTES_PER_DAY)


func current_minute() -> int:
	return current_minute_of_day() % MINUTES_PER_HOUR


func time_string() -> String:
	return "%02d:%02d" % [current_hour(), current_minute()]


## A tick is a unique absolute game-minute id; machines schedule against it.
func now_tick() -> int:
	return total_minutes


## Elapsed game-minutes between two ticks, even if the clock kept running
## while the player was elsewhere (off-screen catch-up).
func elapsed_minutes(since_tick: int) -> int:
	return max(0, total_minutes - since_tick)


func advance_minutes(minutes: int) -> void:
	## Fast-forward (sleep-to-next-day, catch-up after loading a save).
	for _i in minutes:
		_advance_one_minute()


# --- Persistence ------------------------------------------------------------


func serialize() -> Dictionary:
	return {"total_minutes": total_minutes, "time_scale": time_scale}


func deserialize(data: Dictionary) -> void:
	total_minutes = int(data.get("total_minutes", 8 * MINUTES_PER_HOUR))
	time_scale = float(data.get("time_scale", 1.0))
	_last_minute_of_day = current_minute_of_day()
	_last_hour = current_hour()
	_last_day = current_day()
