## Lobby logic, without any UI.
## Demonstrates: an authoritative server, validated RPCs and the connection life cycle.
##
## The server (peer 1) owns the player list. Clients ask for changes, the server checks them
## and sends the whole list to everyone, so late joiners get the same picture.
class_name Lobby
extends Node

signal players_changed
signal status_changed(text: String)
signal game_started
signal left

const PORT := 7000
const MAX_PLAYERS := 4
const MAX_NAME_LENGTH := 16

## Peer id to {"name": String, "ready": bool}. Clients hold a copy.
var players: Dictionary[int, Dictionary] = {}
var _my_name := ""


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_lost.bind("Connection failed"))
	multiplayer.server_disconnected.connect(_on_connection_lost.bind("The host left"))
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func host(player_name: String) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, MAX_PLAYERS - 1) # The host plays too.
	if error != OK:
		status_changed.emit("Cannot host: %s" % error_string(error))
		return error
	multiplayer.multiplayer_peer = peer
	players = { 1: { "name": _clean_name(player_name), "ready": false } }
	status_changed.emit("Hosting on port %d" % PORT)
	players_changed.emit()
	return OK


func join(address: String, player_name: String) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, PORT)
	if error != OK:
		status_changed.emit("Cannot join: %s" % error_string(error))
		return error
	_my_name = player_name
	multiplayer.multiplayer_peer = peer
	# Only the attempt has started. No RPC before connected_to_server.
	status_changed.emit("Connecting...")
	return OK


func leave(reason := "Not connected") -> void:
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	status_changed.emit(reason)
	left.emit()


## Works for the host and for clients: the call runs on the server.
func set_ready(ready_now: bool) -> void:
	_request_ready.rpc_id(1, ready_now)


@rpc("any_peer", "call_remote", "reliable")
func _register(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		return
	players[id] = { "name": _clean_name(player_name), "ready": false }
	_update_players.rpc(players)


@rpc("any_peer", "call_local", "reliable")
func _request_ready(ready_now: bool) -> void:
	if not multiplayer.is_server():
		return
	# Never take the id as a parameter: a client could send someone else's.
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	players[id].ready = ready_now
	_update_players.rpc(players)
	if players.size() > 1 and players.values().all(func(player: Dictionary) -> bool: return player.ready):
		_start_game.rpc()


@rpc("authority", "call_local", "reliable")
func _update_players(new_players: Dictionary[int, Dictionary]) -> void:
	players = new_players
	players_changed.emit()


@rpc("authority", "call_local", "reliable")
func _start_game() -> void:
	status_changed.emit("The game starts!")
	game_started.emit()


func _on_connected_to_server() -> void:
	status_changed.emit("Connected")
	_register.rpc_id(1, _my_name)


func _on_connection_lost(reason: String) -> void:
	leave(reason)


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server() and players.erase(id):
		_update_players.rpc(players)


func _clean_name(player_name: String) -> String:
	var clean := player_name.strip_edges().left(MAX_NAME_LENGTH)
	return clean if clean else "Player"
