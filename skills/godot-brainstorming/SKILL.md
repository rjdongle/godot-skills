---
name: godot-brainstorming
description: "Architecture decision patterns for Godot game development across genres (RPG, platformer, RTS, puzzle). Covers scene organization, state machines, network architecture, and component composition. Use when designing a Godot game's architecture or making Godot-specific technical decisions."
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
    - architecture
    - state-machines
    - multiplayer
  created: 2026-06-20
---

# Godot Game Architecture Brainstorming

Help design game architecture using Godot's node-based composition model. Settle these before writing code: genre, 2D or 3D, target platforms, single or multiplayer, GDScript or C#.

## Decisions That Are Hard to Change Later

| Decision | Choose | Because |
|----------|--------|---------|
| Renderer | **Forward+** for desktop 3D, **Mobile** for phones and XR, **Compatibility** for web and old hardware | Some effects exist only in Forward+: SDFGI, volumetric fog, screen-space reflections, contact shadows |
| Language | GDScript, unless the team knows C# | C# cannot be exported to the web, and 4.8 needs .NET 10 |
| 3D physics | Jolt, the default for new projects since 4.6 | Switching later changes how everything feels |
| Multiplayer | Decide on day one | Adding it to a finished single-player game means a rewrite |
| Base resolution | Fix it before drawing the UI | Every anchor and font size depends on it |

## Scene Organization

### Composition Over Inheritance

```
Player (CharacterBody2D: movement)
├── HealthComponent
├── InventoryComponent
└── AbilitySystem
```

### Scene Hierarchy Patterns

| Pattern | When to Use | Example |
|---------|-------------|---------|
| Main scene that swaps levels | Persistent HUD and music | `main.tscn`, `level_1.tscn` |
| Component scenes | Reusable behavior | `health_component.tscn` |
| Entity templates | Spawned objects | `enemy.tscn`, `pickup.tscn` |
| UI compositions | Complex screens | `main_menu.tscn`, `settings.tscn` |

## State Machine Patterns

### AnimationTree State Machine

When the states are mainly animations:

```gdscript
@export var animation_tree: AnimationTree
@onready var state_machine: AnimationNodeStateMachinePlayback = animation_tree["parameters/playback"]

func change_state(new_state: StringName) -> void:
    state_machine.travel(new_state)
```

### Custom State Machine

When the states are game logic. Use an enum, so that a typo does not compile:

```gdscript
class_name GameFlow extends Node

signal state_changed(from: State, to: State)

enum State { MENU, PLAYING, PAUSED }

var state := State.MENU

func transition_to(new_state: State) -> void:
    if new_state == state:
        return
    var previous := state
    state = new_state
    get_tree().paused = state == State.PAUSED
    state_changed.emit(previous, new_state)
```

More kinds: `godot-state-management`.

## Network Architecture

| Model | Fits | Cost |
|-------|------|------|
| Dedicated server decides everything | Competitive games | Server hosting, prediction for good feel |
| One player hosts | Co-op, casual | The host has an advantage; the game ends when the host leaves |
| Lockstep, only inputs are sent | RTS with many units | Everything must be deterministic, which Godot physics is not |

Godot has peers for ENet, WebSocket and WebRTC. Steam lobbies and relays need the GodotSteam add-on. Details: `godot-networking`.

## Genre Notes

### RPG
- Items, skills and characters as custom `Resource` files
- Dialogue as data: `godot-dialog-systems`
- Save files from day one: `godot-save-systems`

### Platformer
- `CharacterBody2D` with coyote time and jump buffering
- `TileMapLayer`, one node per layer (`TileMap` is deprecated)
- Physics interpolation for smooth motion on fast screens

### RTS
- `NavigationAgent2D/3D` with avoidance; flow fields for very large groups
- Commands as objects in a queue: undo, replays and multiplayer then come cheap
- `MultiMesh` for crowds

### 3D Action
- `AnimationTree` with root motion, `godot-inverse-kinematics` for feet and hands
- `Trail3D` for weapon swings (4.8)
- Large levels: visibility ranges, occlusion culling, and texture streaming (4.8, experimental)

### Mobile
- `VirtualJoystick` (4.7) for touch controls
- Test on a real phone in the first week
- Android and Java SDKs can be installed from the editor (4.8): Project > Setup Android Build

### XR
- OpenXR for headsets including Meta Quest and Steam Frame, visionOS (4.8), WebXR
- Mobile renderer, and a frame budget of 11 ms or less

## Questions Worth Asking

1. What does the player do every ten seconds? Prototype that first, with boxes.
2. Which data will designers change? That becomes resources.
3. What must survive a scene change? That becomes an autoload or the save file.
4. What is the weakest device it must run on?

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can show what the project already has:

- **`scene_tree`** — Inspect current scene hierarchy for architecture decisions
- **`class_db_info`** — Query class capabilities to choose the right node type
- **`map_project`** — Generate a project graph to visualize architecture
- **`project_settings_read`** — Check current project configuration during brainstorming

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Best practices](https://docs.godotengine.org/en/stable/tutorials/best_practices/index.html)
- [Overview of renderers](https://docs.godotengine.org/en/stable/tutorials/rendering/renderers.html)
- [List of features](https://docs.godotengine.org/en/stable/about/list_of_features.html)
