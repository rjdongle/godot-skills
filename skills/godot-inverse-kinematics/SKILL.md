---
name: godot-inverse-kinematics
description: "Inverse kinematics in Godot 4.6+ (tested on 4.8), in 3D and 2D: two characters touching (handshake, high-five, hug, hand on shoulder), reaching, gripping, aiming and look-at. Use for TwoBoneIK3D, FABRIK3D, CCDIK3D, LookAtModifier3D, SkeletonModifier3D or SkeletonModification2D work, or when IK does nothing, twists, jitters or lags a frame."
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
    - character-interaction
    - skeletonmodifier3d
    - skeleton2d
  created: 2026-12-24
---

# Inverse Kinematics for Godot 4.6+

IK moves a hand or foot to a target and works out the elbow or knee. In Godot 3D it is a set of `SkeletonModifier3D` nodes that run after animation. In 2D it is a stack of resources on `Skeleton2D`.

Godot 4.6 replaced the 3D IK system. **Do not use `SkeletonIK3D`, `start()` or `set_bone_global_pose_override()`**: older tutorials do, and `SkeletonIK3D` is deprecated.

## Pick the tool

| Need | Use |
|------|-----|
| Two characters touching | `CharacterContact3D` / `CharacterContact2D` from [assets](assets/), see below |
| One arm or leg reaching a point | `TwoBoneIK3D`, or `IKLimb3D` from assets, which sets it up safely |
| Head, eyes or turret facing something | `LookAtModifier3D` (has angle limits and easing) |
| Tail, tentacle or spine, no joint limits | `FABRIK3D` |
| Chain with joint limits | `CCDIK3D` + `JointLimitationCone3D` |
| Slow, organic chain motion | `JacobianIK3D` |
| Bones along a curve | `SplineIK3D` |
| Hand rotation matching a target | `CopyTransformModifier3D` after the IK node |
| 2D arm or leg | `SkeletonModification2DTwoBoneIK` |

## Two characters touching (3D)

Copy `assets/ik_limb_3d.gd`, `assets/character_contact_3d.gd` and, for closed hands, `assets/finger_curl_3d.gd` into the project. Requirements: humanoid bone names (set a BoneMap with `SkeletonProfileHumanoid` in the import settings) and a model that faces +Z.

```gdscript
# Handshake. skeleton_a and skeleton_b are the two characters' Skeleton3D nodes.
var contact := CharacterContact3D.new()

func shake_hands() -> void:
    add_child(contact)
    contact.add_palm_meet(
            IKLimb3D.create_arm(skeleton_a, "Right"),
            IKLimb3D.create_arm(skeleton_b, "Right"),
            CharacterContact3D.Meet.HANDSHAKE) # or HIGH_FIVE
    contact.broken.connect(func() -> void: print("someone walked away"))
    if contact.required_stretch() > 0.95:
        return # Too far apart: walk the characters closer first.
    contact.begin(0.35)
    await contact.reached
    await get_tree().create_timer(1.5).timeout
    contact.end()
```

```gdscript
# Hand on shoulder. Point, normal and fingers are in the touched skeleton's rest space.
var bone := skeleton_b.find_bone("LeftUpperArm")
var skin_point := skeleton_b.get_bone_global_rest(bone).origin + Vector3(0, 0.05, 0)
contact.add_touch(IKLimb3D.create_arm(skeleton_a, "Right"), skeleton_b, "LeftShoulder",
        skin_point, Vector3.UP, Vector3.FORWARD)
```

```gdscript
# Hug. Fits both bodies by reading their meshes. Also copy hug_3d.gd and body_surface_3d.gd.
func hug(character_b: Node3D, hair: Array[MeshInstance3D]) -> void:
    var pair := Hug3D.new(skeleton_a, skeleton_b, hair) # About 0.2 s: do it on load and keep it.
    character_b.global_position = pair.partner_transform().origin
    character_b.global_rotation = pair.partner_transform().basis.get_euler()
    var hug_contact := pair.prepare(self)
    hug_contact.begin(0.6)
```

