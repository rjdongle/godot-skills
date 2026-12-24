---
name: godot-jolt-physics
description: "Jolt Physics in Godot 4.6+ (tested on 4.8), focused on soft bodies: SoftBody3D cushions, balls, jelly and cloth, soft body collisions, soft against soft, and IK hands that press, grip and lift them. Also Jolt project settings, joint limits and differences from Godot Physics. Use when a soft body falls through, passes through another one, collapses, ignores its scale or drifts when pinned, or when setting up or tuning Jolt."
license: MIT
compatibility:
  - godot-4.6
  - godot-4.7
  - godot-4.8
metadata:
  author: vl4dt
  version: 0.1.0
  tags:
    - godot
    - jolt
    - physics
    - soft-body
    - softbody3d
    - cloth
    - inverse-kinematics
  created: 2026-12-24
---

# Jolt Physics for Godot 4.6+

Jolt is built into Godot. You write code against the normal nodes (`RigidBody3D`, `SoftBody3D`, `Area3D`), not against Jolt. Jolt itself can do more than Godot exposes, above all for soft bodies, so **do not take a feature from Jolt's C++ docs and assume GDScript has it**.

For layers, character controllers and areas in general, use the skill `godot-physics`. This one covers what is specific to Jolt.

## Turn it on

```ini
[physics]
3d/physics_engine="Jolt Physics"
```

New projects from 4.6 on have this line. **Without it, `DEFAULT` still means Godot Physics**, also in 4.8. Restart the editor after changing it. Jolt is 3D only.

## What a soft body can do

| | Jolt | Godot 4.8 |
|---|------|-----------|
| Collide with static, kinematic and rigid bodies | Yes | Yes |
| Collide with another soft body, or itself | **No** | **No.** Use `assets/soft_group_3d.gd` for soft against soft |
| Pressure, stretch stiffness, damping | Yes | Yes |
| Bending stiffness | Yes | **No.** Cloth folds freely |
| Volume, tether and skinning constraints | Yes | **No** |
| Friction and bounce | Yes | Fixed at 1 and 0 |
| Contact callbacks | Yes | **No signal.** `Area3D.body_entered` works (4.7+), and so do shape queries |
| Wind and area gravity | Through code | `Area3D` properties |
| `drag_coefficient` | No | The property exists and does nothing |
| Hair simulation | Yes | **No** |

## A soft body in code

```gdscript
func make_cushion(at: Vector3) -> SoftBody3D:
    var mesh := SphereMesh.new() # Closed, so pressure works.
    mesh.radius = 0.25
    mesh.height = 0.5
    mesh.radial_segments = 24
    mesh.rings = 12
    var soft := SoftBody3D.new()
    soft.mesh = mesh
    soft.total_mass = 1.0
    soft.pressure_coefficient = 20.0
    soft.linear_stiffness = 0.5 # Read once, on entering the tree. Later changes do nothing.
    soft.simulation_precision = 10
    soft.position = at
    add_child(soft)
    return soft
```

It needs no `CollisionShape3D`: the mesh is the shape.

### Rules for every soft body

1. **Only its points collide, not its faces.** A collider must be larger than the longest mesh edge, or it slips between the points. Add subdivisions, or make the collider bigger.
2. **Limit speed per physics tick.** A palm-sized body (radius 8 cm) pushes a soft ball at 2 m/s and passes through it at 3 m/s, at 60 ticks. Slow it down or raise `physics/common/physics_ticks_per_second`. For a thrown `RigidBody3D`, set `continuous_cd = true`.
3. **Never scale the node.** The scale is dropped without a warning. Bake it into the mesh.
4. **Pressure needs a closed mesh with faces pointing out.** Otherwise it flies off or does nothing.
5. **After it starts, the node's transform is the identity.** Read positions with `get_point_transform(i)`, which returns world space. Moving the parent does not move it. Setting `position` shifts it by that amount.
6. **Set `linear_stiffness` and `shrinking_factor` before `add_child()`.** Pressure, mass, damping and precision can change at any time.
7. **Do not pin a moving point and leave it.** It keeps drifting at the speed it had. Use `assets/soft_grip_3d.gd`.

## Pick the recipe

| Goal | Read |
|------|------|
| Choose values, prepare a mesh, make cloth, improve speed | [references/soft-bodies.md](references/soft-bodies.md) |
| Collisions: layers, fast objects, heavy loads, soft against soft, detecting contact | [references/soft-body-collisions.md](references/soft-body-collisions.md) |
| IK hands pressing, gripping, lifting, or a cape on a skeleton | [references/ik-and-soft-bodies.md](references/ik-and-soft-bodies.md) |
| Rigid bodies: project settings, joints, differences from Godot Physics | [references/jolt-setup.md](references/jolt-setup.md) |

Ready-made GDScript is in [assets/](assets/). Copy only what the recipe names.

## Check your work

Most of these mistakes raise no error. Scan scenes without the editor:

```bash
godot --headless --path . -s path/to/check_soft_body.gd -- res://level.tscn
```

The script is [scripts/check_soft_body.gd](scripts/check_soft_body.gd). It also prints the smallest collider each soft body can stop.

## Common Pitfalls

| Symptom | Cause |
|---------|-------|
| Two soft bodies pass through each other | Not supported by Jolt. Use `SoftGroup3D` |
| A small or thin object falls through | Its radius is smaller than the mesh edges |
| A heavy object sinks to the floor through a cushion | Too much mass for the pressure. See the collisions reference |
| A hand passes through without a dent | Too fast per tick, or `sync_to_physics` is on under a `BoneAttachment3D` |
| `move_and_slide()` walks into a soft body | `CharacterBody3D` ignores soft bodies. It still pushes them. Stop it with a query |
| Pins work in the game but not in a headless test | Pin attachments move on drawn frames only |
| Object is half the expected size | The node was scaled |
| Soft body ignores the new stiffness | It was changed after entering the tree |
| Warning "job system exceeded the maximum number of jobs" | Seen in 4.8 with one small soft body. The simulation carried on normally |
