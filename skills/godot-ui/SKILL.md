---
name: godot-ui
description: "UI systems for Godot 4.x: Control nodes, containers, anchors, themes, GUI sounds, focus and gamepad navigation, RichTextLabel, text that shrinks to fit, drag and drop, safe areas and accessibility. Use when building menus, HUDs, inventory screens, or any UI in Godot."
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
    - ui
    - control
    - container
    - theme
    - rich-text
  created: 2026-06-20
---

# UI Systems for Godot 4.x

Patterns for menus, HUDs and tools.

## Layout: Containers First

Containers place their children, and re-place them when text, language or window size changes. Position by hand only what floats.

| Container | Layout |
|-----------|--------|
| `VBoxContainer`, `HBoxContainer` | Column, row. `reverse_sort` turns the order around (4.8) |
| `GridContainer` | Grid with fixed columns |
| `HFlowContainer`, `VFlowContainer` | Wraps like text |
| `MarginContainer` | Space around one child |
| `CenterContainer` | Centers one child |
| `PanelContainer` | Background behind one child |
| `ScrollContainer` | Scrolls one child |
| `AspectRatioContainer` | Keeps proportions |
| `TabContainer`, `FoldableContainer` (4.5+) | Shows one part at a time |

```gdscript
func build_menu() -> void:
    var margin := MarginContainer.new()
    for side in ["left", "top", "right", "bottom"]:
        margin.add_theme_constant_override("margin_" + side, 16)
    add_child(margin)
    margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 8)
    margin.add_child(column)

    for text in ["Continue", "Options", "Quit"]:
        var button := Button.new()
        button.text = text
        column.add_child(button)
    column.get_child(0).grab_focus()  # Or keyboard and gamepad have nowhere to start
```

### Size Flags

What a child does with the space its container gives it:

```gdscript
func set_flags(sidebar: Control, content: Control, icon: Control) -> void:
    sidebar.custom_minimum_size.x = 200
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL  # Takes the space that is left
    content.size_flags_stretch_ratio = 2.0                    # Twice as much as other expanding children
    icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER     # Keeps its size, centered
```

### Anchors

For the parent of all containers, and for things without a container. Anchors are fractions of the parent, offsets are pixels from there:

```gdscript
func place(health_bar: Control, dialog: Control) -> void:
    # Presets set anchors only. This one also moves the control there
    dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER)

    # Along the top edge, 20 pixels from each side
    health_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
    health_bar.offset_left = 20
    health_bar.offset_right = -20
    health_bar.offset_bottom = 40
```

### Window Sizes and Notches

Set `display/window/stretch/mode = "canvas_items"` and `aspect = "expand"`, then test wide, tall and small. On phones, keep clear of the camera cutout:

```gdscript
extends MarginContainer

func _ready() -> void:
    get_viewport().size_changed.connect(_fit)
    _fit()

func _fit() -> void:
    var safe := DisplayServer.get_display_safe_area()
    var window := DisplayServer.window_get_size()
    var scale_factor := get_viewport_rect().size.x / window.x
    add_theme_constant_override("margin_left", int(safe.position.x * scale_factor))
    add_theme_constant_override("margin_top", int(safe.position.y * scale_factor))
    add_theme_constant_override("margin_right", int(maxi(window.x - safe.end.x, 0) * scale_factor))
    add_theme_constant_override("margin_bottom", int(maxi(window.y - safe.end.y, 0) * scale_factor))
```

## Themes

One `Theme` resource for the whole game: **Project Settings > GUI > Theme > Custom**. Edit it in the theme editor, or in code:

```gdscript
func make_theme(font: Font) -> Theme:
    var theme := Theme.new()
    theme.default_font = font
    theme.default_font_size = 18

    var normal := StyleBoxFlat.new()
    normal.bg_color = Color("2b3a55")
    normal.set_corner_radius_all(6)
    normal.set_content_margin_all(10)
    var hover: StyleBoxFlat = normal.duplicate()
    hover.bg_color = normal.bg_color.lightened(0.15)

    theme.set_stylebox("normal", "Button", normal)
    theme.set_stylebox("hover", "Button", hover)
    theme.set_color("font_color", "Button", Color.WHITE)

    # A variation: a Button with other colors. Use it with theme_type_variation = "DangerButton"
    theme.set_type_variation("DangerButton", "Button")
    var danger: StyleBoxFlat = normal.duplicate()
    danger.bg_color = Color("a33")
    theme.set_stylebox("normal", "DangerButton", danger)
    return theme
```

Exceptions for a single control:

```gdscript
func highlight(button: Button) -> void:
    button.add_theme_color_override("font_color", Color.GOLD)
    button.add_theme_font_size_override("font_size", 24)
```

### Sounds in the Theme (4.8)

Buttons, sliders, tabs, lists and text fields play sounds from the theme. No script and no signal per button:

```gdscript
func add_sounds(theme: Theme) -> void:
    theme.set_sound("hover_sound", "BaseButton", preload("res://audio/hover.wav"))
    theme.set_sound("pressed_sound", "BaseButton", preload("res://audio/click.wav"))
    theme.set_sound("focus_sound", "BaseButton", preload("res://audio/focus.wav"))
    theme.set_sound("value_changed_sound", "Slider", preload("res://audio/tick.wav"))

# Your own controls can use the same system
func _on_reward_claimed() -> void:
    play_theme_sound(get_theme_sound("pressed_sound", "BaseButton"))
```

