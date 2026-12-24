---
name: godot-project-setup
description: "Scaffolds a new Godot 4.x project with folder structure, project settings, .gitignore, .gitattributes, .gdignore, export presets, and GDScript or C# setup. Use when creating a new Godot game or app."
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
    - project-setup
    - scaffolding
    - export-presets
  created: 2026-06-20
---

# Godot 4.x Project Setup

Create a Godot project that is ready for version control, agents and export.

## Quick Start

```bash
# From the root of this package
./scripts/new-godot-project.sh MyGame /path/to/output
```

## Directory Structure

```
MyGame/
├── .gitignore
├── .gitattributes
├── project.godot
├── export_presets.cfg     # Safe to commit: passwords go to .godot/export_credentials.cfg
├── scenes/                # .tscn
│   ├── entities/
│   ├── levels/
│   └── ui/
├── scripts/               # .gd, .cs
│   ├── core/              # Autoloads
│   ├── entities/
│   ├── levels/
│   └── ui/
├── resources/             # .tres: items, themes, settings
└── assets/                # Textures, audio, fonts, models
```

`snake_case` for files and folders. Small games may keep each scene next to its script instead.

## project.godot

`config/features` names the version the project was last saved with.

```ini
config_version=5

[application]

config/name="My Game"
run/main_scene="res://scenes/main.tscn"
config/features=PackedStringArray("4.8", "Forward Plus")
config/icon="res://icon.svg"

[display]

window/size/viewport_width=1280
window/size/viewport_height=720
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"

[physics]

3d/physics_engine="Jolt Physics"
common/physics_interpolation=true

[rendering]

renderer/rendering_method="forward_plus"
```

| Renderer | `rendering_method` | Feature tag | For |
|----------|--------------------|-------------|-----|
| Forward+ | `forward_plus` | `"Forward Plus"` | Desktop 3D |
| Mobile | `mobile` | `"Mobile"` | Phones, standalone XR |
| Compatibility | `gl_compatibility` | `"GL Compatibility"` | Web, 2D, old hardware |

### Settings New Projects Get in 4.8

The Project Manager writes these into **new** projects. A hand-written `project.godot`, or an upgraded one, keeps the old behavior until you add them:

```ini
[gui]

common/auto_focus_strategy=1

[input_devices]

joypads/ignore_joypad_on_unfocused_application=true

[rendering]

lights_and_shadows/multi_bounce_occlusion/enabled=true
```

In order: better keyboard and gamepad navigation in menus ("Balloon"), no gamepad input while the window has no focus, and more natural ambient occlusion in Forward+.

Alt+Enter toggles fullscreen by default in **all** projects since 4.8. Turn it off with `window/size/enable_toggle_fullscreen_shortcut=false` under `[display]`.

### Input Actions

Do not write `[input]` by hand: each event is a long serialized object, and one mistake makes the whole project file unreadable. Use Project Settings > Input Map, or a script:

```gdscript
# godot --headless --path . -s res://tools/add_input.gd
extends SceneTree

const KEYS: Dictionary[String, Key] = {
    "move_left": KEY_A, "move_right": KEY_D, "move_up": KEY_W, "move_down": KEY_S, "jump": KEY_SPACE,
}

func _init() -> void:
    for action in KEYS:
        var event := InputEventKey.new()
        event.physical_keycode = KEYS[action]
        ProjectSettings.set_setting("input/" + action, {"deadzone": 0.2, "events": [event]})
    ProjectSettings.save()
    quit()
```

## Version Control

`.gitignore`:

```
.godot/
/android/
*.translation
```

Commit `*.import` and `*.uid` files: they hold import settings and the IDs that scenes refer to. C# projects commit `*.csproj` and `*.sln` too.

`.gitattributes`:

```
* text=auto eol=lf
```

### .gdignore

An empty file named `.gdignore` hides its folder from Godot. Use it for documents and source art. **Never** put it into `assets/`: nothing in there would be importable.

## Autoloads

Project Settings > Globals > Autoload, or:

```ini
[autoload]

EventBus="*res://scripts/core/event_bus.gd"
GameManager="*res://scripts/core/game_manager.gd"
```

The `*` makes it available by name. The order in the list is the order of loading.

## C# Projects

Needs the .NET edition of Godot and, for 4.8, the **.NET 10** SDK. **Project > Tools > C# > Create C# Solution** makes the `.csproj` and `.sln`. To pin the SDK, add `global.json`:

```json
{ "sdk": { "version": "10.0.100", "rollForward": "latestFeature" } }
```

## HDR Output (4.7+)

For screens that can show it: iOS, Linux on Wayland, macOS, visionOS and Windows. Not on Android, X11 or the web.

```ini
[display]

window/hdr/request_hdr_output=true

[rendering]

viewport/hdr_2d=true
rendering_device/driver.windows="d3d12"
```

Then avoid what only works in SDR: Filmic or ACES tone mapping, Soft Light glow, and color correction. AgX, Reinhard and Linear are fine.

## Export Targets

| Target | Notes |
|--------|-------|
| Windows | D3D12 by default in new projects since 4.6 |
| Linux | x86_64 and arm64. Vulkan, or OpenGL with Compatibility |
| macOS | 4.8 can export for one architecture instead of Universal |
| Android | 4.8 installs the Android and Java SDKs for you: **Project > Setup Android Build**. Can also export an AAR to embed in another app |
| iOS, visionOS | Final build needs a Mac with Xcode |
| Web | Compatibility renderer only, no C# |

Command line export: `godot-headless-workflow`.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can set up the open project:

- **`project_settings_read`** — Read current project.godot settings
- **`project_settings_set`** — Modify project settings
- **`file_browse`** — List project directories to verify scaffold structure
- **`file_write`** — Write configuration files directly

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Project organization](https://docs.godotengine.org/en/stable/tutorials/best_practices/project_organization.html)
- [Version control systems](https://docs.godotengine.org/en/stable/tutorials/best_practices/version_control_systems.html)
- [Multiple resolutions](https://docs.godotengine.org/en/stable/tutorials/rendering/multiple_resolutions.html)
- [HDR output](https://docs.godotengine.org/en/stable/tutorials/rendering/hdr_output.html)
- [Exporting projects](https://docs.godotengine.org/en/stable/tutorials/export/exporting_projects.html)
