class_name InteractableComponent
extends Area2D

## Attachable interaction zone (composition component).
## Parent nodes connect to `interacted` to react to player interaction.

signal interact_started(interactor: Node2D)
signal interacted(interactor: Node2D)
signal interact_ended()

@export var interaction_label: String = "Interact"
@export var radius: float = 28.0
@export var enabled: bool = true

var _in_range: Array[Node2D] = []


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	add_child(shape)


func can_interact() -> bool:
	return enabled and not _in_range.is_empty()


func try_interact(interactor: Node2D) -> void:
	if enabled:
		interacted.emit(interactor)


func _on_body_entered(body: Node2D) -> void:
	if not _in_range.has(body):
		_in_range.append(body)
	interact_started.emit(body)


func _on_body_exited(body: Node2D) -> void:
	_in_range.erase(body)
	if _in_range.is_empty():
		interact_ended.emit()
