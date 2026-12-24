---
name: soft-body-collisions
description: Making soft bodies collide reliably, with each other too, and detecting contact.
---

# Soft Body Collisions

## Layers

A contact happens when **either** side's mask includes the other's layer. If only one side sees the other, only that side is pushed.

| Wanted | Setting |
|--------|---------|
| Soft body dents, the object is not pushed back | Soft mask has the object's layer. The object's mask lacks the soft body's layer |
| Both react | Both masks |
| Ignore one body | `soft.add_collision_exception_with(body)` |

## Small objects

Jolt tests the points of the soft body against the other shape. Faces do not collide. Dropped on a pinned cloth:

| Point spacing | Radius 3 cm | Radius 6 cm | Radius 15 cm |
|---|---|---|---|
| 25 cm | through | through | through |
| 10 cm | through | through | held |
| 5 cm | through | held | held |

Those balls weigh 0.2 kg. At 5 kg every one went through the 0.3 kg cloth. Keep rigid bodies on cloth light, or put a static shape below.

`physics/jolt_physics_3d/simulation/soft_body_point_radius` (0.01) is the distance points keep from a surface. Raise it when the other object shows through.

## Fast objects

Measured with a kinematic sphere of 8 cm radius against a ball 50 cm wide:

| Ticks per second | Pushes the ball at | Passes through at |
|---|---|---|
| 60 | 2 m/s | 3 m/s |
| 120 | 5 m/s (8 m/s partly) | not reached |
| 240 | 8 m/s | not reached |

As a rule, keep movement per tick under half the collider's radius. A `RigidBody3D` with `continuous_cd = true` hit the same ball properly at 30 m/s. Without it, 15 m/s was too fast. Kinematic bodies have no such option.

## Heavy loads

A plate resting on a 1 kg soft ball 50 cm wide:

| Plate | Pressure 20 | Pressure 100 |
|---|---|---|
| 2 kg | held | held |
| 5 kg | sinks to the floor | held |
| 10 kg | sinks | sinks |

Raise the soft body's own mass and pressure together.

## Soft against soft

Jolt has no collision between two soft bodies. Copy `../assets/soft_group_3d.gd`:

```gdscript
func setup_soft_contact(ball: SoftBody3D, cushion: SoftBody3D, blanket: SoftBody3D) -> void:
    await get_tree().physics_frame # The bodies must be in the simulation.
    var group := SoftGroup3D.new()
    group.skin = 0.02 # Keeps the ball from showing through the blanket.
    add_child(group)
    group.add(ball)
    group.add(cushion)
    group.add(blanket, false) # Cloth: it lands on the others.
```

Each solid member gets invisible spheres that follow its surface, on their own physics layer. Both bodies dent and push each other apart.

- It is an approximation. The push does not depend on mass, so a light ball moves a heavy one as easily as the other way round.
- Shapes should be blob-like. The spheres sit toward the middle of the body, so a ring or an L shape fills up.
- Cloth against cloth, and cloth against itself, stay unsupported.
- Rigid bodies do not see the spheres, as long as no mask includes `proxy_layer` (layer 32).
- `proxies_per_body`: 24 is enough between two balls. Use 64 and some `skin` under cloth.

## Detect contact

`SoftBody3D` has no signals. A `RigidBody3D` with `contact_monitor` does not report soft bodies either. Two ways work:

```gdscript
func watch(area: Area3D) -> void: # Jolt in 4.7 or later only.
    area.body_entered.connect(func(body: Node3D) -> void:
        if body is SoftBody3D:
            print("soft body arrived"))
```

```gdscript
func soft_bodies_near(at: Vector3, radius: float) -> Array[SoftBody3D]:
    var shape := SphereShape3D.new()
    shape.radius = radius + 0.02 # Points rest slightly off the surface.
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = shape
    query.transform.origin = at
    var found: Array[SoftBody3D] = []
    for hit in get_world_3d().direct_space_state.intersect_shape(query):
        if hit.collider is SoftBody3D:
            found.append(hit.collider)
    return found
```

Rays hit soft bodies too, and return the point and normal of the dented surface.

## Characters

`move_and_slide()` ignores soft bodies, so the player walks into them while pushing them away. To be stopped by a large cushion, put a smaller static or kinematic shape inside it.
