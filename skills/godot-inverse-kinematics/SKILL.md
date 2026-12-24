---
name: godot-inverse-kinematics
description: "Inverse kinematics in Godot 4.6+ (tested on 4.8) for any rig, in 3D and 2D: foot placement, reaching and gripping, aiming and look-at, multi-legged creatures, tails and tentacles, two characters touching (hug, sparring, dancing, carrying, wrestling), hair and skirts that must not clip. Use for TwoBoneIK3D, FABRIK3D, CCDIK3D, SplineIK3D, LookAtModifier3D, SkeletonModifier3D or SkeletonModification2D work, or when IK does nothing, twists, jitters or lags a frame."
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
    - inverse-kinematics
    - procedural-animation
    - skeletonmodifier3d
    - skeleton2d
  created: 2026-12-24
---

# Inverse Kinematics for Godot 4.6+

Animation sets joint angles and the hand ends up somewhere. Inverse kinematics (IK) does the reverse: you give the end point, and the solver finds the joint angles. It works on any chain of bones: arms, legs, insect limbs, tails, cranes, turrets.

Godot 4.6 replaced the 3D IK system. **Do not use `SkeletonIK3D`, `start()` or `set_bone_global_pose_override()`**: older tutorials do, and `SkeletonIK3D` is deprecated.

## How it fits together

| | 3D | 2D |
|---|----|----|
| What solves | `SkeletonModifier3D` nodes, direct children of `Skeleton3D` | `SkeletonModification2D` resources in a `SkeletonModificationStack2D` on `Skeleton2D` |
| When | Deferred, after all animation and `_process()` | In the `Skeleton2D`'s own process step |
| Order | Child order, top to bottom | Stack index order |
| Fade in and out | `influence`, per node | `strength`, whole stack only |
| Status | Stable | Marked experimental |

You move a **target** node. The solver bends the chain toward it every frame. For two-segment limbs, a **pole** decides which way the elbow or knee points.

## Pick the solver (3D)

| The chain is | Use |
|--------------|-----|
| Two segments: arm, leg, insect limb | `TwoBoneIK3D`. Exact and cheap. The default choice |
| Three or more segments, no joint limits | `FABRIK3D` |
| Three or more segments with joint limits | `CCDIK3D` + `JointLimitationCone3D` |
| Any length, slow and organic motion | `JacobianIK3D` |
| Following a curve: tentacle, snake, rope | `SplineIK3D` |
| One bone facing something: head, eye, turret | `LookAtModifier3D` (limits, easing) or `AimModifier3D` (simple) |
| Just swinging behind the body: hair, skirt, passive tail | Not IK. Use `SpringBoneSimulator3D`, or [references/hair-and-clothing.md](references/hair-and-clothing.md) when arms, legs or another character touch it |

## Pick the recipe

| Goal | Read |
|------|------|
| Feet on stairs and slopes, spiders and other legged creatures | [references/legs-and-creatures.md](references/legs-and-creatures.md) |
| Reaching, doors, two-handed weapons, aiming, look-at | [references/reaching-and-aiming.md](references/reaching-and-aiming.md) |
| Tails, tentacles, spines, joint limits, solver settings | [references/chains.md](references/chains.md) |
| Anything in 2D | [references/2d-ik.md](references/2d-ik.md) |
| Two characters touching: handshake, high-five, hug, or a contact of your own | [references/character-contact.md](references/character-contact.md) |
| Sparring: forearm blocks, wrist grabs, counters | [references/sparring.md](references/sparring.md) |
| Partner dancing: closed hold, underarm turn | [references/partner-dancing.md](references/partner-dancing.md) |
| Carrying or supporting someone: support walk, piggyback, both arms | [references/carrying-and-support.md](references/carrying-and-support.md) |
| Wrestling: tie-up, body lock, takedown, pin | [references/wrestling.md](references/wrestling.md) |
| A rig from Blender that IK cannot use | [references/rig-preparation.md](references/rig-preparation.md) |
| Hair, skirts, coats and capes that must not pass through arms and legs | [references/hair-and-clothing.md](references/hair-and-clothing.md) |

Ready-made GDScript is in [assets/](assets/). Copy only what the recipe names.

## A limb on any rig (3D)

The short way is `assets/ik_limb_3d.gd`. Bone names are yours, and it works out the bend direction from the rest pose:

```gdscript
# The last argument is where the joint points if the rest pose is perfectly straight.
var limb := IKLimb3D.create(skeleton, "Shoulder", "Elbow", "Wrist", Vector3.FORWARD)
limb.influence = 1.0
limb.target.global_position = goal
```

The same thing with plain nodes:

