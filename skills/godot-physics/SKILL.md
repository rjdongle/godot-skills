---
name: godot-physics
description: "Physics systems for Godot 4.x: collision layers/masks, rigid body dynamics, character controllers (CharacterBody2D/3D), area nodes for triggers, physics interpolation, bulk queries, and performance optimization. Use when implementing physics, collisions, movement, or triggers in Godot."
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
    - physics
    - collision
    - character-body
    - rigid-body
    - area
  created: 2026-06-20
---

# Physics Systems for Godot 4.x

Comprehensive patterns for physics, collisions, and movement in Godot 4.x.

## Collision Layers and Masks (Godot 4.x Typed System)

Godot 4.x uses bit-based collision layer/mask system for efficient spatial queries.

### Configuring Collision Layers

Set layers on the body or area itself (`CollisionObject3D`, not its `CollisionShape3D`): Inspector > Collision > Layer and Mask, layers 1 to 32. Name them in Project Settings > Layer Names.

```gdscript
# Recommended layer layout
const LAYER_PLAYER = 0x1
const LAYER_ENEMIES = 0x2
const LAYER_PROJECTILES = 0x4
const LAYER_ENVIRONMENT = 0x8
const LAYER_PICKUPS = 0x10
const LAYER_TRIGGERS = 0x20

collision_layer = LAYER_PLAYER
collision_mask = LAYER_ENVIRONMENT | LAYER_PICKUPS
```

### Layer Design Best Practices

| Layer | Value | Use Case |
|-------|-----|----------|
| 1 | `0x1` | Player characters |
| 2 | `0x2` | Enemies and NPCs |
| 3 | `0x4` | Projectiles and weapons |
| 4 | `0x8` | Environment / terrain |
| 5 | `0x10` | Pickups and collectibles |
| 6 | `0x20` | Triggers (Area-only) |

`collision_layer` is what a body is, `collision_mask` is what it looks for. `set_collision_layer_value(3, true)` takes the layer number, so it avoids mixing up number 3 and value 4.

### Typed Collision Queries

```gdscript
@export var ray_length := 100.0

# The physics space may only be queried in _physics_process()
func _physics_process(_delta: float) -> void:
    var from := global_position
    var to := from - global_basis.z * ray_length  # -Z is forward in Godot
    var query := PhysicsRayQueryParameters3D.create(from, to, LAYER_ENVIRONMENT, [get_rid()])
    var hit := get_world_3d().direct_space_state.intersect_ray(query)
    if hit:
        print("Hit: ", hit.collider.name, " at ", hit.position)
```

`exclude` takes RIDs, not nodes. For a ray that is always there, a `RayCast3D` node is simpler.

## Rigid Body Dynamics

### Basic Rigid Body Setup

A `RigidBody3D` is moved by the engine. Push it with forces and impulses; do not write its position or velocity every frame.

```gdscript
class_name PushableBall extends RigidBody3D

@export var move_force: float = 20.0
@export var jump_impulse: float = 5.0

func _physics_process(_delta: float) -> void:
    var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
    apply_central_force(Vector3(input_dir.x, 0, input_dir.y) * move_force)
    if Input.is_action_just_pressed("jump"):
        apply_central_impulse(Vector3.UP * jump_impulse)
```

To set position or velocity directly, override `_integrate_forces(state)` and change `state`. For a character that must obey input exactly, use `CharacterBody3D` (below).

### Physics Material

The material belongs to the body, not to its shape:

```gdscript
@export var ball: RigidBody3D

func make_bouncy() -> void:
    var bouncy_material := PhysicsMaterial.new()
    bouncy_material.bounce = 0.8
    bouncy_material.friction = 0.2
    ball.physics_material_override = bouncy_material
```

### Rigid Body with Forces

```gdscript
class_name Projectile extends RigidBody3D

@export var lifetime: float = 3.0
@export var damage: int = 10

func _ready() -> void:
    linear_velocity = -global_basis.z * 20.0
    # Rigid bodies only report contacts when asked to
    contact_monitor = true
    max_contacts_reported = 1
    continuous_cd = true  # Fast bodies would otherwise pass through thin walls
    body_entered.connect(_on_body_entered)
    get_tree().create_timer(lifetime).timeout.connect(queue_free)

func _on_body_entered(body: Node) -> void:
    if body is Enemy:
        body.take_damage(damage)
        queue_free()
```

## Character Controllers

### CharacterBody3D Movement Pattern

