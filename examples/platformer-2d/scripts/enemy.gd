## Patrolling enemy that can be stomped.
## Demonstrates: patrol movement, and an Area2D that decides who gets hurt.
class_name Enemy
extends CharacterBody2D

signal defeated

const GRAVITY := 980.0
const SPEED := 60.0

@export var patrol_distance := 100.0

var _direction := 1.0

@onready var _start_x := global_position.x


func _ready() -> void:
	$Hurtbox.body_entered.connect(_on_hurtbox_body_entered)


func _physics_process(delta: float) -> void:
	velocity.y += GRAVITY * delta
	# Turn by position, not by flipping: a flip on every frame beyond the limit gets stuck.
	var offset := global_position.x - _start_x
	if offset > patrol_distance:
		_direction = -1.0
	elif offset < -patrol_distance:
		_direction = 1.0
	elif is_on_wall():
		_direction = signf(get_wall_normal().x)
	velocity.x = _direction * SPEED
	move_and_slide()


func _on_hurtbox_body_entered(body: Node2D) -> void:
	if body is not Player:
		return
	if body.velocity.y > 0.0 and body.global_position.y < global_position.y - 8.0:
		body.bounce()
		defeated.emit()
		queue_free()
	else:
		# Moving a body during a physics callback is not allowed.
		body.die.call_deferred()
