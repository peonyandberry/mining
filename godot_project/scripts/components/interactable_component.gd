class_name InteractableComponent
extends Area2D

## Reusable interaction zone (composition component).
## The owning node connects to `interacted` to react to the player.
## The player calls `try_interact(self)` when the interact button is pressed.

signal interacted(interactor: Node)

@export var prompt_text: String = "Interact"
@export var interaction_range: float = 32.0
@export var enabled: bool = true

var _in_range: Array[Node] = []


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	if get_node_or_null("CollisionShape2D") == null:
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = interaction_range
		shape.shape = circle
		add_child(shape)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func can_interact(interactor: Node) -> bool:
	return enabled and _in_range.has(interactor)


## Distance check usable without physics overlap (fallback path).
func in_range_of(point: Vector2) -> bool:
	return enabled and global_position.distance_to(point) <= interaction_range


func try_interact(interactor: Node) -> void:
	if enabled and _in_range.has(interactor):
		interacted.emit(interactor)


func _on_body_entered(body: Node2D) -> void:
	if not _in_range.has(body):
		_in_range.append(body)


func _on_body_exited(body: Node2D) -> void:
	_in_range.erase(body)
