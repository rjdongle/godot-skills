---
name: 2d-ik
description: Skeleton2D IK setup, frame order and limits in Godot 4.8.
---

# 2D IK

`SkeletonModificationStack2D` and every `SkeletonModification2D` are marked experimental in Godot 4.8. They work, but the API may change.

## One arm

```gdscript
var ik := SkeletonModification2DTwoBoneIK.new()
var stack := SkeletonModificationStack2D.new()
stack.add_modification(ik)
skeleton.set_modification_stack(stack)
stack.enabled = true # Off by default.
ik.target_nodepath = skeleton.get_path_to(target)
ik.set_joint_one_bone2d_node(skeleton.get_path_to(upper_arm))
ik.set_joint_two_bone2d_node(skeleton.get_path_to(lower_arm))
ik.flip_bend_direction = true
```

Paths are relative to the `Skeleton2D`. The tip of the second bone lands on the target, so the hand bone's origin does too.

## Frame order

`Skeleton2D` runs its stack in its own process step. Order is `process_priority`, then tree order. Results with an `AnimationPlayer` keying the arm:

| Setup | IK visible? |
|-------|-------------|
| `AnimationPlayer` below `Skeleton2D`, equal priority | No, overwritten every frame |
| `AnimationPlayer` above `Skeleton2D` | Yes |
| `skeleton.process_priority` higher than the player's | Yes, wherever it sits |

A node that moves targets belongs between them: player 0, targets 100, skeleton 200.

## Things to know

- `stack.strength` fades the whole stack, not one arm. To fade one arm, move its target from the animated hand position to the goal, as `character_contact_2d.gd` does.
- Turning a modification off returns the bones to the animated pose.
- A stack is a `Resource`. Instances of one scene share it unless it is local to the scene or built in code.
- Bone length must match the distance to the child. Bones added in code one at a time, inside the tree, measure themselves before their child exists and keep a wrong length. Build the whole hierarchy first, then add it to the tree.
- `SkeletonModification2DLookAt` aims a head or hand. `FABRIK` and `CCDIK` handle longer chains. `CCDIK` needs `tip_nodepath`, a node at the end of the last bone.
- Drawing order decides whether a handshake reads. Raise `z_index` on one hand, and draw the thumb as a separate sprite above the other hand.
