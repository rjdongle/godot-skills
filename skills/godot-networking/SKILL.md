---
name: godot-networking
description: "Networking and multiplayer for Godot 4.x: the high-level multiplayer API, @rpc functions, MultiplayerSpawner and MultiplayerSynchronizer, server authority, client prediction, connection handling and lag compensation. Use when building multiplayer games or online features in Godot."
license: MIT
compatibility:
  - godot-4.0
  - godot-4.1
  - godot-4.2
  - godot-4.3
  - godot-4.4
  - godot-4.5
  - godot-4.6
  - godot-4.7
  - godot-4.8
metadata:
  author: vl4dt
  version: 0.2.0
  tags:
    - godot
    - networking
    - multiplayer
    - rpc
    - replication
  created: 2026-06-20
---

# Networking and Multiplayer for Godot 4.x

Godot's high-level multiplayer: one peer is the server (ID 1), nodes call functions on each other with RPCs, and two nodes replicate spawning and properties.

Godot 3's `rset()`, `rset_group()`, `master` and `puppet` do not exist in Godot 4. Use `@rpc` functions or a `MultiplayerSynchronizer`.

## Connecting

```gdscript
# network.gd, added to Project Settings > Globals > Autoload as "Network"
extends Node

signal player_list_changed

const PORT := 9000
const MAX_CLIENTS := 16

var players: Array[int] = []

func _ready() -> void:
    multiplayer.peer_connected.connect(_on_peer_connected)
    multiplayer.peer_disconnected.connect(_on_peer_disconnected)
    multiplayer.connected_to_server.connect(func(): print("My ID: ", multiplayer.get_unique_id()))
    multiplayer.connection_failed.connect(leave)
    multiplayer.server_disconnected.connect(leave)

func host() -> Error:
    var peer := ENetMultiplayerPeer.new()
    var error := peer.create_server(PORT, MAX_CLIENTS)
    if error == OK:
        multiplayer.multiplayer_peer = peer
    return error

func join(address: String) -> Error:
    var peer := ENetMultiplayerPeer.new()
    var error := peer.create_client(address, PORT)
    if error == OK:
        multiplayer.multiplayer_peer = peer  # Not connected yet. Wait for connected_to_server.
    return error

func leave() -> void:
    multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
    players.clear()
    player_list_changed.emit()

func _on_peer_connected(id: int) -> void:
    players.append(id)
    player_list_changed.emit()

func _on_peer_disconnected(id: int) -> void:
    players.erase(id)
    player_list_changed.emit()
```

Never wait a fixed time for a connection. `create_client()` returning `OK` only means the attempt started.

Web exports cannot use ENet. Use `WebSocketMultiplayerPeer` (`create_server(port)`, `create_client("wss://...")`) or WebRTC there. The rest of the API stays the same.

## RPCs

```gdscript
# @rpc(mode, sync, transfer_mode, channel). The first three may be in any order, the channel is last.
@rpc("authority", "call_remote", "reliable")
func show_damage(amount: int) -> void:
    print("Took ", amount)

@rpc("any_peer", "call_local", "reliable")
func send_chat(text: String) -> void:
    var sender := multiplayer.get_remote_sender_id()  # 0 when called locally
    print(sender, ": ", text.left(200))

func examples(peer_id: int) -> void:
    show_damage.rpc(10)               # every other peer
    show_damage.rpc_id(peer_id, 10)   # one peer
    send_chat.rpc("hello")            # everyone, including the caller
```

| Argument | Values | Meaning |
|----------|--------|---------|
| mode | `"authority"` (default), `"any_peer"` | Who may call it |
| sync | `"call_remote"` (default), `"call_local"` | Whether the caller also runs it |
| transfer | `"unreliable"` (default), `"unreliable_ordered"`, `"reliable"` | Delivery |
| channel | integer | Separate ordered streams |

- `"reliable"` for events that must arrive: damage, spawns, scores, chat.
- `"unreliable_ordered"` for state that is sent again soon: positions, aim.
- The node must have the same path and the same set of `@rpc` functions on both ends. Give spawned nodes the same name everywhere.

## Spawning and Synchronizing

Let the engine replicate nodes instead of writing spawn and position RPCs:

1. Add a `MultiplayerSpawner` to the level. Set **Spawn Path** to the node that holds players, and add the player scene to **Auto Spawn List**.
2. The server instantiates the player, names it after the peer ID, and adds it under that path. Clients get a copy.
3. Add a `MultiplayerSynchronizer` to the player scene, and choose the properties to replicate in the **Replication** panel.

```gdscript
# level.gd, runs its spawn code on the server only
extends Node3D

const PLAYER := preload("res://scenes/player.tscn")

@onready var players: Node3D = $Players

func _ready() -> void:
    if not multiplayer.is_server():
        return
    multiplayer.peer_connected.connect(add_player)
    multiplayer.peer_disconnected.connect(remove_player)
    add_player(1)

func add_player(id: int) -> void:
    var player := PLAYER.instantiate()
    player.name = str(id)
    players.add_child(player, true)

func remove_player(id: int) -> void:
    var player := players.get_node_or_null(str(id))
    if player:
        player.queue_free()
```

