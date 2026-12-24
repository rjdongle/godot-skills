---
name: godot-save-systems
description: "Save system patterns for Godot 4.x: resource-based saves, JSON vs binary serialization, versioning/migration strategies, cloud save integration, and corruption recovery. Use when implementing persistence in Godot games."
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
    - save-system
    - persistence
    - serialization
    - migration
  created: 2026-06-21
---

# Save Systems in Godot

Patterns for persisting game state reliably.

## Which Format

| Format | Good for | Watch out |
|--------|----------|-----------|
| **JSON** | Most games: readable, easy to migrate | Numbers become floats, no vectors without conversion |
| **`store_var()`** | Large or frequent saves: compact, keeps Godot types | Not readable |
| **`ConfigFile`** | Settings | Not for much data |
| **`.tres` / `.res`** | Data that ships with the game, saves during development | **Can contain scripts.** Loading one from a stranger or a cloud folder runs their code |

Always write to `user://`. `res://` is read-only in exported games.

## Collecting the Data

Each object says what it wants to keep. Values only, no nodes:

```gdscript
# player.gd, in the group "persistent"
extends CharacterBody2D

var health := 100

func save_state() -> Dictionary:
    return {position = global_position, health = health}

func load_state(state: Dictionary) -> void:
    global_position = state.get("position", global_position)
    health = state.get("health", health)
```

## Save Manager

```gdscript
# save_manager.gd, an autoload named "SaveManager"
extends Node

const VERSION := 2

func get_path_of(slot: int) -> String:
    return "user://save_%d.json" % slot

func has_save(slot: int) -> bool:
    return FileAccess.file_exists(get_path_of(slot))

func save_game(slot: int) -> Error:
    var states := {}
    for node in get_tree().get_nodes_in_group("persistent"):
        states[str(node.get_path())] = node.save_state()
    var data := {
        version = VERSION,
        saved_at = Time.get_unix_time_from_system(),
        scene = get_tree().current_scene.scene_file_path,
        states = states,
    }
    # from_native() keeps integers, vectors and colors intact (4.4+)
    return _write_safely(get_path_of(slot), JSON.stringify(JSON.from_native(data), "\t"))

func load_game(slot: int) -> Error:
    var data := _read(get_path_of(slot))
    if data.is_empty():
        data = _read(get_path_of(slot) + ".bak")
    if data.is_empty():
        return ERR_FILE_CORRUPT
    data = _migrate(data)

    var error := get_tree().change_scene_to_file(data.scene)
    if error != OK:
        return error
    await get_tree().scene_changed  # 4.5+
    for path: String in data.states:
        var node := get_node_or_null(path)
        if node:
            node.load_state(data.states[path])
    return OK

func delete_save(slot: int) -> void:
    for path in [get_path_of(slot), get_path_of(slot) + ".bak"]:
        if FileAccess.file_exists(path):
            DirAccess.remove_absolute(path)

## A crash or a full disk while writing must not destroy the old save.
func _write_safely(path: String, text: String) -> Error:
    var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
    if file == null:
        return FileAccess.get_open_error()
    if not file.store_string(text):
        return ERR_FILE_CANT_WRITE
    file.close()
    if FileAccess.file_exists(path):
        DirAccess.rename_absolute(path, path + ".bak")
    return DirAccess.rename_absolute(path + ".tmp", path)

func _read(path: String) -> Dictionary:
    if not FileAccess.file_exists(path):
        return {}
    var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
    if parsed == null:
        return {}
    var data: Variant = JSON.to_native(parsed)
    return data if data is Dictionary and data.has("version") else {}
```

`load_game()` waits, so call it with `await`.

Objects created during play (dropped items, spawned enemies) are not in the scene after loading. Save their scene path and position in a list of their own, and create them again.

## Versioning and Migration

Raise `VERSION` whenever the format changes, and add one step. Old saves run through all the steps after theirs:

```gdscript
func _migrate(data: Dictionary) -> Dictionary:
    if data.version < 2:
        # Version 2 renamed "hp" to "health"
        for state: Dictionary in data.states.values():
            if state.has("hp"):
                state.health = state.hp
                state.erase("hp")
        data.version = 2
    return data
```

Keep a few real saves of every released version, and load them in a test.

## Binary Saves

```gdscript
func write_binary(path: String, data: Dictionary) -> Error:
    var file := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
    if file == null:
        return FileAccess.get_open_error()
    file.store_var(data)  # Never with full_objects = true
    return OK

func read_binary(path: String) -> Dictionary:
    var file := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
    if file == null:
        return {}
    var data: Variant = file.get_var()
    return data if data is Dictionary else {}
```

`FileAccess.open_encrypted_with_pass()` keeps honest players from editing. The password is in your game, so it stops nobody else.

## Settings

```gdscript
const SETTINGS := "user://settings.cfg"

func save_volume(volume: float) -> void:
    var config := ConfigFile.new()
    config.load(SETTINGS)  # Keep the other values. Fails harmlessly the first time
    config.set_value("audio", "volume", volume)
    config.save(SETTINGS)

func load_volume() -> float:
    var config := ConfigFile.new()
    config.load(SETTINGS)
    return config.get_value("audio", "volume", 1.0)
```

## Save Slots with a Picture

```gdscript
func save_thumbnail(slot: int) -> void:
    await RenderingServer.frame_post_draw
    var image := get_viewport().get_texture().get_image()
    image.resize(320, 180)
    image.save_webp("user://save_%d.webp" % slot, true)

func load_thumbnail(slot: int) -> Texture2D:
    var image := Image.load_from_file("user://save_%d.webp" % slot)
    return ImageTexture.create_from_image(image) if image else null
```

## Auto-Save

```gdscript
extends Node

func _ready() -> void:
    var timer := Timer.new()
    timer.wait_time = 60.0
    timer.autostart = true
    timer.timeout.connect(_auto_save)
    add_child(timer)

func _auto_save() -> void:
    if SaveManager.save_game(0) != OK:
        push_warning("Auto-save failed")

func _notification(what: int) -> void:
    # Phones may end the game at any time after this
    if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
        _auto_save()
```

Saving at checkpoints is better than a timer in games where the player can be in a hopeless position.

## Cloud Saves

- **Steam**: Auto-Cloud syncs files under `user://` without code. Set the paths in Steamworks
- **Others**: define one interface and implement it per service

```gdscript
@abstract class_name CloudSaves extends RefCounted  # 4.5+

@abstract func upload(slot: int, data: PackedByteArray) -> Error
@abstract func download(slot: int) -> PackedByteArray
```

When local and cloud saves differ, show both with date and playtime, and let the player choose.

## Version Notes

- **4.8**: text resources (`.tres`) write each property of a nested object on its own line, so version control shows smaller changes. The first save of an old file rewrites more of it.
- **4.8**: `ResourceLoader.get_resource_type(path)` tells the type of a file without loading it.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help test saving and loading:

- **`script_read`** / **`script_edit`** — Read and modify save system scripts
- **`project_settings_read`** — Check the project name, which decides where `user://` is

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Saving games](https://docs.godotengine.org/en/stable/tutorials/io/saving_games.html)
- [File paths in Godot projects](https://docs.godotengine.org/en/stable/tutorials/io/data_paths.html)
- [JSON](https://docs.godotengine.org/en/stable/classes/class_json.html)
