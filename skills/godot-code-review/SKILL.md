---
name: godot-code-review
description: "Reviews Godot projects for common pitfalls, performance issues, memory leaks, and anti-patterns. Provides a performance checklist, code style guidelines, and memory management review. Use when reviewing Godot GDScript or C# code."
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
    - code-review
    - performance
    - anti-patterns
  created: 2026-06-20
---

# Godot Code Review Guide

Review patterns for Godot projects. Start with what the compiler already knows, then read.

## Let Godot Look First

```bash
godot --headless --path . --import                                   # Registers global classes
godot --headless --path . --check-only --script res://player.gd      # Exit code 1 on a parse error
```

In **Project Settings > Debug > GDScript**, raise these from Ignore to Warn or Error: `untyped_declaration`, `unsafe_property_access`, `unsafe_method_access`.

## Common Pitfalls

### Movement in _process()

```gdscript
# BAD: moves through walls, and depends on the frame rate
func _process(delta: float) -> void:
    position += velocity * delta

# GOOD: bodies move in the physics step. move_and_slide() applies delta itself
func _physics_process(_delta: float) -> void:
    move_and_slide()
```

### Fragile Node References

```gdscript
# BAD: breaks when a node moves, and searches the tree every time
func flash() -> void:
    get_node("../../UI/HUD/HealthBar").value = 5

# GOOD
@onready var sprite: Sprite2D = $Sprite2D          # Own child, typed
@onready var health_bar: ProgressBar = %HealthBar  # Unique name, may move within the scene
@export var target: Node2D                         # Outside this scene
```

Flag `$Sprite2D as Sprite2D`: a wrong type silently becomes `null`. The type hint raises an error instead. 4.8 warns about it (`onready_with_cast`).

### Signal Connections

Godot disconnects a node's own methods when that node is freed. Two cases remain:

```gdscript
# Fine: ends with this node
func _ready() -> void:
    EventBus.level_completed.connect(_on_level_completed)

func _on_level_completed(level_id: int) -> void:
    print(level_id)

# Problem 1: a lambda that uses a local variable is not tied to this node, so it runs after the node is gone.
# Keep the Callable, or use a method with bind()
var _callback: Callable

func watch(label: Label) -> void:
    _callback = func(id: int): label.text = str(id)
    EventBus.level_completed.connect(_callback)

# Problem 2: a node that leaves and enters the tree again connects twice, if it connects in _enter_tree()
func _exit_tree() -> void:
    if _callback.is_valid() and EventBus.level_completed.is_connected(_callback):
        EventBus.level_completed.disconnect(_callback)
```

### Freed Objects

```gdscript
func attack() -> void:
    await get_tree().create_timer(0.5).timeout
    # Anything may have been freed while waiting
    if not is_instance_valid(target):
        return
    target.take_damage(10)
```

Every `await` deserves this question: what if the scene changed meanwhile?

### Shared Resources

```gdscript
# BAD: every enemy that uses this .tres loses health
func hurt() -> void:
    stats.health -= 10

# GOOD: a copy per enemy
func _ready() -> void:
    stats = stats.duplicate_deep()  # 4.5+
```

## Which Callback

| Use Case | Callback |
|----------|----------|
| Movement, forces, physics queries | `_physics_process` |
| Camera, UI, visual effects | `_process` |
| Setup that needs the children | `_ready` (once) |
| Setup each time the node enters the tree | `_enter_tree` |
| Cleanup | `_exit_tree` |
| One key press | `_unhandled_input` |
| Clicks on a 3D or 2D body | the `input_event` signal |

## Checklist

### Correctness
- [ ] Return values of `load()`, `FileAccess.open()` and everything that returns `Error` are checked
- [ ] No adding or removing of collision objects inside physics callbacks without `call_deferred()`
- [ ] RPCs with `"any_peer"` validate the sender and the values
- [ ] Nodes created with `new()` or `instantiate()` are added to the tree or freed
- [ ] `RefCounted` objects do not refer to each other in a circle (nodes do not have this problem)

### Performance
- [ ] No `load()`, `get_nodes_in_group()` or string building every frame
- [ ] Variables are typed: typed GDScript runs faster
- [ ] Per-frame raycasts reuse their query and result objects (`intersect_ray_into()`, 4.8)
- [ ] Nodes with an empty `_process()` have it removed

### GDScript Style
- Tabs for indentation in script files, as the official style guide and the editor do
- `snake_case` functions, variables and files; `PascalCase` classes; `CONSTANT_CASE` constants
- Order: `class_name`, `extends`, signals, enums, constants, exports, variables, built-in methods, own methods
- `##` for documentation comments. Strings used as comments warn since 4.8

### C# Style
- `PascalCase` for types, methods and properties, `_camelCase` for private fields
- Classes that extend a Godot type are `partial`
- `-=` for every event subscription to a custom signal, in `_ExitTree()`

## Outdated API to Flag

| Found | Replace With |
|-------|--------------|
| `yield`, `onready var`, `export var`, `.instance()` | Godot 3. `await`, `@onready`, `@export`, `.instantiate()` |
| `TileMap` | `TileMapLayer` |
| `SkeletonIK3D` | The solvers of 4.6, see `godot-inverse-kinematics` |
| `SpinBox.prefix`, `suffix` | `format` (4.8) |
| `sync` of blend spaces | `sync_mode` (4.7) |
| `Image.compress(…, astc_format)` | `profile` (4.8) |
| `EditorInterface.get_editor_main_screen()` | `EditorPlugin.add_dock()` (4.8) |
| Own Alt+Enter fullscreen toggle | Built in since 4.8, so it now toggles twice |
| `ClassDB.can_instantiate()` for script classes | `ProjectSettings.get_global_class_list()` (4.8) |

## Quick Review Commands

```bash
# Movement in the wrong callback
grep -rn -A8 "func _process" --include="*.gd" . | grep -E "velocity|move_and|position \+="

# Node paths that climb up
grep -rnE "get_node\(\"\.\.|\\$\"\.\." --include="*.gd" .

# Godot 3 leftovers
grep -rnE "yield\(|^onready |^export |\.instance\(\)|PoolStringArray" --include="*.gd" .

# Strings used as comments (warns in 4.8)
grep -rnE '^\s*"""' --include="*.gd" .
```

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can support a review:

- **`script_read`** — Read any script file for review without opening the editor
- **`script_validate`** — Validate the syntax of a script
- **`file_search`** — Search across all project files for patterns
- **`file_browse`** — List project directories to verify structure
- **`class_db_info`** — Verify methods/properties exist before flagging issues

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [GDScript style guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html)
- [GDScript warning system](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/warning_system.html)
- [C# style guide](https://docs.godotengine.org/en/stable/tutorials/scripting/c_sharp/c_sharp_style_guide.html)
- [Upgrading to Godot 4.8](https://docs.godotengine.org/en/stable/tutorials/migrating/upgrading_to_godot_4.8.html)
