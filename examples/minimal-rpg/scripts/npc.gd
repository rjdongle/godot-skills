## A character that patrols and stops to talk.
## Demonstrates: enum-based state and awaiting a timer safely.
class_name NPC
extends CharacterBody2D

enum State { PATROL, TALK }

const SPEED := 40.0
const TALK_SECONDS := 3.0

@export var display_name := "Merchant"
@export_multiline var dialogue := "Hello, adventurer!"
@export var patrol_points: Array[Vector2] = []

var state := State.PATROL
var _next_point := 0


func _physics_process(_delta: float) -> void:
	if state != State.PATROL or patrol_points.is_empty():
		return
	var target := patrol_points[_next_point]
	if global_position.distance_to(target) < 2.0:
		_next_point = (_next_point + 1) % patrol_points.size()
		return
	velocity = global_position.direction_to(target) * SPEED
	move_and_slide()


func talk() -> void:
	if state == State.TALK:
		return
	state = State.TALK
	# process_always = false: the timer stops together with the paused game.
	await get_tree().create_timer(TALK_SECONDS, false).timeout
	state = State.PATROL
