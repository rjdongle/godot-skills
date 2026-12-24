## Score, lives and messages.
## Demonstrates: signal-driven UI and tweens.
extends CanvasLayer

const POINTS_PER_ENEMY := 100

var _score := 0
var _lives := 3
var _message_tween: Tween

@onready var score_label: Label = $Margin/Column/ScoreLabel
@onready var lives_label: Label = $Margin/Column/LivesLabel
@onready var message_label: Label = $MessageLabel
@onready var joystick: VirtualJoystick = $Joystick


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # "restart" must work after the game over.
	joystick.visible = DisplayServer.is_touchscreen_available()
	var player := get_tree().get_first_node_in_group("player") as Player
	player.died.connect(_on_player_died)
	for enemy: Enemy in get_tree().get_nodes_in_group("enemies"):
		enemy.defeated.connect(_on_enemy_defeated)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		get_tree().paused = false
		get_tree().reload_current_scene()


func _on_player_died() -> void:
	_lives -= 1
	lives_label.text = "Lives: %d" % _lives
	if _lives > 0:
		show_message("Ouch!", 1.0)
	else:
		get_tree().paused = true
		show_message("Game over! Press R to restart")


func _on_enemy_defeated() -> void:
	_score += POINTS_PER_ENEMY
	score_label.text = "Score: %d" % _score


## Fades out after the given time. 0 keeps the message on the screen.
func show_message(text: String, seconds := 0.0) -> void:
	if _message_tween:
		_message_tween.kill()
	message_label.text = text
	message_label.modulate.a = 1.0
	message_label.show()
	if seconds > 0.0:
		_message_tween = create_tween()
		_message_tween.tween_property(message_label, "modulate:a", 0.0, seconds)
		_message_tween.tween_callback(message_label.hide)