```gdscript
class_name ThirdPersonController extends CharacterBody3D

@export var walk_speed: float = 4.0
@export var jump_velocity: float = 4.5
@export var gravity_amount: float = 9.8
@export var sprint_factor: float = 2.0

var _is_sprinting := false

func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y -= gravity_amount * delta
    if is_on_floor() and Input.is_action_just_pressed("jump"):
        velocity.y = jump_velocity
    var input_dir := Vector2.ZERO
    input_dir = Vector2(
        Input.get_axis("move_left", "move_right"),
        Input.get_axis("move_up", "move_down")
    )
    _is_sprinting = Input.is_action_pressed("sprint")
    var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
    if direction:
        var spd = walk_speed * sprint_factor if _is_sprinting else walk_speed
        velocity.x = direction.x * spd
        velocity.z = direction.z * spd
    else:
        velocity.x = move_toward(velocity.x, 0, walk_speed)
        velocity.z = move_toward(velocity.z, 0, walk_speed)
    move_and_slide()
```

### CharacterBody2D Platformer Pattern

```gdscript
class_name PlatformerCharacter extends CharacterBody2D

@export var speed: float = 200.0
@export var jump_force: float = -450.0
@export var gravity: float = 1200.0
@export var max_fall_speed: float = 700.0
@export var acceleration: float = 800.0
@export var friction: float = 600.0

func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y += gravity * delta
        velocity.y = min(velocity.y, max_fall_speed)
    if is_on_floor() and Input.is_action_just_pressed("jump"):
        velocity.y = jump_force
    var move_input := Input.get_axis("move_left", "move_right")
    if move_input:
        velocity.x = move_toward(velocity.x, move_input * speed, acceleration * delta)
    else:
        velocity.x = move_toward(velocity.x, 0, friction * delta)
    move_and_slide()
```

## Area Nodes for Triggers and Detection

### Basic Pickup Zone

```gdscript
class_name PickupZone extends Area3D

@export var pickup_scene: PackedScene
@export var min_items: int = 1
@export var max_items: int = 3
var _has_been_activated := false

func _ready() -> void:
    body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
    if _has_been_activated: return
    if body is CharacterBody3D:
        _spawn_items()
        _has_been_activated = true
        queue_free()

func _spawn_items() -> void:
    var count = randi_range(min_items, max_items)
    for i in range(count):
        var item = pickup_scene.instantiate()
        # Deferred: the physics space is locked while body_entered runs
        get_parent().add_child.call_deferred(item)
        item.set_deferred("global_position", global_position + Vector3(randf_range(-1, 1), 0.5, randf_range(-1, 1)))
```

### Enemy Detection Sensor

```gdscript
class_name EnemySensor extends Area3D

signal player_detected(player: CharacterBody3D)
signal player_lost(player: CharacterBody3D)

@export var detection_radius: float = 10.0
@export var detection_layers: int = 0x1

func _ready() -> void:
    body_entered.connect(_on_body_entered)
    body_exited.connect(_on_body_exited)
    var sphere := SphereShape3D.new()
    sphere.radius = detection_radius
    $CollisionShape3D.shape = sphere
    collision_mask = detection_layers

func _on_body_entered(body: Node3D) -> void:
    if body is CharacterBody3D:
        player_detected.emit(body)

func _on_body_exited(body: Node3D) -> void:
    if body is CharacterBody3D:
        player_lost.emit(body)
```

## Physics Interpolation

Without interpolation, bodies visibly stutter whenever the frame rate is not a multiple of the physics rate. Godot can smooth transforms between physics ticks, in 2D since 4.3 and in 3D since 4.4.

Turn on **Project Settings > Physics > Common > Physics Interpolation** (`physics/common/physics_interpolation`). Then:

- Move objects in `_physics_process()`, never in `_process()`.
- After a teleport, call `reset_physics_interpolation()`, or the object streaks across the screen.
- Turn it off for one branch, such as a mouse-driven camera, with `physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF`.

```gdscript
func teleport(target: Vector3) -> void:
    global_position = target
    reset_physics_interpolation()
```

For your own smoothing in `_process()`, `Engine.get_physics_interpolation_fraction()` says how far the frame is between two ticks.

## Performance: Bulk Physics Queries

### Space State Batched Queries

