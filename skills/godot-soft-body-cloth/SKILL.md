---
name: godot-soft-body-cloth
description: "Live cloth and soft skin on animated characters in Godot 4.4+ (tested on 4.8) with the PPF Cloth plugin: skirts, capes, coats and shirts that collide with the body, flesh that dents and wobbles, and two characters that press against each other. Use for PPFCloth3D or PPFSoftBody3D work, or when a garment falls off, clips, tangles, stretches or costs too much frame time."
license: MIT
compatibility:
  - godot-4.4
  - godot-4.5
  - godot-4.6
  - godot-4.7
  - godot-4.8
metadata:
  author: vl4dt
  version: 0.1.0
  tags:
    - godot
    - cloth-simulation
    - soft-body
    - gdextension
    - character-clothing
  created: 2026-12-24
---

# Soft Bodies and Cloth with PPF Cloth

[PPF Cloth](https://github.com/rjdongle/ppf-cloth-godot) is a native plugin with two nodes. This skill describes version 0.1.x.

| Node | Makes |
|------|-------|
| `PPFCloth3D` | A garment mesh hang, swing and collide with the body, other clothes and itself |
| `PPFSoftBody3D` | The skin of a character lag, dent and bulge, and collide with itself |

It is made for speed and gives **no guarantee that nothing passes through**. It is not ZOZO's contact solver, which it takes ideas from.

## Is it the right tool?

| Need | Use |
|------|-----|
| Skirt, cape, coat or soft skin on a skinned character | This plugin |
| Hair, ears, a tail, jewellery on bones | `SpringBoneSimulator3D` |
| A cushion, a flag or a ball without a skeleton | `SoftBody3D`. `PPFSoftBody3D` needs a `Skeleton3D` |
| Collision with `CollisionShape3D`, walls or the floor | Not covered. The nodes collide with **meshes** only, so list a `MeshInstance3D` |

## Install

Put `addons/ppf_cloth` from a [release](https://github.com/rjdongle/ppf-cloth-godot/releases) into the project, enable **PPF Cloth** in Project Settings > Plugins, and restart the editor once. If macOS blocks the library, run `xattr -dr com.apple.quarantine .` in the unzipped folder.

Check that it is loaded, also in a headless run:

```gdscript
func _ready() -> void:
    if not ClassDB.class_exists(&"PPFCloth3D"):
        push_error("The PPF Cloth library is missing or was not loaded.")
```

## Dress a character

The character needs a `Skeleton3D`, with the body and every garment as separate skinned `MeshInstance3D` nodes.

```gdscript
func add_soft_skin(body: MeshInstance3D) -> PPFSoftBody3D:
    var flesh := PPFSoftBody3D.new()
    add_child(flesh)
    flesh.target_mesh = flesh.get_path_to(body)
    return flesh

func add_cloth(garment: MeshInstance3D, obstacles: Array[MeshInstance3D]) -> PPFCloth3D:
    var cloth := PPFCloth3D.new()
    add_child(cloth) # Before get_path_to().
    var paths: Array[NodePath] = []
    for obstacle in obstacles:
        paths.append(cloth.get_path_to(obstacle))
    cloth.colliders = paths # The body, then any clothes underneath.
    cloth.target_mesh = cloth.get_path_to(garment)
    return cloth
```

List the original meshes. If one of them is simulated, the plugin uses its simulated surface by itself. The original is hidden while the simulation runs.

In the editor: select the mesh and choose **PPF Cloth > Make selected meshes live cloth** or **Make selected body soft** in the 3D toolbar.

### Choose how a garment is held

| Garment | `pin_mode` |
|---------|------------|
| Skirt, cape, anything that hangs from its top edge | `PIN_TOP` (default), with `pin_size` and `pin_falloff` as shares of its height |
| Shirt, coat, trousers that should partly move | `PIN_BONES` with `pin_bones`, or `PIN_VERTEX_COLOR` (red is held) |
| Tight clothes | `PIN_ALL`. Not simulated, but it rides on the soft skin, so skin does not poke through. Nearly free |

Prefer `PIN_ALL` for everything that does not visibly swing.

### Settings to reach for first

| Goal | Setting |
|------|---------|
| Skin shows through cloth | Raise `thickness` |
| Fast turns throw the clothes about | Lower `inertia` (1 to 0) |
| Cloth ends up far from the body, or tangled | Set `max_distance` (metres from the animated shape, 0 is off) |
| Stiff or shaped garment | Raise `shape_follow`, or pick a `fabric` such as `FABRIC_DENIM` |
| Softer or firmer flesh | `softness`, `damping`, `volume_preservation` |
| Parts that must stay firm | `rigid_bones`: words found in bone names, head, hand and foot by default. Bones below them stay firm too |

## Rules

1. **Set up on load.** Changing `colliders` or `target_mesh` restarts the simulation and snaps the cloth to its animated shape. In a test it jumped 13 cm.
2. **Call `reset()` after a teleport or a camera cut.** Jumps of over `teleport_distance` (1 m) in one frame are caught without it.
3. **Animate and use IK as usual.** The nodes run after animation, IK and `skeleton_updated`, and follow the pose of the same frame.
4. **Move the character in `_process()`,** or turn on physics interpolation. Otherwise the clothes step at the physics rate.
5. **Give garments real skin weights.** Even loose cloth is guided by its animated shape. A skirt that is weighted to the hips alone lets a raised leg through as soon as `max_distance` is set.
6. **Keep meshes light.** Aim for at most a few thousand vertices per garment and about 5,000 for a soft body.

## Two characters that touch

Read [references/touching-characters.md](references/touching-characters.md) for hugs, holds, throws and floor contact. In short: list each body in the other's `colliders`, let only **one** of two touching garments list the other, and do it before the scene starts.

[assets/soft_fighter_3d.gd](assets/soft_fighter_3d.gd) does this wiring.

## Measure

```gdscript
func print_cost(node: PPFCloth3D) -> void:
    var stats := node.get_stats()
    print("all nodes: %.1f ms, this one: %.1f ms, %d vertices, stretch %.2f" % [
            stats.frame_ms, stats.cpu_ms, stats.particles, stats.max_strain])
```

`frame_ms` is how long the game waits for all nodes together. `cpu_ms` is one node's work, on whichever cores. A `max_strain` that stays above 1 means the cloth is caught or tangled.

Too slow? In this order: use `PIN_ALL` for tight clothes, shorten `colliders`, turn off `self_collision` on tight cloth, use lighter meshes, lower `substeps` (default 8 for cloth, 4 for skin). Set `enabled` to false for characters far away.

## Common Pitfalls

| Symptom | Cause |
|---------|-------|
| "No vertex is pinned, so the garment would fall off" | The pin settings match nothing. Check `pin_bones` names or the vertex colors |
| Soft body does nothing | The mesh has no `Skeleton3D`, or its bones match `rigid_bones` |
| Garment starts inside another and knots | The modelled layers overlap. Move them apart in the model |
| Two skirts tangle into a ball | Both list each other. Let one side list the other |
| Clothes stay tangled after a fall | Use `max_distance`, or call `reset()` out of sight |
| Two folds of the same belly overlap | Skin does not collide with skin of the same bone |
| A limb still sinks in | Flesh gives way by at most half its depth. Pose the bones less deep |
| Blend shape changes are ignored | They are read at the start. Call `rebuild()`, which also restarts the cloth |
