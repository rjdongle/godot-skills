## An item that the player picks up by touching it.
## Demonstrates: exported data and an Area2D trigger.
class_name Collectible
extends Area2D

@export var item_name := "gem"
@export var quantity := 1

@onready var label: Label = $Label


func _ready() -> void:
	label.text = "%dx %s" % [quantity, item_name]
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	if body is Player:
		body.collect(item_name, quantity)
		queue_free()
