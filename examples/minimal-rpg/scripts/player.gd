## Top-down player.
## Demonstrates: CharacterBody2D movement, typed signals, and an Area2D that finds who is in reach.
class_name Player
extends CharacterBody2D

signal item_collected(item_name: String, quantity: int)
signal npc_interacted(npc: NPC)

const SPEED := 160.0

@onready var reach: Area2D = $Reach


func _physics_process(_delta: float) -> void:
	# Keyboard, gamepad and VirtualJoystick all press the same actions.
	velocity = Input.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED
	move_and_slide()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		interact()


func interact() -> void:
	for body in reach.get_overlapping_bodies():
		if body is NPC:
			body.talk()
			npc_interacted.emit(body)
			return


## Called by the item that was touched.
func collect(item_name: String, quantity: int) -> void:
	item_collected.emit(item_name, quantity)