Create each limb **once per character** and reuse it. Every call adds modifier nodes.

### Rules that make contact work

If you write your own system, keep these. Details, hug tuning and skin placement: [references/character-contact.md](references/character-contact.md).

1. **Never aim A's hand at B's hand while B's aims at A's.** Each skeleton solves separately, so both chase a stale pose. In testing the hands stayed 11 cm apart. Aim both at one shared anchor that neither owns.
2. **Compute the anchor from animated poses, late in the frame.** A node with `process_priority = 1000` runs after animation, and modifiers run deferred after it. Both characters then solve from the same data.
3. **Aim the palm, not the wrist.** The IK end bone is the wrist. Offset the target by the palm.
4. **Match rotation separately.** `TwoBoneIK3D` positions the hand but does not orient it to the target.
5. **Check reach first and let go on overstretch.** Out of reach, the arm goes straight and stops short with no error.
6. **Full contact needs `influence = 1.0`.** Lower values blend bone rotations, so the hand is off the target.

## One limb by hand (3D)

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

Fade with `ik.influence` (0 to 1), not by moving the target. See [references/3d-modifiers.md](references/3d-modifiers.md) for the other solvers.

## Two characters touching (2D)

Copy `assets/character_contact_2d.gd`.

```gdscript
var contact := CharacterContact2D.new()
add_child(contact)
# Skeleton, upper arm, lower arm, hand (all Bone2D), wrist-to-palm distance, flip elbow.
contact.add_arm(skeleton_a, upper_a, lower_a, hand_a, 12.0, true)
contact.add_arm(skeleton_b, upper_b, lower_b, hand_b, 12.0, true)
contact.meet_halfway(Vector2(0, 25)) # Or contact.touch(torso_b, Vector2(0, -66))
contact.begin()
```

Set `flip` so the IK elbow bends the same way as the animation. Mirrored characters (`scale.x = -1`) work and use the same `flip` value.

**2D IK does nothing?** An `AnimationPlayer` below the `Skeleton2D` in the tree runs later and overwrites it. Give the `Skeleton2D` a higher `process_priority`. More: [references/2d-ik.md](references/2d-ik.md).

## Check your work

Most IK mistakes raise no error. Scan scenes without the editor:

```bash
godot --headless --path . -s path/to/check_ik.gd -- res://player.tscn
```

The script is [scripts/check_ik.gd](scripts/check_ik.gd). To test that hands really meet, read the final pose from `skeleton_updated`, the only signal that fires after every modifier **and** its influence:

```gdscript
skeleton.skeleton_updated.connect(func() -> void:
    var hand := skeleton.find_bone("RightHand")
    var final_pose := skeleton.global_transform * skeleton.get_bone_global_pose(hand)
    print(final_pose.origin.distance_to(target.global_position)))
```

## Common Pitfalls

| Symptom | Cause |
|---------|-------|
| 3D IK does nothing | No pole node, a misspelled bone, or the modifier is not a direct child of the `Skeleton3D` |
| Forearm twisted | Pole direction left at `NONE` or a guessed axis |
| Hand lags its target by a frame | Target is a `BoneAttachment3D` on the same skeleton. Use `ModifierBoneTarget3D` |
| `get_bone_global_pose()` ignores IK | Read outside `skeleton_updated`, so you get the animated pose |
| `modification_processed` shows full IK at half influence | It fires before influence is blended |
| FABRIK or CCDIK never arrives | `deterministic` is on with default iterations, which allow about 8° in total |
| Arm springs back to the animation | The target node was freed. No error is raised |
| Head turns half as far as expected | `LookAtModifier3D` symmetric limits are the total range: 90° means 45° each side |

## References

- [references/character-contact.md](references/character-contact.md): how contact works, hugs, placing hands on the skin, multiplayer
- [references/3d-modifiers.md](references/3d-modifiers.md): solvers, order, look-at, two-handed grips
- [references/2d-ik.md](references/2d-ik.md): 2D setup, frame order, limits
- [references/rig-preparation.md](references/rig-preparation.md): getting a Blender rig into shape for IK