```gdscript
var ik := TwoBoneIK3D.new()
skeleton.add_child(ik) # Must be a direct child of the Skeleton3D.
ik.setting_count = 1
ik.set_root_bone_name(0, "LeftUpperArm")
ik.set_middle_bone_name(0, "LeftLowerArm")
ik.set_end_bone_name(0, "LeftHand")
ik.set_target_node(0, ik.get_path_to(target))
ik.set_pole_node(0, ik.get_path_to(pole)) # Required. Without it, nothing solves.
# Which way the elbow points at rest, converted to the middle bone's space.
var bend := Vector3.FORWARD # -Z is behind a character facing +Z. Use BACK for knees.
var middle := skeleton.find_bone("LeftLowerArm")
ik.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_CUSTOM)
ik.set_pole_direction_vector(0, skeleton.get_bone_global_rest(middle).basis.inverse() * bend)
```

In the editor: add a `TwoBoneIK3D` under the `Skeleton3D`, add one element to its settings, then set root, middle and end bones, target node, pole node and pole direction.

### Rules for every 3D setup

1. **Every limb needs a pole node and a pole direction.** Without the node nothing solves. Without the direction the lower segment twists. The direction is in the middle bone's local space, so derive it from the rest pose instead of guessing an axis.
2. **The bones must be one parent chain.** Root must be an ancestor of middle, and middle of end.
3. **IK positions the end bone. It does not rotate it.** Add a `CopyTransformModifier3D` below the IK node to match the target's rotation.
4. **Out of reach is silent.** The limb goes straight and stops short. Compare the distance with the limb's length first.
5. **Order parents before children:** spine, limbs, end rotation, fingers.
6. **Fade with `influence`, not by moving the target.** Below 1.0 the end is off the target by design.
7. **Move targets before the solve.** Set them in `_process()`. If they depend on this frame's animation, use a node with `process_priority = 1000`.
8. **Do not aim one chain at another chain that aims back.** Give both a shared target that neither owns.

## A limb in 2D

```gdscript
var ik := SkeletonModification2DTwoBoneIK.new()
var stack := SkeletonModificationStack2D.new()
stack.add_modification(ik)
skeleton.set_modification_stack(stack)
stack.enabled = true # Off by default.
skeleton.process_priority = 200 # Run after AnimationPlayer, or it overwrites the IK.
ik.target_nodepath = skeleton.get_path_to(target)
ik.set_joint_one_bone2d_node(skeleton.get_path_to(upper_bone))
ik.set_joint_two_bone2d_node(skeleton.get_path_to(lower_bone))
ik.flip_bend_direction = false # Flip when the joint bends the wrong way.
```

## Writing your own solver

Extend `SkeletonModifier3D`, override `_process_modification_with_delta()`, and write bone poses through `get_skeleton()`. Apply 100% of the effect: the skeleton blends `influence` afterwards. Two working examples are `assets/foot_planter_3d.gd` and `assets/finger_curl_3d.gd`.

## Check your work

Most IK mistakes raise no error. Scan scenes without the editor:

```bash
godot --headless --path . -s path/to/check_ik.gd -- res://player.tscn
```

The script is [scripts/check_ik.gd](scripts/check_ik.gd). To test that a chain really arrives, read the final pose from `skeleton_updated`, the only signal that fires after every modifier **and** its influence:

```gdscript
skeleton.skeleton_updated.connect(func() -> void:
    var hand := skeleton.find_bone("LeftHand")
    var final_pose := skeleton.global_transform * skeleton.get_bone_global_pose(hand)
    print(final_pose.origin.distance_to(target.global_position)))
```

## Common Pitfalls

| Symptom | Cause |
|---------|-------|
| 3D IK does nothing | No pole node, a misspelled bone, or the modifier is not a direct child of the `Skeleton3D` |
| Forearm or shin twisted | Pole direction left at `NONE` or a guessed axis |
| End bone lags a target on the same skeleton | The target follows a `BoneAttachment3D`. Use `ModifierBoneTarget3D` |
| `get_bone_global_pose()` ignores IK | Read outside `skeleton_updated`, so you get the animated pose |
| `modification_processed` shows full IK at half influence | It fires before influence is blended |
| FABRIK or CCDIK never arrives | `deterministic` is on with default iterations, which allow about 8° in total |
| 2D IK does nothing | The `AnimationPlayer` runs after the `Skeleton2D`. Raise the skeleton's `process_priority` |
| 2D limb goes straight and overshoots | Bone lengths are wrong. See the 2D reference |
| Arm springs back to the animation | The target node was freed. No error is raised |
| Limits wander with the animation | They count from the animated pose. To count from the rest pose, set `use_rest_for_limitation` on `LookAtModifier3D`, or `set_joint_use_rest_for_limitation()` on chains (4.8) |
| Head turns half as far as expected | `LookAtModifier3D` symmetric limits are the total range: 90° means 45° each side |