For anything the list cannot express (arguments per instance), set `MultiplayerSpawner.spawn_function` and call `spawn(data)` on the server.

## Server Authority

The client sends what it wants to do. The server decides what happens. Do not let clients send positions, damage or item counts.

```gdscript
# player.gd. The server owns the body, the player owns only the InputSync child.
extends CharacterBody3D

const SPEED := 5.0

@onready var input_sync: MultiplayerSynchronizer = $InputSync

var move := Vector2.ZERO  # Replicated by InputSync, from the player to the server

func _enter_tree() -> void:
    $InputSync.set_multiplayer_authority(name.to_int())

func _physics_process(_delta: float) -> void:
    if input_sync.is_multiplayer_authority():
        move = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
    if multiplayer.is_server():
        var direction := Vector3(move.x, 0, move.y).limit_length(1.0)  # Never trust the length
        velocity = direction * SPEED
        move_and_slide()
```

In `InputSync`, replicate `.:move` (root path set to the player). A second synchronizer, owned by the server, replicates `position` to everyone.

Set authority in `_enter_tree()`, with the same result on every peer.

## Client Prediction

Server authority adds one round trip of delay to your own character. To hide it, the owner simulates at once, remembers its inputs, and replays the ones the server has not processed yet.

```gdscript
var _pending: Array[Dictionary] = []
var _sequence := 0

func predict(move: Vector2, delta: float) -> void:
    _sequence += 1
    _pending.append({"seq": _sequence, "move": move, "delta": delta})
    _apply_input(move, delta)
    submit_input.rpc_id(1, _sequence, move)

@rpc("any_peer", "unreliable_ordered")
func submit_input(sequence: int, move: Vector2) -> void:
    if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != name.to_int():
        return
    _apply_input(move.limit_length(1.0), get_physics_process_delta_time())
    correct.rpc_id(name.to_int(), sequence, global_position)

@rpc("authority", "unreliable_ordered")
func correct(sequence: int, server_position: Vector3) -> void:
    global_position = server_position
    _pending = _pending.filter(func(input): return input.seq > sequence)
    for input in _pending:
        _apply_input(input.move, input.delta)
```

`_apply_input()` is your movement code. It must give the same result for the same input on both ends. For characters you do not control, keep a short buffer of states and draw them about 100 ms in the past.

## Lag Compensation

A shooter sees other players where they were. To check a hit fairly, the server keeps their recent positions and looks up the time the shooter saw.

```gdscript
class_name PositionHistory
extends Node

const KEEP_MSEC := 1000

var _history: Array[Dictionary] = []

func _physics_process(_delta: float) -> void:
    var now := Time.get_ticks_msec()
    _history.append({"time": now, "position": (get_parent() as Node3D).global_position})
    while _history.size() > 1 and _history[0].time < now - KEEP_MSEC:
        _history.pop_front()

## Where the parent was at server time `msec`.
func position_at(msec: int) -> Vector3:
    for entry in _history:
        if entry.time >= msec:
            return entry.position
    return _history.back().position
```

Limit how far back a client may ask (for example 250 ms).

## Security

- Every `"any_peer"` function is an open door. Check `get_remote_sender_id()`, ranges, rates and string lengths.
- Never enable decoding of objects from the network (`allow_object_decoding`): it can run code.
- To check accounts before a peer joins, use `SceneMultiplayer.auth_callback`, `send_auth()` and `complete_auth()`.
- ENet and WebSocket are not encrypted unless you set up DTLS or TLS.

## Steam

Steam lobbies and relayed connections come from the GodotSteam extension, which provides `SteamMultiplayerPeer`. It plugs into `multiplayer.multiplayer_peer` like ENet, so the RPC code above stays the same. Follow GodotSteam's own documentation for its calls, which are not part of Godot.

## Testing

- **Debug > Customize Run Instances** starts several copies from the editor.
- **Debugger > Network Profiler** shows RPC and synchronizer traffic per node.
- Test with added latency and packet loss, using a tool such as `clumsy` (Windows), `tc netem` (Linux) or Network Link Conditioner (macOS).

## Common Mistakes

- Reading `multiplayer.get_unique_id()` before `connected_to_server`.
- Sending an RPC every frame at `"reliable"`: one lost packet delays all that follow.
- Spawning a networked node on a client, so that paths differ and RPCs fail.
- Calling an `"authority"` function from a peer that is not the authority. It is rejected.

## References

- [High-level multiplayer](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html)
- [WebSocket](https://docs.godotengine.org/en/stable/tutorials/networking/websocket.html)
- [WebRTC](https://docs.godotengine.org/en/stable/tutorials/networking/webrtc.html)
- [MultiplayerSynchronizer](https://docs.godotengine.org/en/stable/classes/class_multiplayersynchronizer.html)
