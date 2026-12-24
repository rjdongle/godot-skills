## Inventory, dialogue and pause display.
## Demonstrates: a UI that only listens to signals and never changes the game.
extends CanvasLayer

const GameController := preload("res://scripts/game_controller.gd")

var _inventory: Dictionary[String, int] = {}

@onready var count_label: Label = $Panel/Column/CountLabel
@onready var item_list: VBoxContainer = $Panel/Column/ItemList
@onready var dialogue_label: Label = $DialogueLabel
@onready var pause_label: Label = $PauseLabel
@onready var joystick: VirtualJoystick = $Joystick


func _ready() -> void:
	joystick.visible = DisplayServer.is_touchscreen_available()
	var player := get_tree().get_first_node_in_group("player") as Player
	player.item_collected.connect(_on_item_collected)
	player.npc_interacted.connect(_on_npc_interacted)


func show_state(state: GameController.State) -> void:
	pause_label.visible = state == GameController.State.PAUSED


func _on_item_collected(item_name: String, quantity: int) -> void:
	_inventory[item_name] = _inventory.get(item_name, 0) + quantity
	var total := 0
	for amount: int in _inventory.values():
		total += amount
	count_label.text = "Items: %d" % total

	for child in item_list.get_children():
		child.queue_free()
	for item in _inventory:
		var label := Label.new()
		label.text = "%s: %d" % [item.capitalize(), _inventory[item]]
		item_list.add_child(label)


func _on_npc_interacted(npc: NPC) -> void:
	dialogue_label.text = "%s: %s" % [npc.display_name, npc.dialogue]
	dialogue_label.show()
	await get_tree().create_timer(NPC.TALK_SECONDS, false).timeout
	dialogue_label.hide()
