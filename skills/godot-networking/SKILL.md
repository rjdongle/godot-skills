---
name: godot-networking
description: "Networking and multiplayer for Godot 4.x: RPCs, server authority, MultiplayerSpawner and MultiplayerSynchronizer, client prediction, interpolation, lag compensation, dedicated servers, WebSocket and WebRTC, and Steam through add-ons. Use when building multiplayer games or online features in Godot."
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
  version: 0.1.0
  tags:
    - godot
    - networking
    - multiplayer
    - rpc
    - replication
    - steam
  created: 2026-06-20
---

# Networking and Multiplayer for Godot 4.x

Godot's high-level multiplayer: peers, RPCs, spawning and synchronizing nodes.

`rset()`, `remotesync`, `puppet` and `master` are Godot 3. They do not exist in Godot 4: use `@rpc` and `MultiplayerSynchronizer`.

## Connecting

```gdscript
# network.gd, an autoload named "Network"
extends Node

signal joined()
signal failed(reason: String)
signal player_connected(id: int)
signal player_disconnected(id: int)

const PORT := 9000
const MAX_CLIENTS := 15

func _ready() -> void:
    # On every machine
    multiplayer.peer_connected.connect(player_connected.emit)
    multiplayer.peer_disconnected.connect(player_disconnected.emit)
    # On clients only
    multiplayer.connected_to_server.connect(joined.emit)
    multiplayer.connection_failed.connect(_on_lost.bind("Could not connect"))
    multiplayer.server_disconnected.connect(_on_lost.bind("The server closed"))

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
        # Not connected yet. Wait for "joined" before sending anything
        multiplayer.multiplayer_peer = peer
    return error

func leave() -> void:
    multiplayer.multiplayer_peer.close()
    multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

func _on_lost(reason: String) -> void:
    leave()
    failed.emit(reason)
```

The server always has ID 1. Clients get random IDs: `multiplayer.get_unique_id()`. With the default `OfflineMultiplayerPeer`, `is_server()` is true, so the same code runs in single player.

| Peer | Use |
|------|-----|
| `ENetMultiplayerPeer` | Desktop and mobile. UDP, needs an open port |
| `WebSocketMultiplayerPeer` | Browser games with a server. TCP, so late packets hold up the rest |
| `WebRTCMultiplayerPeer` | Browser to browser. Needs a signaling server; add-on required outside the web |
| Steam (add-on) | See below |

## RPCs

```gdscript
# @rpc(who may call, where it runs, how it is sent, channel). These are the defaults:
@rpc("authority", "call_remote", "reliable", 0)
func show_message(text: String) -> void:
    print(text)

func examples(peer_id: int) -> void:
    show_message.rpc("Hello")             # Everyone else
    show_message.rpc_id(peer_id, "Hi")    # One peer
    show_message.rpc_id(1, "To server")   # The server
```

| Option | Values |
|--------|--------|
| Who may call | `"authority"`: only the authority of this node (default: the server). `"any_peer"`: anyone, so **validate** |
| Where it runs | `"call_remote"`: not on the caller. `"call_local"`: on the caller too |
| How it is sent | `"reliable"`: arrives, in order. `"unreliable"`: may be lost. `"unreliable_ordered"`: may be lost, older ones are dropped |

An RPC finds its target by node path, and both sides need the same set of `@rpc` functions in that script. Give nodes created at runtime the same name everywhere, or let `MultiplayerSpawner` do it.

### Clients Ask, the Server Decides

```gdscript
extends CharacterBody3D

var health := 100

# Runs on the server, called by clients
@rpc("any_peer", "call_local", "reliable")
func request_attack(target_path: NodePath) -> void:
    if not multiplayer.is_server():
        return
    # Read it before any await: afterwards it is 0
    var sender := multiplayer.get_remote_sender_id()
    if sender != str(name).to_int():
        return  # Tried to act for another player
    var target := get_node_or_null(target_path) as CharacterBody3D
    if target == null or target.global_position.distance_to(global_position) > 3.0:
        return  # Out of reach. Never trust what a client says it hit
    target.health -= 10
    target.show_hit.rpc(target.health)

# Runs everywhere, called by the server
@rpc("authority", "call_local", "reliable")
func show_hit(new_health: int) -> void:
    health = new_health

func attack(target: Node) -> void:
    request_attack.rpc_id(1, target.get_path())
```

Objects and nodes cannot be sent. Send a path, an ID or a dictionary. Leave `allow_object_decoding` off: it lets others run code on your machine.

## Spawning and Synchronizing

Two nodes replace most hand-written RPCs:

- **`MultiplayerSpawner`**: what the server adds below `spawn_path` appears on all clients, also on those who join late. List the scenes under **Auto Spawn List**.
- **`MultiplayerSynchronizer`**: copies the properties chosen in the **Replication** panel from the authority to everyone else. "Always" for position, "On Change" for health.

```gdscript
# level.gd, with a MultiplayerSpawner whose spawn path is $Players
extends Node

const PLAYER := preload("res://player.tscn")

func _ready() -> void:
    if not multiplayer.is_server():
        return
    multiplayer.peer_connected.connect(add_player)
    multiplayer.peer_disconnected.connect(remove_player)
    add_player(1)  # Leave out on a dedicated server
    for id in multiplayer.get_peers():
        add_player(id)

func add_player(id: int) -> void:
    var player := PLAYER.instantiate()
    player.name = str(id)  # The ID travels as the name
    # Not on top of each other: overlapping characters push each other away, even upward
    player.position.x = $Players.get_child_count() * 2.0
    $Players.add_child(player, true)

func remove_player(id: int) -> void:
    var player := $Players.get_node_or_null(str(id))
    if player:
        player.queue_free()
```

