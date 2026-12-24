---
name: godot-input
description: "Input handling patterns for Godot 4.x: Input map configuration, action polling vs events, gamepad and VirtualJoystick support, input remapping UI, dead zones, and touch/multi-touch. Use when implementing player controls, controller support, or input customization in Godot."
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
    - input
    - controls
    - gamepad
    - touch
    - remapping
  created: 2026-06-21
---

# Input Handling in Godot

Patterns for robust, accessible input systems.

## Input Map Configuration

Define actions in **Project Settings → Input Map** or via code:

```gdscript
# Register actions at runtime (or use editor)
InputMap.add_action("move_left", 0.2)  # Name, dead zone

var left_event = InputEventKey.new()
left_event.physical_keycode = KEY_A  # Same place on every layout. keycode follows the letter
InputMap.action_add_event("move_left", left_event)

# Add gamepad button
var dpad_event = InputEventJoypadButton.new()
dpad_event.button_index = JOY_BUTTON_DPAD_LEFT
dpad_event.device = -1  # Any gamepad. The default is the first one only
InputMap.action_add_event("move_left", dpad_event)
```

### Recommended Action Naming

```
move_left, move_right, move_up, move_down
jump, crouch, interact, attack
inventory, pause, menu_confirm, menu_cancel
```

## Polling vs Events

Two approaches to reading input:

### Polling (Continuous — `_physics_process`)

For movement and analog input:

```gdscript
class_name PlayerController extends CharacterBody2D

@export var speed: float = 200.0

func _physics_process(_delta: float) -> void:
    # Combines keyboard + gamepad, applies a round dead zone and limits the length to 1.
    # Do not normalize it: that would turn a slightly tilted stick into full speed
    var direction := Input.get_vector("move_left", "move_right", "move_up", "move_down")
    velocity = direction * speed

    move_and_slide()
```

### Events (Discrete — `_unhandled_input`)

For camera rotation, menu navigation, one-shot actions:

```gdscript
func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("interact"):
        interact_with_target()
    elif event.is_action_pressed("pause"):
        toggle_pause()

# Use _unhandled_input so UI can consume input first
# Use _input if this node should always receive input
```

### When to Use Each

| Approach | Use For | Method |
|----------|---------|--------|
| Polling | Movement, analog sticks, continuous actions | `_physics_process` / `_process` |
| Events | Camera rotation, one-shot actions, menu nav | `_unhandled_input` |
| Both | Games with movement + discrete actions | Combined |

## Gamepad Support

### Detecting Connected Controllers

```gdscript
func _ready() -> void:
    for device in Input.get_connected_joypads():
        print("Gamepad %d: %s" % [device, Input.get_joy_name(device)])
    # Also when it is plugged in or runs out of battery
    Input.joy_connection_changed.connect(_on_joy_connection_changed)

func _on_joy_connection_changed(device: int, connected: bool) -> void:
    print("Gamepad %d %s" % [device, "connected" if connected else "disconnected"])
```

### Rumble / Haptic Feedback

```gdscript
# Simple rumble on action
func play_rumble(strength: float = 0.5, duration: float = 0.1) -> void:
    Input.start_joy_vibration(0, strength, strength, duration)

# Dual-motor (separate weak/strong rumble)
Input.start_joy_vibration(0, 0.3, 0.8, 0.2)  # weak, strong, duration
```

### Dead Zone Configuration

Prevent drift from analog sticks. Each action has its own dead zone in **Project Settings > Input Map**:

```gdscript
InputMap.action_set_deadzone("move_left", 0.2)

# Or for one call, for all four directions together
var aim := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down", 0.25)
```

Both `get_vector()` and `get_action_strength()` already start from 0 at the edge of the dead zone. A second dead zone on top makes the stick feel dead.

### Touchpads and Motion (Godot 4.8+)

Gamepads such as the DualSense have a touchpad. Positions go from (0, 0) at the top left to (1, 1):

