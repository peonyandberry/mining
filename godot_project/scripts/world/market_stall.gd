class_name MarketStall
extends StaticBody2D

## Surface-base market stall: interact to open the sell/buy UI.

@onready var interactable: InteractableComponent = $InteractableComponent


func _ready() -> void:
	interactable.interacted.connect(_on_interacted)


func _on_interacted(_interactor: Node2D) -> void:
	get_tree().call_group("market_ui", "open")
