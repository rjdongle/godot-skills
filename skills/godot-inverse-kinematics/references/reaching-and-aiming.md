---
name: reaching-and-aiming
description: Reaching, doors, two-handed grips, look-at and weapon aiming with Godot 4.6+ IK.
---

# Reaching and Aiming

## Reach for something

```gdscript
func reach(limb: IKLimb3D, point: Vector3, delta: float) -> void:
    limb.target.global_position = point
    var wanted := 1.0 if limb.stretch() < 1.0 else 0.0 # Do not strain for the unreachable.
    limb.influence = move_toward(limb.influence, wanted, delta / 0.25)
```

Start from an animation that already moves the limb roughly there, and let IK do the last part.

## Doors, levers and pickups

These use the palm frame from `IKLimb3D.create_arm()`, which needs humanoid bone names. On other rigs, set `limb.palm` yourself.

Put a `Marker3D` on the prop as a palm frame (+Y along the fingers, +Z out of the palm, so -Z points away from the handle) and each frame, from a node with a late `process_priority`:

```gdscript
limb.set_palm_goal(handle_marker.global_transform)
limb.influence = move_toward(limb.influence, 1.0, delta / 0.25)
```

For a door, IK the hand to the handle and rotate the door. The hand follows. Release before the arm overstretches: `limb.stretch() > 1.0`.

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

Clear with `look.target_node = NodePath()` and the head eases back. Do not free the modifier while `is_interpolating()` is true (4.8; earlier versions return the opposite, so compare `get_interpolation_remaining()` with 0 there).

For a natural turn, spread it: one `LookAtModifier3D` each on chest, neck and head, in that order, with `influence` around 0.2, 0.5 and 1.0.

## Aim a weapon exactly

Do not rotate the spine until the barrel happens to line up. Aim the weapon itself, then bring the hands to it with IK. The barrel is then exact, whatever the body does.

```gdscript
# On a node with process_priority = 1000. The weapon is NOT parented to a hand bone.
# grip_right and grip_left are Marker3D children of the weapon, used as palm frames.
func aim_weapon(weapon: Node3D, shoulder: Vector3, point: Vector3) -> void:
    var direction := shoulder.direction_to(point)
    weapon.global_position = shoulder + direction * 0.25
    weapon.look_at(point) # Barrel along the weapon's -Z.
    right_arm.set_palm_goal(grip_right.global_transform)
    left_arm.set_palm_goal(grip_left.global_transform)
```

Pass `right_arm.shoulder_position()` as `shoulder`. Add a `LookAtModifier3D` on the chest with a low `influence`, above the arm IK nodes, so the body turns along. Keep it low: a strong turn moves the shoulder away from the weapon.
