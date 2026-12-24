# Multiplayer Lobby Example

A multiplayer lobby demonstrating Godot 4.x networking patterns.

## Skills Demonstrated

| Skill | Pattern | File |
|-------|---------|------|
| [project-setup](../../skills/godot-project-setup/SKILL.md) | Project structure, network config | `project.godot` |
| [networking](../../skills/godot-networking/SKILL.md) | ENetMultiplayerPeer, RPCs, authoritative server | `scripts/lobby.gd` |
| [ui](../../skills/godot-ui/SKILL.md) | Containers, signal-driven UI | `scripts/lobby_ui.gd` |
| [gdscript-patterns](../../skills/godot-gdscript-patterns/SKILL.md) | Typed signals, typed dictionaries | All scripts |

## How to Run

1. Open this folder in Godot 4.8
2. **Debug > Customize Run Instances**: turn on multiple instances and set 2
3. Press **F5**. Click **Host** in one window and **Join** in the other
4. When every player clicks **Ready**, the game starts

To play over a network, enter the address of the host. Port 7000 (UDP) must be open there.

## Project Structure

```
multiplayer-lobby/
├── project.godot
├── scenes/
│   └── main.tscn        # Lobby logic and lobby screen
└── scripts/
    ├── lobby.gd         # Connection, RPCs, player list. No UI
    └── lobby_ui.gd      # Shows what the lobby reports
```

## Key Patterns

### Clients Ask, the Server Decides (networking)

```gdscript
@rpc("any_peer", "call_local", "reliable")
func _request_ready(ready_now: bool) -> void:
    if not multiplayer.is_server():
        return
    var id := multiplayer.get_remote_sender_id()  # Not a parameter: it could be faked
```

The server then sends the whole list with `_update_players.rpc(players)`, so late joiners need no special case.

### Connecting Takes Time (networking)

`create_client()` only starts the attempt. The first RPC goes out in `connected_to_server`; `connection_failed` and `server_disconnected` lead back to the start.

## Notes

- Uses Godot's built-in ENet transport (no external dependencies)
- Up to 4 players, see `MAX_PLAYERS`
- For Steam lobbies, see the [networking skill](../../skills/godot-networking/SKILL.md)
