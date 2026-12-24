## Platformer player.
## Demonstrates: CharacterBody2D movement, jump buffering and coyote time.
class_name Player
extends CharacterBody2D

signal died

const GRAVITY := 980.0
const MAX_FALL_SPEED := 700.0
const MOVE_SPEED := 200.0
const JUMP_VELOCITY := -470.0
const STOMP_BOUNCE := 0.7
const JUMP_BUFFER_SECONDS := 0.1 # A press shortly before landing still counts.
const COYOTE_SECONDS := 0.1 # So does a press shortly after leaving a ledge.

var _jump_buffer := 0.0
var _coyote := 0.0

@onready var eye: Control = $Eye
@onready var camera: Camera2D = $Camera2D
@onready var _start := global_position


func _physics_process(delta: float) -> void:
	velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL_SPEED)
	var direction := Input.get_axis("move_left", "move_right")
	velocity.x = direction * MOVE_SPEED

	_coyote = COYOTE_SECONDS if is_on_floor() else _coyote - delta
	_jump_buffer = JUMP_BUFFER_SECONDS if Input.is_action_just_pressed("jump") else _jump_buffer - delta
	if _jump_buffer > 0.0 and _coyote > 0.0:
		velocity.y = JUMP_VELOCITY
		_jump_buffer = 0.0
		_coyote = 0.0

	move_and_slide()

	if direction != 0.0:
		eye.position.x = 4.0 if direction > 0.0 else -8.0


func bounce() -> void:
	velocity.y = JUMP_VELOCITY * STOMP_BOUNCE


func die() -> void:
	velocity = Vector2.ZERO
	global_position = _start
	# A jump in space, not a movement: do not draw the way in between.
	reset_physics_interpolation()
	camera.reset_smoothing()
	died.emit()
