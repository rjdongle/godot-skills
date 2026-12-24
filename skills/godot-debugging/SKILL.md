---
name: godot-debugging
description: "Debugging workflow for Godot 4.x: print vs push_error, editor output window, debugger panel, profiling with built-in profiler, network debugging, export/build troubleshooting. Use when debugging Godot games or resolving Godot-specific errors."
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
    - debugging
    - profiling
    - error-handling
  created: 2026-06-20
---

# Godot Debugging Guide

Comprehensive debugging workflow and common issue resolution for Godot 4.x.

## Output Methods

### print() vs push_error() vs push_warning()

```gdscript
# print() — General output. Arguments are joined without spaces
print("Debug: position = ", position)
print("Debug: player health = ", player_health)

# Formatting
print("Player %s has %d health" % [player_name, health])
print_rich("[color=green]Saved[/color]")  # BBCode
prints("a", "b")                          # Separated by spaces
print_stack()                             # Where was this called from?

# push_error() — Shows in the Errors tab with a stack trace. Does not stop the code
push_error("Failed to load resource: ", resource_path)

# push_warning() — Shows in yellow, non-fatal issues
push_warning("Missing animation for state: ", state)

# load() returns null on failure — check before use
var data = load(risky_path)
if data == null:
    push_error("Could not load resource at: %s" % risky_path)

# Functions that return an Error are only useful if you look at it
var err := get_tree().change_scene_to_file("res://level.tscn")
if err != OK:
    push_error("Failed to change scene: %s" % error_string(err))

# assert() — stops in the debugger. Removed from release builds, so never put needed code in it
assert(player_health >= 0, "Health went negative")
```

### Output Panel

The **Output** panel at the bottom of the editor shows prints, warnings and errors, with filters and search. A running game also writes them to `user://logs/godot.log` (Project Settings > Debug > File Logging).

To send messages elsewhere, such as an on-screen console, add your own logger (4.5+):

```gdscript
class MyLogger extends Logger:
    # Called from any thread. Do not print or push errors in here
    func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
            _editor_notify: bool, _error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
        var text := rationale if rationale else code
        record.call_deferred("%s:%d %s" % [file, line, text])

    func record(_text: String) -> void:
        pass  # Keep it, show it, send it

func _ready() -> void:
    OS.add_logger(MyLogger.new())
```

## Debugger Panel

### Built-in Debugger Features

The **Debugger** panel at the bottom has these tabs:

1. **Stack Trace** — Opens at a breakpoint or error: step, continue, inspect variables
2. **Errors** — Errors and warnings of the running game, with stack traces
3. **Evaluator** — Run expressions while the game is paused at a breakpoint
4. **Profiler** — Time per function
5. **Visual Profiler** — CPU and GPU time per rendering step
6. **Monitors** — Graphs of FPS, memory, draw calls, orphan nodes
7. **Video RAM** — What uses graphics memory
8. **Misc** — Last clicked control
9. **Network Profiler** — Multiplayer traffic and RPC counts

Set a breakpoint by clicking left of a line number, or write `breakpoint` in the code.

### Inspecting a Running Game

- The **Scene** dock gets a **Remote** tab while the game runs. Select a node there to see and change its live properties.
- **Debug > Visible Collision Shapes**, **Visible Paths** and **Visible Navigation** draw them in the running game.
- To debug on another device, use **Debug > Deploy with Remote Debug**, or start an exported debug build with `--remote-debug tcp://<your-ip>:6007`.

## Profiling Workflow

### CPU Profiler

**Debugger > Profiler > Start**, play the slow part, then **Stop**. Click the graph to see the functions of that frame.

- **Inclusive** counts what a function calls, **Self** does not. Sort by Self to find the expensive code.
- **Frame time** should stay under 16.67 ms for 60 FPS
- **Physics time** counts per tick, 60 per second by default

GDScript runs slower while it is being profiled. Compare numbers with each other, not with a release build.

### Visual Profiler

**Debugger > Visual Profiler** shows CPU and GPU time of shadows, transparency, post-processing and so on. Use it when scripts are fast but frames are slow. Turn off V-Sync first, or waiting looks like work.

### Memory

**Debugger > Monitors** draws memory, object, resource and node counts over time. What grows while you do the same thing again leaks. **Orphan Nodes** are removed from the tree but never freed:

```gdscript
Node.print_orphan_nodes()  # Debug builds only
```

The **ObjectDB Profiler** tab (4.6+) compares two snapshots and lists the objects that were added.

## Running Without the Editor

**Godot ends with exit code 0 after script errors**, for `--import` and for a normal run. In CI and in scripts, search the output:

```bash
godot --headless --path . --quit-after 300 2>&1 | tee run.log
grep -E "^(SCRIPT |SHADER |USER )?ERROR:" run.log && echo "FAILED"
```

`--check-only --script x.gd` reports autoloads as undeclared. That is not an error in the script. See `godot-headless-workflow`.

