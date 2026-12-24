---
name: godot-animation
description: "Animation systems for Godot 4.x: AnimationPlayer vs AnimationTree, state machines, blend spaces (1D/2D/directional), animation libraries, root motion, and tweens with tween_await(). Use when building character animations, cutscenes, or visual effects in Godot."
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
    - animation
    - animationplayer
    - animationtree
    - blend-space
    - root-motion
  created: 2026-06-20
---

# Animation Systems for Godot 4.x

Comprehensive patterns for character animation, state machines, and visual effects in Godot 4.x.

## AnimationPlayer vs AnimationTree

### AnimationPlayer — Simple Animations

Use AnimationPlayer for linear sequences, cutscenes, and simple property animations.

```gdscript
@onready var anim_player = $AnimationPlayer

func play_attack():
    anim_player.play("attack")

func play_transition(target: StringName, fade_time: float = 0.2):
    anim_player.play(target, fade_time)

# Signal-based animation completion
func _ready():
    anim_player.animation_finished.connect(_on_animation_finished)

func _on_animation_finished(anim_name: StringName):
    if anim_name == "attack":
        print("Attack animation complete")
```

### AnimationTree — State Machine Animations

Use AnimationTree for complex character animations with branching states (idle, walk, run, jump). Its root node decides the parameter names. With an `AnimationNodeStateMachine` as the root:

```gdscript
@onready var anim_tree: AnimationTree = $AnimationTree
@onready var playback: AnimationNodeStateMachinePlayback = anim_tree["parameters/playback"]

func _ready():
    anim_tree.active = true
    playback.start("Idle")  # start() jumps, travel() follows the transitions

func set_animation(state_name: StringName):
    var machine := anim_tree.tree_root as AnimationNodeStateMachine
    if machine.has_node(state_name):
        playback.travel(state_name)
```

The tree updates itself every frame. Only when `callback_mode_process` is set to manual do you call `anim_tree.advance(delta)`.

### When to Use Which

| Use Case | Tool |
|----------|------|
| Cutscenes, UI animations | AnimationPlayer |
| Character movement states | AnimationTree + StateMachine |
| Simple one-shot effects | AnimationPlayer |
| Blending between movements | AnimationTree + BlendSpace2D |
| Complex combat combos | AnimationTree + AnimationNodeBlendTree |

## State Machines in AnimationTree

### Building a Character State Machine

```gdscript
extends CharacterBody3D

# States: Idle, Move (a BlendSpace1D from walk to run), Jump, Fall
@onready var anim_tree: AnimationTree = $AnimationTree
@onready var playback: AnimationNodeStateMachinePlayback = anim_tree["parameters/playback"]

func _physics_process(_delta: float):
    move_and_slide()

    var speed := Vector2(velocity.x, velocity.z).length()
    var new_state := &"Idle"
    if not is_on_floor():
        new_state = &"Jump" if velocity.y > 0 else &"Fall"
    elif speed > 0.1:
        new_state = &"Move"

    if playback.get_current_node() != new_state:
        playback.travel(new_state)
    anim_tree["parameters/Move/blend_position"] = speed
```

### Transitions

Select a transition line in the AnimationTree editor to set:
- **Xfade Time**: how long the two states blend
- **Switch Mode**: immediately, in sync, or at the end of the current animation (attacks, landings)
- **Advance > Mode**: Auto leaves the state by itself; Enabled only when `travel()` asks for it
- **Advance > Condition** or **Expression**: when Auto may leave. A condition named `is_landed` is set with `anim_tree["parameters/conditions/is_landed"] = true`. An expression can read variables of the node in `advance_expression_base_node`.

For an attack on top of any movement, put the state machine inside an `AnimationNodeBlendTree` with a OneShot node:

```gdscript
func attack():
    $AnimationTree.set("parameters/OneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
```

### Reacting to Nodes Inside the Tree (Godot 4.8+)

Before 4.8, code had to poll whether a OneShot had ended. Now an observer has signals for it. OneShot, Transition and blend space nodes each accept one at `parameters/<node>/observer`. The slot is empty until you fill it, in the inspector of the AnimationTree or in code:

