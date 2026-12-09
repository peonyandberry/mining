
extends Node

## Controlled tick-based clock (autoload: TimeManager).
##
## All duration math uses integer in-game minutes ("ticks"); _process only
## converts real time into ticks, so machines and economy stay consistent
## across scene changes and off-screen periods. Use advance_minutes() /
## sleep_until_next_day() for level transitions and sleeping.

const MINUTES_PER_HOUR := 60
const HOURS_PER_DAY := 24
const MINUTES_PER_DAY := MINUTES_PER_HOUR * HOURS_PER_DAY
## Real seconds per in-game minute at 1x speed (0.5 => 2 game-min per sec).
const SECONDS_PER_MINUTE := 0.5

var total_minutes: int = 8 * MINUTES_PER_HOUR  # day 1 starts at 08:00
var time_scale: float = 1.0
var is_paused: bool = false

# Real seconds accumulated toward the next in-game minute.
var _accumulator: float = 0.0


func _ready() -> void:
	_emit_tick()


func _process(delta: float) -> void:
	if is_paused:
		return
	_accumulator += delta * time_scale / SECONDS_PER_MINUTE
	while _accumulator >= 1.0:
		_accumulator -= 1.0
		_advance_one_minute()


# --- Core tick ----------------------------------------------------------------


func _advance_one_minute() -> void:
	var prev_day := day
	total_minutes += 1
	if total_minutes % MINUTES_PER_DAY == 0:
		_bus().day_ended.emit(prev_day)
		_bus().day_started.emit(day)
	elif total_minutes % MINUTES_PER_HOUR == 0:
		_bus().hour_passed.emit(day, hour)
	_bus().minute_tick.emit(total_minutes, day, hour, minute)


## Fast-forward N in-game minutes (level transitions, catch-up, tests).
## Emits every intermediate tick so machines/prices process elapsed time.
func advance_minutes(minutes: int) -> void:
	for _i in minutes:
		_advance_one_minute()


## Sleep: jump to 08:00 of the next day, restoring the daily routine.
func sleep_until_next_day() -> void:
	var next_day_start := day * MINUTES_PER_DAY  # 00:00 of the next day
	advance_minutes(next_day_start + 8 * MINUTES_PER_HOUR - total_minutes)


# --- Queries -----------------------------------------------------------------


func get_day() -> int:
	return day


func get_hour() -> int:
	return hour


func get_minute() -> int:
	return minute


func time_string() -> String:
	return "%02d:%02d" % [hour, minute]


# Backing computed properties keep call sites terse and strongly typed.
var day: int:
	get: return int(total_minutes / MINUTES_PER_DAY) + 1
var hour: int:
	get: return int(total_minutes % MINUTES_PER_DAY / MINUTES_PER_HOUR)
var minute: int:
	get: return int(total_minutes % MINUTES_PER_DAY % MINUTES_PER_HOUR)


func _emit_tick() -> void:
	_bus().minute_tick.emit(total_minutes, day, hour, minute)


# --- Persistence ---------------------------------------------------------------


## Explicit setters for save/load (regular play only mutates via ticking).
func set_total_minutes(value: int) -> void:
	total_minutes = maxi(0, value)
	_accumulator = 0.0


func serialize() -> Dictionary:
	return {"total_minutes": total_minutes}


func deserialize(data: Dictionary) -> void:
	set_total_minutes(int(data.get("total_minutes", 8 * MINUTES_PER_HOUR)))
	_emit_tick()


## Runtime-resolved signal bus (autoload identifiers are not compile-time
## visible in `--script` runs).
func _bus() -> Node:
	return get_node_or_null("/root/EventBus")
