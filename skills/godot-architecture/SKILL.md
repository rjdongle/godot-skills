---
name: godot-architecture
description: "Game architecture patterns for Godot 4.x: ECS-like composition, scene organization, dependency injection via signals, service locator vs direct reference, and scalable project structure. Use when designing or refactoring a Godot game's overall architecture."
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
    - ecs
    - composition
    - service-locator
  created: 2026-06-21
---

# Godot Architecture Patterns

Approaches for building Godot games that stay easy to change.

## Scene Composition Over Inheritance

Build behavior by combining small scenes, not by deep inheritance chains.

```
Player (CharacterBody2D: movement)
├── Sprite2D
├── CollisionShape2D
├── HealthComponent (Node: health, emits signals)
├── InventoryComponent (Node: items)
└── ExperienceComponent (Node: XP, levels)
```

Each component is a script or scene of its own that knows nothing about the player.

### Component Script Pattern

```gdscript
class_name HealthComponent extends Node

signal health_changed(current: int, maximum: int)
signal died()

@export var max_health: int = 100
var current_health: int:
    set(value):
        var was_alive := current_health > 0
        current_health = clampi(value, 0, max_health)
        health_changed.emit(current_health, max_health)
        if was_alive and current_health == 0:
            died.emit()

func _ready() -> void:
    current_health = max_health  # Exported values are only known now

func take_damage(amount: int) -> void:
    current_health -= amount

func heal(amount: int) -> void:
    current_health += amount
```

## Dependency Management

**Call down, signal up.** A parent may call its children; a child reports with signals and never reaches for its parent.

### Direct Reference

```gdscript
# Typed, so mistakes show in the editor. A wrong type is an error at start, not a silent null
@onready var health: HealthComponent = $HealthComponent

# For anything outside this scene, let the inspector decide
@export var target: Node2D
```

Do not write `$HealthComponent as HealthComponent` here: `as` turns a wrong type into `null`. Since 4.8 the editor warns about it (`onready_with_cast`).

### Signals

```gdscript
func _ready() -> void:
    $HealthComponent.died.connect(_on_player_died)
    $InventoryComponent.item_collected.connect(_on_item_collected)

func _on_player_died() -> void:
    get_tree().reload_current_scene.call_deferred()

func _on_item_collected(item_name: String) -> void:
    print("Collected ", item_name)
```

### Autoload

```gdscript
# game_manager.gd, added in Project Settings > Globals > Autoload as "GameManager"
# No class_name GameManager: it would clash with the autoload
extends Node

signal level_completed(level_id: int, score: int)

var current_level: int = 0
var player_score: int = 0
```

Read it from anywhere as `GameManager.current_level`. Keep autoloads few: everything can change them, so bugs are hard to trace.

### Which One

| Pattern | Use When | Avoid When |
|---------|----------|------------|
| Direct reference | Parent and child in one scene | Across scenes |
| `@export` reference | The other node varies per level | The node is created at runtime |
| Signal | The sender should not know who listens | You need an answer back |
| Autoload | State that outlives scenes: score, settings, music | Data of one instance |
| Static functions in a `class_name` script | Helpers without state | Anything that needs the tree |
| Custom `Resource` | Data shared between scenes or edited by designers | Behavior per frame |

## Finding Groups of Things

Nodes already have groups, so a registry of your own is rarely needed:

```gdscript
func _ready() -> void:
    add_to_group("enemies")  # Leaves the group by itself when freed

func alert_everyone() -> void:
    for enemy in get_tree().get_nodes_in_group("enemies"):
        enemy.alert(global_position)

func alert_everyone_shorter() -> void:
    get_tree().call_group("enemies", "alert", global_position)
```

### Data-Driven with Resources

```gdscript
# entity_data.gd. Each .tres file made from it is one kind of enemy
class_name EntityData extends Resource

@export var entity_name: String = ""
@export var health: int = 100
@export var speed: float = 100.0
@export var abilities: Array[PackedScene] = []
```

Loaded resources are shared. Call `duplicate_deep()` (4.5+) before changing one at runtime.

### Thousands of Entities

Nodes are fine for hundreds. For thousands of simple things (bullets, crowds), keep the data in packed arrays in one node and draw with `MultiMeshInstance2D/3D`. See `godot-performance`.

## Changing Scenes

```gdscript
# Hand data to the next scene before it starts (4.6+)
func start_level(level: PackedScene, difficulty: int) -> void:
    var next := level.instantiate()
    next.difficulty = difficulty
    get_tree().change_scene_to_node(next)
```

For large levels, load in the background with `ResourceLoader.load_threaded_request()` and show a loading screen.

## Project Structure

Group by feature. What changes together lives together:

```
res://
├── core/                # Autoloads, event bus
├── features/
│   ├── combat/          # Scripts, scenes and resources of combat
│   ├── inventory/
│   └── dialogue/
├── levels/
├── ui/
└── assets/              # Art, audio and fonts that several features use
```

File names are `snake_case`: exported games are case-sensitive, Windows is not.

### Contracts Between Modules

Since 4.5, an abstract class states what a module must provide, and the compiler checks it:

```gdscript
@abstract class_name GameModule extends Node

@abstract func initialize() -> void
@abstract func shut_down() -> void
```

A script that extends `GameModule` without both functions does not compile.

## Version Notes

- **4.8**: a script can no longer inherit from a class defined inside itself. Move the inner class to its own file, or extend by path.
- **4.8**: `Node3D._enter_world()` and `_exit_world()` are gone. Use `_notification()` with `NOTIFICATION_ENTER_WORLD` and `NOTIFICATION_EXIT_WORLD`.
- **4.8**: removing many children at once is far faster, so pools made only to avoid that cost may no longer pay off. Measure.
- **4.8**: editor plugins with a main screen should use `EditorPlugin.add_dock()` with an `EditorDock`.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can show how the open project is built:

- **`scene_tree`** — Inspect scene hierarchy to audit composition patterns
- **`script_read`** / **`script_edit`** — Read and modify architecture scripts
- **`map_project`** — Graph of scenes and scripts

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Scene organization](https://docs.godotengine.org/en/stable/tutorials/best_practices/scene_organization.html)
- [Autoloads versus regular nodes](https://docs.godotengine.org/en/stable/tutorials/best_practices/autoloads_versus_regular_nodes.html)
- [Project organization](https://docs.godotengine.org/en/stable/tutorials/best_practices/project_organization.html)
- [When and how to avoid using nodes for everything](https://docs.godotengine.org/en/stable/tutorials/best_practices/node_alternatives.html)