```gdscript
func get_all_collisions_in_area(origin: Vector3, radius: float, mask: int) -> Array:
    var query := PhysicsShapeQueryParameters3D.new()
    var sphere := SphereShape3D.new()
    sphere.radius = radius
    query.shape = sphere
    query.transform = Transform3D.IDENTITY.translated(origin)
    query.collision_mask = mask
    query.exclude = [get_rid()]
    var space = get_world_3d().direct_space_state
    return space.intersect_shape(query)  # At most 32 results; pass max_results for more

func aoe_attack(center: Vector3, radius: float, damage: int) -> void:
    var hits := get_all_collisions_in_area(center, radius, LAYER_ENEMIES | LAYER_PROJECTILES)
    for hit in hits:
        var collider = hit.get("collider")
        if collider is Enemy:
            collider.take_damage(damage)
```

### Queries Without Garbage (Godot 4.8+)

`intersect_ray()` builds a dictionary for every hit. For many rays per tick, `intersect_ray_into()` writes into an object that you keep. There are the same variants for points and shapes, in 2D and 3D.

```gdscript
var _ray := PhysicsRayQueryParameters3D.new()
var _hit := PhysicsIntersectRayResult3D.new()

func _physics_process(_delta: float) -> void:
    _ray.from = global_position
    _ray.to = global_position + Vector3.DOWN * 2.0
    # Test the return value: after a miss, the object still holds the previous hit
    if get_world_3d().direct_space_state.intersect_ray_into(_ray, _hit):
        print(_hit.position, _hit.normal, _hit.collider)

var _found := PhysicsIntersectShapeResult3D.new()

func count_in_range(query: PhysicsShapeQueryParameters3D) -> int:
    _found.max_intersections = 64  # Set once
    if not get_world_3d().direct_space_state.intersect_shape_into(query, _found):
        return 0
    for i in _found.get_intersection_count():
        print(_found.get_collider(i))
    return _found.get_intersection_count()
```

### Collision Layer Optimization

- Only check layers you need — avoid `collision_mask = 0xFFFFFFFF`
- Use the navigation system for pathfinding instead of probing with rays
- Use small-radius `Area3D` nodes for proximity checks
- Avoid querying the entire world every frame

## Version Notes

- **4.6**: Jolt Physics is the default 3D engine for new projects. Projects upgraded from earlier versions keep theirs. See Project Settings > Physics > 3D > Physics Engine.
- **4.7, with Jolt**: `SoftBody3D` weighs 1 kg in total by default, its stiffness behaves differently, and `Area3D` now reports it. Check soft bodies after upgrading.
- **4.7, with Jolt**: the sign of `WorldBoundaryShape3D.plane.d` is interpreted the other way round than in 4.6.
- **4.8**: nothing in scripts breaks. Bone followers such as `BoneAttachment3D` are no longer interpolated by default.
- **4.8**: `RigidBody3D.get_velocity_at_position()`, also in 2D, gives the speed of one point of a spinning body, for impact sounds and damage.
- **4.8, with Jolt**: `Generic6DOFJoint3D.set_angular_target_rotation()` drives a joint toward a rotation, for active ragdolls and motorized arms.

## Quick Reference: Movement Methods

| Method | Use Case | Returns |
|--------|----------|---------|
| `move_and_slide()` | Standard character movement, uses `velocity` | `true` if it collided |
| `get_slide_collision(i)` | What `move_and_slide()` hit | `KinematicCollision3D` |
| `move_and_collide(motion)` | Stop at the first hit and decide yourself | `KinematicCollision3D` or `null` |
| `test_move(from, motion)` | Ask whether a move would collide | `bool` |
| `floor_snap_length` (property) | Stick to slopes and steps down | |

`move_and_slide()` already applies the time step: never multiply `velocity` by `delta` before it. `move_and_collide()` takes a distance, so there you do.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running, these tools help with physics work:

- **`scene_tree`** — Find bodies without a collision shape
- **`scene_set_property`** — Change layers, masks and shapes in the open scene
- **`project_settings_read`** — Check the physics engine, tick rate and interpolation
- **`scene_run`** / **`debugger_output`** — Run the scene and read physics errors

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Physics introduction](https://docs.godotengine.org/en/stable/tutorials/physics/physics_introduction.html)
- [Using CharacterBody2D/3D](https://docs.godotengine.org/en/stable/tutorials/physics/using_character_body_2d.html)
- [Physics interpolation](https://docs.godotengine.org/en/stable/tutorials/physics/interpolation/index.html)
- Soft bodies, cloth and Jolt settings: the skill `godot-jolt-physics`
- [Using Jolt Physics](https://docs.godotengine.org/en/stable/tutorials/physics/using_jolt_physics.html)