They go to the Master bus unless **Audio > Buses > GUI Theme Bus** names another.

## Text That Fits (4.8)

```gdscript
func fit(title: Label) -> void:
    title.resize_font_to_fit = true
    title.minimum_font_size = 12
    title.maximum_font_size = 48
```

Works on `Label` and `RichTextLabel`. The control needs a size of its own, from anchors, `custom_minimum_size` or an expanding container.

## RichTextLabel

```gdscript
func show_loot(label: RichTextLabel, count: int) -> void:
    label.bbcode_enabled = true
    label.fit_content = true  # As tall as its text
    label.text = "[b]Loot:[/b] [img=24]res://icons/coin.png[/img] [color=gold]%d[/color]" % count
    label.append_text("  [url=shop]Open shop[/url]")
    label.meta_clicked.connect(func(meta: Variant): print(meta))
```

- Append with `append_text()`. `text += "..."` parses everything again
- Text from players goes through `add_text()`, which ignores tags
- Your own tags: extend `RichTextEffect` and add it to `custom_effects`

## Animating UI: Offset Transforms (4.7+)

Containers overwrite `position` and `scale` of their children. `offset_transform_*` moves only the picture, so it works inside containers and does not disturb the layout:

```gdscript
func slide_in(panel: Control) -> void:
    panel.offset_transform_enabled = true
    panel.offset_transform_position_ratio = Vector2(-1.0, 0.0)  # One own width to the left
    var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    tween.tween_property(panel, "offset_transform_position_ratio", Vector2.ZERO, 0.3)

func pop(button: Control) -> void:
    button.offset_transform_enabled = true
    button.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
    var tween := create_tween()
    tween.tween_property(button, "offset_transform_scale", Vector2(1.1, 1.1), 0.08)
    tween.tween_property(button, "offset_transform_scale", Vector2.ONE, 0.12)
```

With `offset_transform_visual_only`, clicks still count at the original place.

## Long Menus and Lists

```gdscript
# A search field in a menu (4.7+). OptionButton and MenuButton have the same through get_popup()
func add_search(menu: PopupMenu) -> void:
    menu.search_bar_enabled = true
    menu.search_bar_min_item_count = 10  # Only when it is worth it
    menu.search_bar_fuzzy_search_enabled = true

# The same matching for your own lists (4.8). Best match first
func find_items(query: String, names: PackedStringArray) -> PackedStringArray:
    var search := FuzzySearch.new()
    search.max_results = 20
    var found: PackedStringArray = []
    for result: FuzzySearchMatch in search.search_all(query, names):
        found.append(result.target)
    return found
```

## Numbers and Tabs (4.8)

```gdscript
func set_up(delay: SpinBox, tabs: TabBar) -> void:
    delay.format = "%d ms"  # Replaces prefix and suffix, which are deprecated
    tabs.tab_sizing = TabBar.TAB_SIZING_UNIFORM  # Or FIT_CONTENT, JUSTIFY, EXPAND
```

## Keyboard and Gamepad

- Call `grab_focus()` on the first control whenever a screen opens
- Godot finds the neighbor in each direction. Correct it with `focus_neighbor_*` where it guesses wrong
- 4.8 has a better strategy, **Balloon**. New projects use it; others set `gui/common/auto_focus_strategy` to 1. Test menus afterwards
- Show button prompts for the device that was used last

## Accessibility

- Screen readers are supported (4.5+), on Android and iOS too since 4.8. Set `accessibility_name` on icon-only buttons and `accessibility_description` where the name is not enough
- Never use color as the only sign
- Offer a UI scale: `get_window().content_scale_factor = 1.25`

## Performance

- Update labels when a value changes, not every frame
- `hide()` menus that are not in use: hidden controls are not drawn
- Lists with thousands of rows: `ItemList` or `Tree` instead of one control per row
- `mouse_filter = MOUSE_FILTER_IGNORE` on decoration, or it swallows clicks

## Version Notes

- **4.7**: `RichTextLabel.add_image()` and `update_image()` take units instead of the percent flags
- **4.8**: Alt+Enter toggles fullscreen. Remove your own toggle, or change the action `ui_toggle_fullscreen`
- **4.8**: a touch no longer produces a second press event on buttons. Remove workarounds for double presses
- **4.8**: `Button.press()` presses a button from code, including its signals and its disabled state

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools can help build interfaces:

- **`scene_tree`** — Inspect the current control tree
- **`scene_set_property`** — Change anchors, sizes and texts in the open scene
- **`scene_run`** — See the result in the running game

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Using containers](https://docs.godotengine.org/en/stable/tutorials/ui/gui_containers.html)
- [Size and anchors](https://docs.godotengine.org/en/stable/tutorials/ui/size_and_anchors.html)
- [GUI skinning](https://docs.godotengine.org/en/stable/tutorials/ui/gui_skinning.html)
- [Theme type variations](https://docs.godotengine.org/en/stable/tutorials/ui/gui_theme_type_variations.html)
- [Keyboard and gamepad navigation](https://docs.godotengine.org/en/stable/tutorials/ui/gui_navigation.html)