```gdscript
@onready var anim_tree: AnimationTree = $AnimationTree

func _ready():
    var attack_events := AnimationNodeObserverOneShot.new()
    anim_tree.set("parameters/OneShot/observer", attack_events)
    attack_events.started.connect(_on_attack_started)
    attack_events.finished.connect(_on_attack_finished)

func _on_attack_started():
    $Hitbox.monitoring = true

func _on_attack_finished():
    $Hitbox.monitoring = false
```

| Observer | Signals |
|----------|---------|
| `AnimationNodeObserverOneShot` | `started`, `fade_in_finished`, `fade_out_started`, `finished` |
| `AnimationNodeObserverTransition` | `state_started`, `state_finished` |
| `AnimationNodeObserverBlendSpace` | `closest_point_changed` |

A state machine has its own signals on the playback object: `state_started` and `state_finished`.

## Blend Spaces

The only parameter of a blend space is `blend_position`: a `float` in 1D, a `Vector2` in 2D. The path contains the name you gave the node.

### 1D Blend Space

Use for animations ordered along a single axis (e.g., walk speed).

```gdscript
# BlendSpace1D "Move": walk at 1.5, run at 4, sprint at 7 (the speeds the clips were made for)
anim_tree.set("parameters/Move/blend_position", current_speed)
```

### 2D Blend Space

Use for strafing and 8-directional movement. Place the clips where their movement points: forward at (0, 1), right at (1, 0), diagonals between them.

```gdscript
extends CharacterBody3D

@export var max_speed := 5.0
@onready var anim_tree: AnimationTree = $AnimationTree

func _process(_delta: float):
    # Movement as the character sees it: x is right, y is forward
    var local_velocity := global_basis.inverse() * velocity
    var direction := Vector2(local_velocity.x, -local_velocity.z) / max_speed
    anim_tree["parameters/Strafe/blend_position"] = direction
```

For directional sprites that must not mix, set the blend mode of the space to **Discrete**.

Since 4.7, blend spaces have `sync_mode` instead of the boolean `sync`. If walk and run drift out of step after an upgrade, set it again on each blend space.

## Animation Libraries and Crossfading

### Animation Libraries

Group related animations into libraries, for example one per weapon. Animations of a named library are played as `library/animation`; those of the unnamed default library by name alone.

```gdscript
@onready var anim_player: AnimationPlayer = $AnimationPlayer

func equip(library: AnimationLibrary):
    if anim_player.has_animation_library("weapon"):
        anim_player.remove_animation_library("weapon")
    anim_player.add_animation_library("weapon", library)
    anim_player.play("weapon/idle")

func get_available_animations() -> PackedStringArray:
    return anim_player.get_animation_list()
```

### Crossfading

An AnimationPlayer plays one animation at a time and fades from the previous one:

```gdscript
@onready var anim_player: AnimationPlayer = $AnimationPlayer

func _ready():
    anim_player.playback_default_blend_time = 0.2      # Every change
    anim_player.set_blend_time("idle", "attack", 0.05) # This pair only

func walk():
    # play(name, custom_blend, custom_speed): fade in over 0.5 s at normal speed
    anim_player.play("walk", 0.5, 1.0)
```

Looping is a property of the animation (`loop_mode`), not an argument of `play()`. To mix animations permanently, use an AnimationTree.

## Root Motion for Character Movement

### Using Root Motion in AnimationTree

Set `root_motion_track` of the AnimationTree to the root bone. The bone then stays in place, and the tree tells you how far it would have moved in this frame.

```gdscript
class_name RootMotionCharacter extends CharacterBody3D

@export var gravity: float = 9.8
@onready var anim_tree: AnimationTree = $AnimationTree

func _ready():
    # Update the animation in step with the movement
    anim_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS

func _physics_process(delta: float):
    quaternion = quaternion * anim_tree.get_root_motion_rotation()
    var turn := anim_tree.get_root_motion_rotation_accumulator().inverse() * quaternion
    var motion := turn * anim_tree.get_root_motion_position() / delta

    velocity.x = motion.x
    velocity.z = motion.z
    velocity.y -= gravity * delta
    move_and_slide()
```

