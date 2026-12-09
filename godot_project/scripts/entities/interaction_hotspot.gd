class_name InteractionHotspot
extends Area2D

## A generic interactable point (Bed, Mine Entrance, Market Terminal) that
## routes interaction to Main via a callback name. Composes the Phase-2
## InteractableComponent for prompt/range logic.

## Action key Main routes on interact: "bed" | "enter_mine" | "surface" | "market".
@export var action: String = ""
@export var prompt: String = "Interact"

@onready var interactable: InteractableComponent = $Interactable


func _ready() -> void:
	interactable.add_to_group("interactables")
	interactable.prompt_text = prompt
	interactable.interacted.connect(_on_interacted)


func _on_interacted(player: Node) -> void:
	get_tree().call_group("main_world", "on_hotspot", action, player)