### Server-Authoritative Movement

The client owns only its input. The server moves the body.

```
Player (CharacterBody3D, authority: server)
├── ServerSync (MultiplayerSynchronizer: position, rotation)
└── PlayerInput (MultiplayerSynchronizer, authority: the client; replicates "direction")
```

```gdscript
# player_input.gd
extends MultiplayerSynchronizer

@export var direction := Vector2.ZERO
@export var jumping := false

func _ready() -> void:
    set_physics_process(is_multiplayer_authority())

func _physics_process(_delta: float) -> void:
    direction = Input.get_vector("move_left", "move_right", "move_up", "move_down")
    if Input.is_action_just_pressed("jump"):
        jump.rpc_id(1)

# A single press must not get lost, so it is not synchronized
@rpc("authority", "call_local", "reliable")
func jump() -> void:
    if multiplayer.is_server():
        jumping = true
```

```gdscript
# player.gd
extends CharacterBody3D

@export var speed := 5.0

func _enter_tree() -> void:
    # Before _ready(), and the same on every machine
    $PlayerInput.set_multiplayer_authority(str(name).to_int())

func _physics_process(delta: float) -> void:
    if not multiplayer.is_server():
        return
    var input: Vector2 = $PlayerInput.direction.limit_length()  # A cheater may send (100, 0)
    velocity.x = input.x * speed
    velocity.z = input.y * speed
    velocity += get_gravity() * delta
    if $PlayerInput.jumping and is_on_floor():
        velocity.y = 4.5
    $PlayerInput.jumping = false
    move_and_slide()
```

### Hiding the Delay

This feels late by one round trip. In rising order of work:

1. **Interpolate** remote players: show them about 100 ms in the past, between two known positions.
2. **Predict** the own player: move at once, keep the inputs that the server has not confirmed, and when its position arrives, start from it and replay those inputs.
3. **Rewind** on the server for shooting: check the hit where the targets were when the shooter fired.

Godot has none of these built in. Prediction and rewinding are hard to get right; look at the netfox add-on first. For co-op games, giving each client authority over its own character is often good enough and much simpler.

The history that rewinding needs:

```gdscript
class_name PositionHistory extends Node

@export var body: Node3D
@export var length_ms: int = 1000
var _history: Array[Dictionary] = []

func _physics_process(_delta: float) -> void:
    _history.push_back({time = Time.get_ticks_msec(), position = body.global_position})
    while _history[0].time < Time.get_ticks_msec() - length_ms:
        _history.pop_front()

func get_position_at(time_ms: int) -> Vector3:
    for i in range(1, _history.size()):
        if _history[i].time >= time_ms:
            var a := _history[i - 1]
            var b := _history[i]
            return a.position.lerp(b.position, clampf(inverse_lerp(a.time, b.time, time_ms), 0.0, 1.0))
    return body.global_position
```

## Steam

Steam lobbies, invites and relays need an add-on; Godot has no Steam support of its own. **GodotSteam** adds the `Steam` object, and `SteamMultiplayerPeer` then takes the place of the ENet peer, while RPCs and synchronizers stay the same.

```gdscript
func _ready() -> void:
    Steam.lobby_created.connect(_on_lobby_created)
    Steam.lobby_joined.connect(_on_lobby_joined)

func create_lobby() -> void:
    Steam.createLobby(Steam.LOBBY_TYPE_FRIENDS_ONLY, 4)

func _on_lobby_created(result: int, lobby_id: int) -> void:
    if result == 1:
        print("Lobby ", lobby_id, " is open: create the host peer here")

func _on_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
    if response == 1:
        print("Joined ", lobby_id, ": unless this is the host, create the client peer here")
```

How the peer is created differs between versions of the add-on. Read its documentation instead of guessing. "Steam Frame" is Valve's headset, not a networking feature.

## Downloads (4.8)

`HTTPRequest` can continue an interrupted download:

```gdscript
func resume_download(url: String, path: String) -> void:
    var http := HTTPRequest.new()
    add_child(http)
    http.download_file = path
    http.keep_partial_download = true
    http.append_to_download_file = true
    var headers: PackedStringArray = []
    if FileAccess.file_exists(path):
        headers.append("Range: bytes=%d-" % FileAccess.get_size(path))
    http.request(url, headers)
```

A server without range support answers 200, and the file is written from the start.

## Best Practices

- Send positions unreliably and 10 to 30 times per second (`replication_interval`), not every frame
- Validate in every `"any_peer"` function: who, how often, is it possible
- Never let clients report damage, money or scores as facts
- Limit who sees what with `MultiplayerSynchronizer.set_visibility_for()`: it saves traffic and stops map hacks
- Android exports need the **Internet** permission
- Run a dedicated server with `--headless`, or export it with the dedicated server mode

### Testing

**Debug > Customize Run Instances** starts several windows. **Debugger > Network Profiler** shows traffic per node. Test with delay and packet loss, for example with `tc netem` on Linux or Clumsy on Windows: everything works on localhost.

Errors about RPCs appear only on one side, and the process still exits with 0. Read the logs of both.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help test multiplayer:

- **`scene_run`** / **`scene_stop`** — Start and stop a test session
- **`output_log`** — Read errors of the running game
- **`scene_tree`** — Compare node paths between machines

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [High-level multiplayer](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html)
- [MultiplayerSynchronizer](https://docs.godotengine.org/en/stable/classes/class_multiplayersynchronizer.html)
- [WebRTC](https://docs.godotengine.org/en/stable/tutorials/networking/webrtc.html)
- [Exporting for dedicated servers](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_dedicated_servers.html)
- [GodotSteam](https://godotsteam.com/)
