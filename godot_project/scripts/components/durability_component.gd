class_name DurabilityComponent
extends Node

## Finite durability for tools and mineable rock nodes (composition component).

signal durability_changed(current: int, maximum: int)
signal broken()

@export var max_durability: int = 100
var current: int
var _broken: bool = false


func _ready() -> void:
	current = max_durability


func setup(starting: int) -> void:
	max_durability = maxi(1, starting)
	current = max_durability
	_broken = false
	durability_changed.emit(current, max_durability)


func apply_damage(amount: float) -> int:
	## Returns durability after damage; emits `broken` once when it hits 0.
	if _broken or amount <= 0.0:
		return current
	current = maxi(0, current - int(ceil(amount)))
	durability_changed.emit(current, max_durability)
	if current == 0:
		_broken = true
		broken.emit()
	return current


func is_broken() -> bool:
	return _broken


func repair_to_full() -> void:
	_broken = false
	current = max_durability
	durability_changed.emit(current, max_durability)


func ratio() -> float:
	return float(current) / float(max_durability)


# --- Persistence -----------------------------------------------------------------


func serialize() -> Dictionary:
	return {"max": max_durability, "current": current}


func deserialize(data: Dictionary) -> void:
	max_durability = int(data.get("max", max_durability))
	current = int(data.get("current", max_durability))
	_broken = current <= 0
	durability_changed.emit(current, max_durability)
