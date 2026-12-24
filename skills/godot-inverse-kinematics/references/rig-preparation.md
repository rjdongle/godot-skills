---
name: rig-preparation
description: Preparing Blender control rigs (Auto-Rig Pro, Rigify) so Godot IK can use them.
---

# Rig Preparation

IK needs each limb as one parent chain: upper arm > lower arm > hand. Control rigs from Blender often do not have one. In an Auto-Rig Pro rig checked for this skill, 209 of 828 bones deform the mesh, and the upper arm, forearm and hand deform bones have no deforming parent. Exporting "deform bones only" from it gives disconnected limbs that no solver can use.

## Steps

1. Export a **game rig**, not the control rig. In Auto-Rig Pro use its own game-engine export. For Rigify, use a game-rig conversion add-on or rebuild the parents. Leave out controller shapes (`cs_*` meshes).
2. In Godot, select the skeleton in the Advanced Import Settings, add a `BoneMap` with `SkeletonProfileHumanoid`, and check every arm, leg and finger bone. This gives the names that `IKLimb3D.create_arm()` expects.
3. Confirm the model faces +Z and has uniform scale.
4. Keep a slight bend in elbows and knees at rest. `IKLimb3D` reads the bend direction from it.
5. Split limbs (upper arm in two halves) are fine if the halves are in the chain. `TwoBoneIK3D` treats root to middle as one straight bone.

## Check the chain

```gdscript
func print_chain(skeleton: Skeleton3D, bone_name: String) -> void:
    var bone := skeleton.find_bone(bone_name)
    while bone >= 0:
        print(skeleton.get_bone_name(bone))
        bone = skeleton.get_bone_parent(bone)
# print_chain(skeleton, "LeftHand") must list LeftLowerArm and LeftUpperArm.
```

If only the hand prints, the export is broken. Fix it in Blender, not in Godot.
