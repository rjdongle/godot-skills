## Pauses and resumes the game.
## Demonstrates: enum-based state, and a node that keeps running while the tree is paused.
extends Node2D

signal state_changed(state: State)

enum State { PLAYING, PAUSED }

var state := State.PLAYING:
	set(value):
		if value == state:
			return
		state = value
		get_tree().paused = state == State.PAUSED
		state_changed.emit(state)


func _ready() -> void:
	# Children inherit the process mode, so set them back to pausable.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for child in get_children():
		child.process_mode = Node.PROCESS_MODE_PAUSABLE
	state_changed.connect($HUD.show_state)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		state = State.PAUSED if state == State.PLAYING else State.PLAYING
