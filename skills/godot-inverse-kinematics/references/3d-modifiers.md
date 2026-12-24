---
name: 3d-modifiers
description: Godot 4.6+ 3D IK solvers, modifier order, look-at and two-handed grips.
---

# 3D Modifiers

Class tree: `SkeletonModifier3D` > `IKModifier3D` > `TwoBoneIK3D` and `ChainIK3D` > `SplineIK3D` and `IterateIK3D` > `FABRIK3D`, `CCDIK3D`, `JacobianIK3D`.

One node can hold several limbs. Set `setting_count`, then pass the index as the first argument.

## Order

Modifiers run in child order, top to bottom. Put parents before children: spine, then arms, then hand rotation, then fingers.

`influence` is blended by the skeleton after each modifier. A custom modifier must apply 100% of its effect and never multiply by `influence`.

## Chains

```gdscript
var chain := CCDIK3D.new()
skeleton.add_child(chain)
chain.setting_count = 1
chain.set_root_bone_name(0, "Tail1")
chain.set_end_bone_name(0, "Tail6") # The joint list is generated from root and end.
chain.set_target_node(0, chain.get_path_to(target))
var cone := JointLimitationCone3D.new()
cone.angle = deg_to_rad(60.0)
chain.set_joint_limitation(0, 1, cone) # Setting 0, joint 1.
```

Results on a 0.6 m arm with a target 0.5 m from the hand's starting point:

| Setting | FABRIK3D | CCDIK3D | JacobianIK3D |
|---------|----------|---------|--------------|
| Defaults | exact within 15 frames | 0.2 mm within 15 frames | 11 mm, then stops improving |
| `deterministic = true`, other defaults | never arrives | never arrives | never arrives |
| `deterministic = true`, 30 iterations, 20° limit | exact | 0.5 mm | 8 mm |

By default the solver continues from last frame's result, so a chain eases toward its target. Use `deterministic` for replays or networked games, and raise `max_iterations` and `angular_delta_limit` with it.

Joint limits can stop a chain short of its target. Keep limits few and wide.

## Look-at

```gdscript
var look := LookAtModifier3D.new()
skeleton.add_child(look)
look.bone_name = "Head"
look.target_node = look.get_path_to(target)
look.use_angle_limitation = true
look.symmetry_limitation = true
look.primary_limit_angle = deg_to_rad(140.0) # Total range: 70 degrees each side.
look.secondary_limit_angle = deg_to_rad(80.0)
look.duration = 0.3 # Eases when the target changes or is cleared.
```

`forward_axis` defaults to the bone's +Z. If the head turns the wrong way, the bone's forward is another axis.

Clear with `look.target_node = NodePath()` and the head eases back. Do not free the modifier while `is_interpolating()` is true.

## Two-handed grip

The second hand must follow the first hand's **solved** pose. `ModifierBoneTarget3D` runs inside the modifier list, so it is current. `BoneAttachment3D` lagged by 2 cm in the same test.

```text
Skeleton3D
├── TwoBoneIK3D            (left arm)
├── ModifierBoneTarget3D   (bone_name = "LeftHand")
│   └── OffHandGrip        (Marker3D, offset along the weapon)
└── TwoBoneIK3D            (right arm, target = OffHandGrip)
```

Show the weapon itself with an ordinary `BoneAttachment3D`, which follows the final pose.

## Doors, levers and pickups

Put a `Marker3D` on the prop as a palm frame (+Y along the fingers, +Z out of the palm, so -Z points away from the handle) and each frame, from a node with a late `process_priority`:

```gdscript
limb.set_palm_goal(handle_marker.global_transform)
limb.influence = move_toward(limb.influence, 1.0, delta / 0.25)
```

For a door, IK the hand to the handle and rotate the door. The hand follows. Release before the arm overstretches: `limb.stretch() > 1.0`.

## Popping and twist

- `LimitAngularVelocityModifier3D`, last in the list, caps how fast bones rotate.
- `BoneTwistDisperser3D` spreads wrist twist along forearm twist bones.

## Physics timing

If the character moves in `_physics_process`, set `skeleton.modifier_callback_mode_process` and the animation callback mode to the same mode, or targets and bones update at different rates.
