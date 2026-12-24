---
name: jolt-setup
description: Jolt project settings, joints, and differences from Godot Physics.
---

# Jolt Setup and Differences

Godot 4.8 contains Jolt 5.6.0. All settings are under `physics/jolt_physics_3d/` in the project settings.

## Settings worth knowing

| Setting | Default | Change it when |
|---------|---------|----------------|
| `simulation/velocity_steps`, `simulation/position_steps` | 10, 2 | Stacks or joints are soft or wobble. Raise |
| `simulation/penetration_slop` | 0.02 | Small objects visibly sink into the floor. Lower |
| `simulation/baumgarte_stabilization_factor` | 0.2 | Overlaps resolve too slowly. Raise with care: 1.0 is unstable |
| `simulation/continuous_cd_movement_threshold` | 0.75 | Thin fast bodies tunnel although `continuous_cd` is on. Lower |
| `simulation/soft_body_point_radius` | 0.01 | Objects show through soft bodies. Raise |
| `simulation/generate_all_kinematic_contacts` | off | A frozen kinematic body must report static contacts |
| `queries/enable_ray_cast_face_index` | off | You need `face_index` from a ray. Costs memory |
| `limits/max_bodies` | 10240 | The scene has more bodies |
| `limits/world_boundary_shape_size` | 2000 | `WorldBoundaryShape3D` ends too early |

More steps cost time in every scene. Try more physics ticks first when only fast objects fail.

```gdscript
func using_jolt() -> bool:
    return ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics"
```

## Joints

These properties do nothing under Jolt and print a warning when changed:

| Joint | Ignored |
|-------|---------|
| `PinJoint3D` | `bias`, `damping`, `impulse_clamp` |
| `HingeJoint3D` | `bias`, `softness`, `relaxation` |
| `SliderJoint3D` | All angular ones, and limit softness, restitution, damping |
| `ConeTwistJoint3D` | `bias`, `softness`, `relaxation` |
| `Generic6DOFJoint3D` | Limit softness, restitution, damping, `erp` |

Limits, motors and the springs of `Generic6DOFJoint3D` work. A joint with one empty body treats the world as `node_a`, where Godot Physics does the opposite. Old scenes may show inverted limits: see `joints/world_node`. Since 4.8, `Generic6DOFJoint3D.set_angular_target_rotation()` drives a joint toward a rotation, for active ragdolls. No joint can hold a `SoftBody3D`. Pin its points instead.

## Other differences

- **Contact impulses are estimates.** `get_contact_impulse()` is right only while a body touches one other body.
- **Collision margin does not grow the shape.** It rounds the corners inward.
- **Overlaps are corrected without adding speed**, so bodies do not pop apart, but it takes a few ticks.
- **Area3D reports soft bodies.** Filter them out where only characters should count.
- **`run_on_separate_thread` is experimental.** Creating soft bodies with it on can deadlock, according to a note in Godot's source. Leave it off when you use them.

## Soft bodies before 4.7

The values in this skill were measured in 4.8. In 4.6, `total_mass` 1 meant 1 kg per point, stiffness acted differently, and `Area3D` did not report soft bodies. Tune again when you change version.

## Not reachable from GDScript

Jolt's own vehicles, gear and rack joints, hair, bending and skinned soft bodies have no Godot API. They need a custom engine module in C++. The old Godot Jolt extension has extra joint nodes, but is in maintenance mode.
