---
name: godot-48-migration
description: "Godot 4.8 migration guide: breaking changes, .NET 10, changed defaults, the new Android build layout, and what 4.8 adds, with a step-by-step upgrade for existing Godot 4.x projects. Use when upgrading a Godot project to version 4.8 or asking what is new in 4.8."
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
    - migration
    - godot-4.8
    - breaking-changes
  created: 2026-12-24
---

# Godot 4.8 Migration Guide

Upgrading a project to Godot 4.8, from 4.7 or earlier. Most 4.7 projects open without changes. C# projects and editor plugins need work.

Coming from 4.6 or earlier? Read `godot-47-migration` too: changes add up. Upgrade in one go, but go through the notes of each version in order.

## Step by Step

### 1. Commit

Everything in version control, working tree clean. 4.8 saves scenes and resources in a slightly different layout, so going back means going back in Git.

### 2. Prepare the Tools

- **C#**: install the **.NET 10** SDK. Visual Studio 2022 cannot build for it: use Visual Studio 2026, Rider or VS Code
- **Export templates** for 4.8, on build machines too
- **Add-ons**: look for versions that support 4.8. Native ones (GDExtension) above all

### 3. Convert

Open the project in 4.8 and run **Project > Tools > Upgrade Project Files**. It saves all scenes and resources once, so the layout changes land in one commit of their own instead of spreading over the next months.

### 4. Look for What Broke

```bash
godot --headless --path . --import 2>&1 | grep -E "ERROR|WARNING"
```

The exit code is 0 even when scripts are broken, so read the output. Then search for the items below.

### 5. Test

Menus with keyboard and gamepad, fullscreen switching, animation blending, exports on every platform.

## Breaking Changes

### GDScript and Engine

| Change | Search for | Do |
|--------|-----------|-----|
| A script cannot inherit from its own inner class | `extends` with a class from the same file | Move the class to its own file |
| `Node3D._enter_world()`, `_exit_world()` removed | `_enter_world` | `_notification()` with `NOTIFICATION_ENTER_WORLD` / `NOTIFICATION_EXIT_WORLD` |
| `ClassDB.can_instantiate()` ignores script classes | `can_instantiate` | `ProjectSettings.get_global_class_list()` |
| `Image.compress()`, `compress_from_channels()`: `astc_format` became `profile` | `.compress(` | Pass an `Image.COMPRESS_PROFILE_*` value |
| `AnimationNodeBlendSpace2D.triangles` removed | `triangles` | Use the methods of the class |
| `LookAtModifier3D.is_interpolating()` returned the opposite | `is_interpolating` | Remove the `not` you added |
| Bone follower nodes have physics interpolation off by default | `BoneAttachment3D` | Set `physics_interpolation_mode` if you relied on it |
| `CompositorEffect` depth is resolved after the transparent pass only on request | `CompositorEffect` | `access_resolved_depth = true` |
| `OS.alert()` on Android waits for the player | `OS.alert` | Do not use it in the middle of the game |
| Touch no longer sends a second press to buttons | Own protection against double presses | Remove it |

### New Warnings

- Strings used as comments (`"""text"""`): use `#` or `##`
- `@onready var x = $Node as Type`: write `@onready var x: Type = $Node`

### C#

- .NET 10: `<TargetFramework>net10.0</TargetFramework>` and `Godot.NET.Sdk/4.8.0`
- Rebuild all assemblies, add-ons included
- `DisplayServer.OrientationChanged` passes `DisplayServer.SensorOrientation` instead of `int`

### Editor Plugins and GDExtension

- The 2D, 3D, Script and other main screens are docks. `EditorInterface.get_editor_main_screen()` is deprecated and no longer returns the real thing. Use an `EditorDock` with `EditorPlugin.add_dock()`
- `ScriptEditor` inherits `EditorDock`
- GDExtension classes may not register a member that a parent class already has: "Object 'X' already has member 'Y'"

### Android

- `res://android/build` has a new layout. With a custom Gradle build, install the template again and move your changes: `GodotApp.java` and `res/` are now below `dataLib/src/main/`
- The editor can install the Java and Android SDKs: **Project > Setup Android Build**

## Changed Behavior

**All projects:**

- **Alt+Enter toggles fullscreen** (Ctrl+Cmd+F on macOS). Your own toggle on the same keys now cancels it. Remove yours, change the action `ui_toggle_fullscreen`, or turn off `display/window/size/enable_toggle_fullscreen_shortcut`
- **Gyros calibrate themselves.** Games with gyro aiming should turn it off during play and on in menus:

```gdscript
func set_menu_open(open: bool) -> void:
    for device in Input.get_connected_joypads():
        Input.set_joy_motion_sensors_auto_calibration_enabled(device, open)
```

**New projects only.** Upgraded ones keep the old behavior until you change it:

| Setting | New default | Effect |
|---------|-------------|--------|
| `gui/common/auto_focus_strategy` | 1 (Balloon) | Better menu navigation. The old one is called Legacy |
| `input_devices/joypads/ignore_joypad_on_unfocused_application` | `true` | No gamepad input in the background |
| `rendering/lights_and_shadows/multi_bounce_occlusion/enabled` | `true` | Ambient occlusion gets lighter and more colorful |

## What to Use Now

| Feature | Replaces | Skill |
|---------|----------|-------|
| `Trail3D` | Trail add-ons, hand-made ribbon meshes | `godot-shaders-vfx` |
| `intersect_ray_into()` and similar | Dictionaries from physics queries | `godot-physics` |
| `get_velocity_at_position()` on rigid bodies | Own formula with angular velocity | `godot-physics` |
| Theme sounds | A signal per button for click sounds | `godot-ui` |
| `resize_font_to_fit` | Own loops that shrink text | `godot-ui` |
| `SpinBox.format` | `prefix`, `suffix` (deprecated) | `godot-ui` |
| `FuzzySearch` | `contains()` in search fields | `godot-ui` |
| Animation node observers | Timers that guess the end of a one-shot | `godot-animation` |
| Texture streaming (experimental) | Manual texture quality levels | `godot-performance` |
| Contact shadows | Fake blob shadows for small objects | `godot-shaders-vfx` |
| `long_press`, joypad touchpads | Own timers, not available before | `godot-input` |
| `OS.get_preferred_locales()` | Only the first language of the system | `godot-i18n` |
| Resumable `HTTPRequest` downloads | Starting again from zero | `godot-networking` |
| `[IgnoreMember]` | Naming tricks in C# | `godot-csharp-patterns` |

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help with an upgrade:

- **`file_search`** — Search for the patterns above across the project
- **`project_settings_read`** — Check the settings that keep their old value
- **`class_db_info`** — Look up a changed method in the running version

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Upgrading from Godot 4.7 to 4.8](https://docs.godotengine.org/en/stable/tutorials/migrating/upgrading_to_godot_4.8.html)
- [Godot 4.8 release](https://godotengine.org/releases/4.8/)
- [Godot 4.7 migration](../godot-47-migration/SKILL.md)
