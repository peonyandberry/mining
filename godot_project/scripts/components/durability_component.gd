class_name DurabilityComponent
extends Node

## Reusable durability/health for mineable rock nodes and tools.
## Attach as a child; the owner connects to the signals.

signal durability_changed(current: float, max_val: float)
signal depleted()

@export var max_durability: float = 100.0
var current_durability: float
var _depleted: bool = false


func _ready() -> void:
	current_durability = max_durability


func setup(starting: float) -> void:
	max_durability = maxf(1.0, starting)
	current_durability = max_durability
	_depleted = false
	durability_changed.emit(current_durability, max_durability)


## Applies damage; returns durability after the hit.
func apply_damage(amount: float) -> float:
	if _depleted or amount <= 0.0:
		return current_durability
	current_durability = maxf(0.0, current_durability - amount)
	durability_changed.emit(current_durability, max_durability)
	if current_durability <= 0.0:
		_depleted = true
		depleted.emit()
	return current_durability


func is_depleted() -> bool:
	return _depleted


func repair_to_full() -> void:
	_depleted = false
	current_durability = max_durability
	durability_changed.emit(current_durability, max_durability)


func ratio() -> float:
	return current_durability / max_durability if max_durability > 0.0 else 0.0


# --- Persistence ---------------------------------------------------------------


func serialize() -> Dictionary:
	return {"max_durability": max_durability, "current_durability": current_durability}


func deserialize(data: Dictionary) -> void:
	max_durability = maxf(1.0, float(data.get("max_durability", max_durability)))
	current_durability = clampf(float(data.get("current_durability", max_durability)), 0.0, max_durability)
	_depleted = current_durability <= 0.0
	durability_changed.emit(current_durability, max_durability)