## Common Error Patterns & Fixes

### `Could not find type "X" in the current scope.`
- **Cause:** The `class_name` is missing, misspelled, or the script that has it does not compile
- **Fix:** Fix the errors in that script first. After changes outside the editor, run `godot --headless --import` so that global classes are found

### `Node not found: "X" (relative to "...")`
- **Cause:** Wrong path or renamed node, or access before the node is in the tree
- **Fix:** Use `@onready`, and unique names (`%HealthBar`) for nodes that may move

### `Cannot call method 'x' on a null value.`
- **Cause:** The variable was never set. Often the error above came first
- **Fix:** Read the first error, not the last. Check exported references in the inspector

### `Invalid access to property or key 'x' on a base object of type 'Node2D'.`
- **Cause:** The object is not what you think, or the property does not exist
- **Fix:** Type the variable (`var enemy: Enemy`), so that the editor finds it before running. Test with `is` or `has_method()`

### `Signal 'x' is already connected to given callable ...`
- **Cause:** Connected in the editor and in code, or `_ready()` code that runs again
- **Fix:** Keep one of the two, or test `is_connected()` first

### `Can't change this state while flushing queries. Use call_deferred() or set_deferred() ...`
- **Cause:** Adding, removing or disabling collision objects inside a physics callback
- **Fix:** `shape.set_deferred("disabled", true)` or `add_child.call_deferred(node)`

### Export Errors

| Symptom | Cause | Fix |
|-------|-------|-----|
| "No export template found at the expected path" | Templates missing or of another version | Editor > Manage Export Templates |
| Android export fails | Java SDK or Android SDK path not set | Editor Settings > Export > Android |
| Web build does not start | Opened from disk, or the server lacks the headers that threads need | Use a local web server, or export with Thread Support off |
| Works in the editor, file not found when exported | Capital letters differ, or the file type is not exported | Match the case exactly; add a filter under Export > Resources |

## Network Debugging

**Debug > Customize Run Instances** starts several copies of the game at once, each with its own arguments.

```gdscript
func print_network_state() -> void:
    print("Me: ", multiplayer.get_unique_id(), "  server: ", multiplayer.is_server())
    print("Peers: ", multiplayer.get_peers())
    var peer := multiplayer.multiplayer_peer
    print("Connected: ", peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED)

# Round trip time in milliseconds, with ENet
func get_ping(peer_id: int = 1) -> float:
    var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
    return enet.get_peer(peer_id).get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)
```

RPC errors about a missing node or a different checksum mean that the two sides do not have the same node path or the same `@rpc` functions.

## Version Notes

- **4.5+**: script backtraces in release builds: Project Settings > Debug > Settings > GDScript > Always Track Call Stacks
- **4.7+**: each release offers Android export templates with Perfetto tracing built in
- **4.8**: new warnings: strings used as comments (use `#`), and `@onready var x = $X as Type` (write `@onready var x: Type = $X`)
- **4.8**: **View Information** and **View Frame Time** also work in the 2D editor viewport
- **4.8**: `Performance.RENDER_STREAMING_TEXTURE_MEM_USED` shows what texture streaming uses
- **4.8**: release builds can no longer start the local debugger

## Debug Utility Functions

```gdscript
# The whole tree as text. Also: print_tree()
func log_tree() -> void:
    print(get_tree().root.get_tree_string_pretty())

# Draws over the game. Call queue_redraw() when the data changes
func _draw() -> void:
    if OS.is_debug_build():
        draw_rect(Rect2(-16, -16, 32, 32), Color.RED, false)

# A graph of your own under Debugger > Monitors
func _enter_tree() -> void:
    Performance.add_custom_monitor("game/enemies", _count_enemies)

func _exit_tree() -> void:
    Performance.remove_custom_monitor("game/enemies")

func _count_enemies() -> int:
    return get_tree().get_node_count_in_group("enemies")
```

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running (Phase 2), these tools provide live debugging capabilities:

- **`debugger_output`** — Read real-time debugger output from the running scene
- **`output_log`** — Read Godot's output log with level filtering (error/warning/info)
- **`scene_run` / `scene_stop`** — Start and stop scenes for testing fixes
- **`pause_resume`** — Pause execution to inspect state at breakpoints
- **`script_validate`** — Validate scripts without leaving the agent workflow
- **`scene_tree`** — Inspect runtime scene hierarchy for missing nodes

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Overview of debugging tools](https://docs.godotengine.org/en/stable/tutorials/scripting/debug/overview_of_debugging_tools.html)
- [Debugger panel](https://docs.godotengine.org/en/stable/tutorials/scripting/debug/debugger_panel.html)
- [The profiler](https://docs.godotengine.org/en/stable/tutorials/scripting/debug/the_profiler.html)
- [Logging](https://docs.godotengine.org/en/stable/tutorials/scripting/logging.html)
