---
name: godot-47-migration
description: "Godot 4.7 migration guide: breaking changes, changed defaults and new features (HDR output, AreaLight3D, VirtualJoystick, awaiting tweens, Perfetto tracing) for existing Godot 4.x projects. Use when upgrading a project to 4.7, or through 4.7 on the way to 4.8."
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
    - godot-4.7
    - breaking-changes
  created: 2026-06-20
---

# Godot 4.7 Migration Guide

Upgrading a project from 4.6 to 4.7. Going on to 4.8? Read this first, then `godot-48-migration`.

## Steps

1. Commit everything
2. Open the project in the new version and run **Project > Tools > Upgrade Project Files**
3. Run `godot --headless --path . --import` and read the output for errors
4. Go through the changes below
5. Test every target platform

## Changes That Need Attention

| Area | Change | Do |
|------|--------|-----|
| Animation | Blend spaces have `sync_mode` instead of the boolean `sync` | If walk and run drift apart, set it again on each blend space |
| Animation | `LookAtModifier3D.relative` is off by default | Turn it on for nodes that relied on it |
| Audio | The default `area_mask` of positional players is 0, not 1 | If areas with **Audio Bus Override** stopped working, set the mask to layer 1 |
| Audio | `AudioEffectSpectrumAnalyzer.tap_back_pos` removed | Remove it |
| Jolt | `WorldBoundaryShape3D.plane.d` has the opposite sign | Flip the sign |
| Jolt | `SoftBody3D` weighs 1 kg in total by default, not 1 kg per point, and its stiffness acts differently | Set mass and stiffness again, then test |
| Jolt | `Area3D` reports soft bodies | Check the type in `body_entered` |
| 2D | Antialiased lines are thinner: the feather is no longer added | Raise the line width |
| UI | `RichTextLabel.add_image()`: sizes are `float`, percent flags became units | Use `ImageUnit` |
| Input | Keyboard and mouse events no longer have device 0 | Check the event type, or compare with `InputEvent.DEVICE_ID_KEYBOARD` and `DEVICE_ID_MOUSE` |
| GDScript | A function that overrides one with a typed return needs an explicit `return` | Add it |
| GDScript | Changing one element of a packed array property no longer calls its setter | Assign the whole array |
| Shaders | The `LinearToSRGB` visual shader node no longer clamps in Forward+ and Mobile | Add a `Clamp` node |

New projects start with stretch mode `canvas_items` and aspect `expand`; upgraded ones keep theirs. The editor and exported games need macOS 11 or later.

## New in 4.7

### Waiting Inside a Tween

`tween_await()` is a **step that waits for a signal**. To wait for the tween itself, `await tween.finished` as before.

```gdscript
func open_chest() -> void:
    var tween := create_tween()
    tween.tween_property($Lid, "rotation:x", -1.5, 0.5)
    tween.tween_callback($AnimationPlayer.play.bind("sparkle"))
    tween.tween_await($AnimationPlayer.animation_finished).set_timeout(3.0)
    tween.tween_property($Item, "position:y", 1.0, 0.4)
    await tween.finished
```

### The Rest

| Feature | Skill |
|---------|-------|
| `VirtualJoystick`: touch joystick that presses input actions | `godot-input` |
| `offset_transform_*`: animate controls inside containers | `godot-ui` |
| Search field in `PopupMenu` | `godot-ui` |
| HDR output on capable screens | `godot-project-setup` |
| `AreaLight3D`: light from a rectangle. Expensive | `godot-performance` |
| `DrawableTexture2D`: paint into a texture at runtime | `godot-shaders-vfx` |
| Nearest-neighbor scaling of the 3D resolution | `godot-performance` |
| Android export templates with Perfetto tracing | `godot-performance` |

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help with an upgrade:

- **`file_search`** — Search for the patterns above across the project
- **`project_settings_read`** — Check current settings before and after
- **`class_db_info`** — Look up a changed method in the running version

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Upgrading from Godot 4.6 to 4.7](https://docs.godotengine.org/en/stable/tutorials/migrating/upgrading_to_godot_4.7.html)
- [Godot 4.8 migration](../godot-48-migration/SKILL.md)