```gdscript
func read_touchpad(device: int) -> void:
    if Input.get_joy_num_touchpads(device) == 0:
        return
    for finger in Input.get_joy_touchpad_fingers(device):
        print(finger, Input.get_joy_touchpad_finger_position(device, finger))

# Gyro aiming, 4.7+. Turn the sensors on before reading them
func start_gyro(device: int) -> void:
    if Input.has_joy_motion_sensors(device):
        Input.set_joy_motion_sensors_enabled(device, true)

func read_gyro(device: int, delta: float) -> void:
    var turn := Input.get_joy_gyroscope(device) * delta  # Radians per second, around each axis
    rotate_y(turn.y)
```

Since 4.8, the gyro calibrates itself while the gamepad lies still. A slow, steady aim can look the same, so switch it off during play with `Input.set_joy_motion_sensors_auto_calibration_enabled(device, false)`.

On phones, `Input.get_device_orientation()` returns the rotation of the device without drift. Turn on **Project Settings > Input Devices > Sensors > Enable Device Orientation** first.

## Input Remapping UI

Let players customize controls:

```gdscript
class_name InputRemapButton extends Button

var current_action: String = ""
var waiting_for_input: bool = false

func _ready():
    pressed.connect(_on_button_pressed)

func set_action(action: String) -> void:
    current_action = action
    update_display()

func _on_button_pressed() -> void:
    if waiting_for_input:
        return
    waiting_for_input = true
    text = "Press a key..."
    # Grab focus so input events come here
    grab_focus()

func _input(event: InputEvent) -> void:
    if not waiting_for_input:
        return

    if (event is InputEventKey or event is InputEventJoypadButton) and event.is_pressed():
        # Replace the bindings of this action
        InputMap.action_erase_events(current_action)
        event.device = -1  # Not only the gamepad that was just used
        InputMap.action_add_event(current_action, event)
        waiting_for_input = false
        update_display()
        get_viewport().set_input_as_handled()  # Prevent game from receiving it

func update_display() -> void:
    if not waiting_for_input:
        var events = InputMap.action_get_events(current_action)
        if events.size() > 0:
            text = _event_to_string(events[0])
        else:
            text = "Not assigned"

func _event_to_string(event: InputEvent) -> String:
    if event is InputEventKey and event.physical_keycode != KEY_NONE:
        # The label that this key has on the player's keyboard
        return OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(event.physical_keycode))
    elif event is InputEventJoypadButton:
        return "Gamepad Button %d" % event.button_index
    return event.as_text()
```

### Saving Remapped Controls

Only the actions of your game are saved, not the built-in `ui_*` ones, so that menus always stay usable.

```gdscript
class_name InputSettings extends Node

const SETTINGS_PATH := "user://input_settings.cfg"
const ACTIONS: Array[StringName] = [&"move_left", &"move_right", &"jump"]

func save_bindings() -> Error:
    var config := ConfigFile.new()
    for action in ACTIONS:
        var events: PackedStringArray = []
        for event in InputMap.action_get_events(action):
            var text := _event_to_string(event)
            if text:
                events.append(text)
        config.set_value("input", action, events)
    return config.save(SETTINGS_PATH)

func load_bindings() -> Error:
    var config := ConfigFile.new()
    var error := config.load(SETTINGS_PATH)
    if error != OK:
        return error

    for action in ACTIONS:
        var events: PackedStringArray = config.get_value("input", action, PackedStringArray())
        if events.is_empty():
            continue  # Keep the default
        InputMap.action_erase_events(action)
        for text in events:
            var event := _string_to_event(text)
            if event:
                InputMap.action_add_event(action, event)
    return OK

func _event_to_string(event: InputEvent) -> String:
    if event is InputEventKey:
        return "key:%d" % (event.physical_keycode if event.physical_keycode else event.keycode)
    elif event is InputEventJoypadButton:
        return "button:%d" % event.button_index
    elif event is InputEventJoypadMotion:
        return "axis:%d:%d" % [event.axis, int(signf(event.axis_value))]
    return ""

func _string_to_event(text: String) -> InputEvent:
    var parts := text.split(":")
    match parts[0]:
        "key":
            var event := InputEventKey.new()
            event.physical_keycode = int(parts[1]) as Key
            return event
        "button":
            var event := InputEventJoypadButton.new()
            event.device = -1
            event.button_index = int(parts[1]) as JoyButton
            return event
        "axis":
            var event := InputEventJoypadMotion.new()
            event.device = -1
            event.axis = int(parts[1]) as JoyAxis
            event.axis_value = float(parts[2])
            return event
    return null
```