### When to Use Root Motion
- Platformer jump arcs (precise landing positions)
- Attack animations with fixed reach distances
- Cutscene character movements

### When to Avoid Root Motion
- Multiplayer games (server authority conflicts)
- Characters that need precise position control
- Games with custom physics responses

## Tweens

### Sequential Animations

The steps of one tween already run one after another; `await tween.finished` waits for the whole chain.

```gdscript
func play_combo_animation():
    var tween := create_tween()
    tween.tween_property($Sprite2D, "offset:x", 10.0, 0.1)
    tween.tween_property($Sprite2D, "offset:x", 0.0, 0.1)
    tween.parallel().tween_property($Sprite2D, "modulate:a", 0.5, 0.1)  # Together with the step before
    await tween.finished
    print("Combo animation complete")
```

### Waiting for a Signal: tween_await() (Godot 4.7+)

`Tween.tween_await(signal)` is a step that waits until a signal is emitted. It does not wait for the tween itself.

```gdscript
@onready var anim_player: AnimationPlayer = $AnimationPlayer

func play_attack_then_recover():
    var tween := create_tween()
    tween.tween_callback(anim_player.play.bind("attack"))
    tween.tween_await(anim_player.animation_finished).set_timeout(2.0)
    tween.tween_callback(anim_player.play.bind("recovery"))
```

Set a timeout when the signal might never come, or the tween waits forever.

## Animation Performance Tips

- Use **AnimationTree** with state machines instead of multiple AnimationPlayers
- Keep animation libraries small and focused
- Set `sync_mode` on blend spaces so that footsteps of walk and run stay aligned
- Off-screen characters: a `VisibleOnScreenEnabler3D` can stop their AnimationPlayer or AnimationTree
- Use a tween for simple moves whose end value is only known at runtime
- Use `animation_finished` signal instead of polling for completion

## Version Notes

- **4.7**: blend spaces have `sync_mode` instead of `sync`
- **4.8**: observers (above), and tracks can use **Makima** interpolation (`Animation.INTERPOLATION_MAKIMA`), a smooth curve that overshoots less than Cubic
- **4.8**: `AnimationNodeBlendSpace2D.triangles` was removed. Use the triangle methods
- **4.8**: `AnimationPlayer.clear_cache_on_stop = false` keeps the cache between animations. It saves time for characters that start and stop often
- **4.8**: `Skeleton3D.set_bone_skin_scale()` makes one bone thicker without scaling its children, for body shapes. `BoneSpaceAdjuster3D` moves the child bones to match

## Quick Reference: Animation Methods

| Method | Use Case |
|--------|----------|
| `anim_player.play(name)` | Start an animation |
| `anim_player.play(name, fade_time)` | Crossfade to animation |
| `anim_tree.set("parameters/...", value)` | Set blend parameters |
| `anim_tree.get("parameters/playback").travel(name)` | Switch to a state |
| `anim_tree.advance(delta)` | Update by hand, in manual mode only |
| `anim_tree.get_root_motion_position()` | Movement of the root bone this frame |
| `create_tween()` | Create animation tweens |
| `await tween.finished` | Wait for tween completion |

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools help with animation work:

- **`scene_tree`** — Find the AnimationPlayer, AnimationTree and skeleton of the open scene
- **`scene_set_property`** — Change their settings
- **`class_db_info`** — Look up methods and signals of an animation class
- **`scene_run`** / **`debugger_output`** — Play the scene and read warnings about missing tracks

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Introduction to the animation features](https://docs.godotengine.org/en/stable/tutorials/animation/introduction.html)
- [Using AnimationTree](https://docs.godotengine.org/en/stable/tutorials/animation/animation_tree.html)
- [Animation track types](https://docs.godotengine.org/en/stable/tutorials/animation/animation_track_types.html)
- [Tween](https://docs.godotengine.org/en/stable/classes/class_tween.html)
