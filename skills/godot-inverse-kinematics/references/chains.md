---
name: chains
description: Tails, tentacles, spines, joint limits, spline IK and solver settings in Godot 4.6+.
---

# Chains

Class tree: `SkeletonModifier3D` > `IKModifier3D` > `TwoBoneIK3D` and `ChainIK3D` > `SplineIK3D` and `IterateIK3D` > `FABRIK3D`, `CCDIK3D`, `JacobianIK3D`.

One node can hold several chains. Set `setting_count`, then pass the index as the first argument.

## Chain reaching a target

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

Joint limits can stop a chain short of its target. Keep limits few and wide. They are measured from the pose before the solver runs. Since 4.8, `chain.set_joint_use_rest_for_limitation(0, 1, true)` measures from the rest pose, so an animation cannot shift them.

Other traits, from the engine docs: `FABRIK3D` zig-zags when the target is close to the root, `CCDIK3D` can flip or oscillate there, and none of the three changes a bone's twist.

## Which way a chain bends

`FABRIK3D`, `CCDIK3D` and `JacobianIK3D` have no pole. The bend comes from the starting pose, so a perfectly straight chain has no preferred side. Give the rest pose a slight curve in the direction you want. For a hinge such as a crane arm, restrict the joint:

```gdscript
chain.set_joint_rotation_axis(0, 1, SkeletonModifier3D.ROTATION_AXIS_X)
```

## Along a curve

```gdscript
var spline := SplineIK3D.new()
skeleton.add_child(spline)
spline.setting_count = 1
spline.set_root_bone_name(0, "Tail1")
spline.set_end_bone_name(0, "Tail6")
spline.set_path_3d(0, spline.get_path_to(path)) # A Path3D. Move its curve points to animate.
```

Start the curve at the root bone. If they are apart, the chain first heads straight for the start of the curve. Bone twist follows `Curve3D` point tilt.

## Tentacle that grabs

Fade between a `SplineIK3D` for idle motion and a `FABRIK3D` for the grab by tweening `influence` on the second node, placed below the first.

## Tail that only swings

Use `SpringBoneSimulator3D`. Put it below the IK nodes, so it reacts to their result. If it must not pass through arms, legs or another character, see [hair-and-clothing.md](hair-and-clothing.md).

## Popping and twist

- `LimitAngularVelocityModifier3D`, last in the list, caps how fast bones rotate.
- `BoneTwistDisperser3D` spreads wrist twist along forearm twist bones.

## Physics timing

If the character moves in `_physics_process`, set `skeleton.modifier_callback_mode_process` and the animation callback mode to the same mode, or targets and bones update at different rates.
