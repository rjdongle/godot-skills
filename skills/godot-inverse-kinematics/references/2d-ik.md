---
name: 2d-ik
description: Skeleton2D IK for limbs, feet, tails and look-at, with frame order and limits in Godot 4.8.
---

# 2D IK

`SkeletonModificationStack2D` and every `SkeletonModification2D` are marked experimental in Godot 4.8. They work, but the API may change.

Setting up one limb is in [SKILL.md](../SKILL.md). Paths are relative to the `Skeleton2D`. The tip of the second bone lands on the target, so the origin of the next bone does too.

## Frame order

`Skeleton2D` runs its stack in its own process step. Order is `process_priority`, then tree order. Results with an `AnimationPlayer` keying the arm:

| Setup | IK visible? |
|-------|-------------|
| `AnimationPlayer` below `Skeleton2D`, equal priority | No, overwritten every frame |
| `AnimationPlayer` above `Skeleton2D` | Yes |
| `skeleton.process_priority` higher than the player's | Yes, wherever it sits |

A node that moves targets belongs between them: player 0, targets 100, skeleton 200.

## Feet on the ground

Run this from a node with `process_priority = 100`, between the animation and the skeleton. `ray` is a `RayCast2D` that points down and does not hit the character.

```gdscript
func plant_foot(ray: RayCast2D, foot: Bone2D, target: Node2D, sole_y: float) -> void:
    # sole_y is the character's ground level in world space.
    ray.global_position = Vector2(foot.global_position.x, sole_y - 40.0)
    ray.force_raycast_update()
    var offset := 0.0
    if ray.is_colliding():
        offset = ray.get_collision_point().y - sole_y
    target.global_position = foot.global_position + Vector2(0, offset)
```

`foot.global_position` is the animated position here, so every leg bone must be keyed. Lower the hip bone by the largest downward offset too, or that leg cannot reach.

## Tails and tentacles

```gdscript
func tail_2d(skeleton: Skeleton2D, bones: Array[Bone2D], target: Node2D) -> void:
    var chain := SkeletonModification2DFABRIK.new()
    var stack := SkeletonModificationStack2D.new()
    stack.add_modification(chain)
    skeleton.set_modification_stack(stack)
    stack.enabled = true
    chain.target_nodepath = skeleton.get_path_to(target)
    chain.fabrik_data_chain_length = bones.size() # Set before the joints.
    for i in bones.size():
        chain.set_fabrik_joint_bone2d_node(i, skeleton.get_path_to(bones[i]))
```

For a tail that only swings, use `SkeletonModification2DJiggle`.

## Head or turret

```gdscript
func look_2d(skeleton: Skeleton2D, head: Bone2D, target: Node2D) -> void:
    var look := SkeletonModification2DLookAt.new()
    var stack := SkeletonModificationStack2D.new()
    stack.add_modification(look)
    skeleton.set_modification_stack(stack)
    stack.enabled = true
    look.set_bone2d_node(skeleton.get_path_to(head))
    look.target_nodepath = skeleton.get_path_to(target)
    look.set_enable_constraint(true)
    look.set_constraint_angle_min(deg_to_rad(-60.0))
    look.set_constraint_angle_max(deg_to_rad(60.0))
    look.set_constraint_angle_invert(true) # Needed because this range crosses zero.
```

Angles are wrapped to 0..360 before clamping, so -60..60 is read as 60..300, the opposite of what you want. Invert any range that crosses zero, or it will block the front and allow the back. `CCDIK` joints clamp the same way.

The bone's own angle (`set_bone_angle()`) is the direction that faces the target.

## Things to know

- `stack.strength` fades the whole stack, not one arm. To fade one arm, move its target from the animated hand position to the goal, as `character_contact_2d.gd` does.
- Turning a modification off returns the bones to the animated pose.
- A stack is a `Resource`. Instances of one scene share it unless it is local to the scene or built in code.
- Bone length must match the distance to the child. Bones added in code one at a time, inside the tree, measure themselves before their child exists and keep a wrong length. Build the whole hierarchy first, then add it to the tree.
- `SkeletonModification2DLookAt` aims a head or hand. `FABRIK` and `CCDIK` handle longer chains. `CCDIK` needs `tip_nodepath`, a node at the end of the last bone.
- Drawing order decides whether a handshake reads. Raise `z_index` on one hand, and draw the thumb as a separate sprite above the other hand.
