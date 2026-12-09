class_name RefineryMachine
extends StaticBody2D

## A placed machine (furnace / crusher / workbench) composed of an
## InteractableComponent + ProcessorComponent. The UI opens on interact and
## feeds the processor; batches run on TimeManager ticks with catch-up.

@export var machine_kind: String = "furnace"

var processor: ProcessorComponent

@onready var interactable: InteractableComponent = $InteractableComponent
@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	processor = ProcessorComponent.new()
	processor.refinery_kind = machine_kind
	processor.machine_id = "%s_%d" % [machine_kind, get_instance_id()]
	add_child(processor)
	interactable.interacted.connect(_on_interacted)


func _on_interacted(_interactor: Node2D) -> void:
	# The Machine UI listens to this via a group lookup; emit through EventBus
	# so scenes stay decoupled.
	EventBus.machine_input_changed.emit(processor.machine_id)
	get_tree().call_group("machine_ui", "open_for", self)


# --- Persistence ------------------------------------------------------------------


func serialize() -> Dictionary:
	return processor.serialize()


func deserialize(data: Dictionary) -> void:
	processor.deserialize(data)