## Touch and Multi-Touch

### Virtual Joystick (Godot 4.7+)

`VirtualJoystick` is a control that presses actions, so movement code needs no change. Add it to a `CanvasLayer` and set in the inspector:

- **Action Left / Right / Up / Down**: the actions it triggers (`ui_left` and so on by default)
- **Joystick Mode**: Fixed, Dynamic (starts where the finger lands) or Following
- **Visibility Mode**: always, or only while it is touched
- **Deadzone Ratio** and **Joystick Size**

```gdscript
func _ready() -> void:
    var joystick := VirtualJoystick.new()
    joystick.action_left = &"move_left"
    joystick.action_right = &"move_right"
    joystick.action_up = &"move_up"
    joystick.action_down = &"move_down"
    joystick.joystick_mode = VirtualJoystick.JOYSTICK_DYNAMIC
    $CanvasLayer.add_child(joystick)

# The same as for keyboard and gamepad
func _physics_process(_delta: float) -> void:
    velocity = Input.get_vector("move_left", "move_right", "move_up", "move_down") * speed
```

### Multi-Touch Gestures

```gdscript
class_name TouchHandler extends Node2D

signal panned(offset: Vector2)
signal zoomed(factor: float)

var _touch_points: Dictionary[int, Vector2] = {}  # index -> position

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventScreenTouch:
        if event.pressed:
            _touch_points[event.index] = event.position
        else:
            _touch_points.erase(event.index)
    elif event is InputEventScreenDrag and _touch_points.has(event.index):
        var before := _spread()
        _touch_points[event.index] = event.position
        if _touch_points.size() == 1:
            panned.emit(event.relative)
        elif _touch_points.size() == 2 and before > 0.0:
            zoomed.emit(_spread() / before)

# Distance between the first two fingers
func _spread() -> float:
    var points := _touch_points.values()
    return points[0].distance_to(points[1]) if points.size() >= 2 else 0.0
```

Since 4.8, `InputEventScreenTouch.long_press` is true for a long press, on Android and iOS. Elsewhere, measure the time yourself.

To test with a mouse, turn on **Project Settings > Input Devices > Pointing > Emulate Touch From Mouse**.

## Accessibility Patterns

### Hold vs Toggle Actions

```gdscript
# Support both hold and toggle for accessibility
@export var use_toggle_jump: bool = false
var jump_toggled: bool = false

func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("jump"):
        if use_toggle_jump:
            jump_toggled = not jump_toggled
        # Movement code checks either:
        # Input.is_action_pressed("jump") OR jump_toggled
```

### Sensitivity Slider

```gdscript
# For camera or aim sensitivity
@export var sensitivity: float = 1.0

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion:
        # Turn the body, tilt only the camera. screen_relative does not depend on the window size
        rotate_y(-event.screen_relative.x * sensitivity * 0.002)
        camera.rotation.x = clampf(camera.rotation.x - event.screen_relative.y * sensitivity * 0.002, -1.5, 1.5)
```

## Version Notes

- **4.7**: keyboard and mouse events no longer have device 0, but `InputEvent.DEVICE_ID_KEYBOARD` and `InputEvent.DEVICE_ID_MOUSE`. Code that assigns players by `event.device == 0` must check the event type too.
- **4.8**: Alt+Enter switches fullscreen by default, through the action `ui_toggle_fullscreen`. Remove your own shortcut or change that action.
- **4.8**: new projects ignore gamepads while the window has no focus (`input_devices/joypads/ignore_joypad_on_unfocused_application`). Older projects can turn it on.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running (Phase 2), these tools can inspect and modify your project live:

- **`project_settings_read`** — Check configured input actions and settings
- **`script_read`** / **`script_edit`** — Read and modify input scripts

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Using InputEvent](https://docs.godotengine.org/en/stable/tutorials/inputs/inputevent.html)
- [Input examples](https://docs.godotengine.org/en/stable/tutorials/inputs/input_examples.html)
- [Controllers, gamepads, and joysticks](https://docs.godotengine.org/en/stable/tutorials/inputs/controllers_gamepads_joysticks.html)
- [VirtualJoystick](https://docs.godotengine.org/en/stable/classes/class_virtualjoystick.html)
