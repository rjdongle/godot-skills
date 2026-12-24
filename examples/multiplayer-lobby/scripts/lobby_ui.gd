## Lobby screen.
## Demonstrates: containers, and a UI that only shows what the lobby reports.
extends PanelContainer

@export var lobby: Lobby

var _started := false

@onready var status_label: Label = $Column/StatusLabel
@onready var name_edit: LineEdit = $Column/NameEdit
@onready var address_edit: LineEdit = $Column/AddressEdit
@onready var host_button: Button = $Column/HostButton
@onready var join_button: Button = $Column/JoinButton
@onready var player_list: VBoxContainer = $Column/PlayerList
@onready var ready_button: Button = $Column/ReadyButton
@onready var leave_button: Button = $Column/LeaveButton


func _ready() -> void:
	host_button.pressed.connect(func() -> void: _show_connected(lobby.host(name_edit.text) == OK))
	join_button.pressed.connect(func() -> void: _show_connected(lobby.join(address_edit.text, name_edit.text) == OK))
	ready_button.toggled.connect(lobby.set_ready)
	leave_button.pressed.connect(lobby.leave)
	lobby.status_changed.connect(status_label.set_text)
	lobby.players_changed.connect(_on_players_changed)
	lobby.game_started.connect(_on_game_started)
	lobby.left.connect(_on_left)
	host_button.grab_focus.call_deferred()


func _show_connected(connected: bool) -> void:
	for control: Control in [name_edit, address_edit, host_button, join_button]:
		control.visible = not connected
	leave_button.visible = connected


func _on_players_changed() -> void:
	# On clients the first list means that the server knows us.
	ready_button.visible = not _started
	for child in player_list.get_children():
		child.queue_free()
	for id in lobby.players:
		var player := lobby.players[id]
		var label := Label.new()
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.text = "%s%s%s" % [player.name, " (host)" if id == 1 else "", ": ready" if player.ready else ""]
		player_list.add_child(label)


func _on_game_started() -> void:
	_started = true
	ready_button.hide()


func _on_left() -> void:
	_started = false
	_show_connected(false)
	ready_button.hide()
	ready_button.set_pressed_no_signal(false)
	for child in player_list.get_children():
		child.queue_free()
