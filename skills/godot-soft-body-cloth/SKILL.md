---
name: godot-soft-body-cloth
description: "Soft body collisions and live cloth on animated characters in Godot with the PPF Cloth plugin 0.2: flesh that dents under hands, punches and other bodies, skirts, capes and shirts that collide, and two characters that grapple. Compute shaders on Godot 4.8 (processor fallback from 4.4). Use for PPFCloth3D or PPFSoftBody3D work, or when skin does not dent, two bodies pass into each other, a garment falls off, clips, tangles or stretches, or the simulation costs too much frame time."
license: MIT
compatibility:
  - godot-4.4
  - godot-4.5
  - godot-4.6
  - godot-4.7
  - godot-4.8
metadata:
  author: vl4dt
  version: 0.2.0
  tags:
    - godot
    - soft-body
    - cloth-simulation
    - compute-shader
    - gdextension
    - character-clothing
  created: 2026-12-24
---

# Soft Bodies and Cloth with PPF Cloth

[PPF Cloth](https://github.com/rjdongle/ppf-cloth-godot) is a native plugin with two nodes. This skill describes version 0.2.x. Nothing is baked: everything is simulated while the game runs.

| Node | Makes |
|------|-------|
| `PPFSoftBody3D` | The skin of a character lag, dent and bulge, and collide with itself and with other bodies |
| `PPFCloth3D` | A garment mesh hang, swing and collide with the body, other clothes and itself |

It is made for speed and gives **no guarantee that nothing passes through**. It takes ideas from ZOZO's Contact Solver but is not that solver.

## Is it the right tool?

| Need | Use |
|------|-----|
| Flesh, skirt, cape or shirt on a skinned character | This plugin |
| Hair, ears, a tail, jewellery on bones | `SpringBoneSimulator3D` |
| A cushion, a flag or a ball without a skeleton | `SoftBody3D` (skill `godot-jolt-physics`). `PPFSoftBody3D` needs a `Skeleton3D` |
| Collision with `CollisionShape3D`, walls or the floor | Not covered. The nodes collide with **meshes** only, so list a `MeshInstance3D` |

## Where it runs

| Setup | Solver |
|-------|--------|
| Godot 4.8+, Forward+ or Mobile renderer, a window | Compute shaders, written straight into the drawn meshes |
| Headless, Compatibility renderer, Godot 4.4 to 4.7, thread model other than Safe | The processor: same nodes, much slower, nearly the same motion |

`PPFDeformable3D.get_gpu_problem()` returns why the processor is in use, or an empty string. There is no switch to choose.

## Install

1. Download `ppf-cloth-0.2.x.zip` from the [releases](https://github.com/rjdongle/ppf-cloth-godot/releases). The repository is private: you need access to it.
2. Copy its `addons/ppf_cloth` into the project, enable **PPF Cloth** in Project Settings > Plugins, and restart the editor once.
3. On macOS, if the library is blocked, run `xattr -dr com.apple.quarantine .` in the unzipped folder **before** copying.

Check that it is loaded. A project without the library otherwise runs with nothing simulated:

```gdscript
func _ready() -> void:
    if not ClassDB.class_exists(&"PPFSoftBody3D"):
        push_error("The PPF Cloth library is missing or was not loaded.")
```

For a headless run of a project that was never opened in the editor, write the line `res://addons/ppf_cloth/ppf_cloth.gdextension` into `.godot/extension_list.cfg`.

## Set up a character

The character needs a `Skeleton3D`, with the body and every garment as separate skinned `MeshInstance3D` nodes.

```gdscript
func add_soft_skin(body: MeshInstance3D) -> PPFSoftBody3D:
    var flesh := PPFSoftBody3D.new()
    add_child(flesh) # Before get_path_to().
    flesh.target_mesh = flesh.get_path_to(body)
    return flesh

func add_cloth(garment: MeshInstance3D, obstacles: Array[MeshInstance3D]) -> PPFCloth3D:
    var cloth := PPFCloth3D.new()
    add_child(cloth)
    var paths: Array[NodePath] = []
    for obstacle in obstacles:
        paths.append(cloth.get_path_to(obstacle))
    cloth.colliders = paths # The body, then any clothes underneath.
    cloth.target_mesh = cloth.get_path_to(garment)
    return cloth
```

List the original meshes: if one is simulated, the plugin uses its simulated surface by itself. In the editor, select the mesh and use **PPF Cloth > Make selected body soft** or **Make selected meshes live cloth** in the 3D toolbar.

## Soft body collisions

For two characters, or a character and any mesh that should press into it:

```gdscript
func collide_bodies(first: PPFSoftBody3D, first_body: MeshInstance3D,
        second: PPFSoftBody3D, second_body: MeshInstance3D) -> void:
    first.colliders = [first.get_path_to(second_body)] as Array[NodePath]
    second.colliders = [second.get_path_to(first_body)] as Array[NodePath]
```

- List **both** ways, so that both give way.
- `self_collision` (on by default) handles a hand on its own belly or an arm against the side.
- Hands, heads and other stiff parts (`rigid_bones`) press into the other's soft skin. They hardly give way themselves, so **the pose must keep hands out of heads** and not sink a grip more than the flesh can take.
- Aim an IK hand about 1 cm below soft skin. Aimed exactly at it, it hovers.
- Flesh gives way by at most half its depth, which is thin over bone.

| Goal | Setting on `PPFSoftBody3D` | Default |
|------|---------------------------|---------|
| Softer or firmer flesh | `softness` | 0.5 |
| Settle sooner, wobble less | `damping` | 0.35 |
| More bulge beside a dent | `volume_preservation` | 0.7 |
| Parts that stay firm | `rigid_bones`: words found in bone names, with all bones below them | head, hand, foot |
| Only these parts are soft | `soft_bones` | empty |
| Paint softness per vertex (green) | `use_vertex_color` | off |
| Clothes press harder into skin | `cloth_pressure` | 1.0 |

The defaults give firm, athletic flesh that gives way under pressure and settles quickly.

## Cloth

| Garment | `pin_mode` |
|---------|------------|
| Skirt, cape, anything that hangs from its top edge | `PIN_TOP` (default), with `pin_size` and `pin_falloff` as shares of its height |
| Shirt, coat, trousers that should partly move | `PIN_BONES` with `pin_bones`, or `PIN_VERTEX_COLOR` (red is held) |
| Tight clothes | `PIN_ALL`. Not simulated, but it rides on the soft skin, so skin does not poke through. Nearly free |

| Goal | Setting on `PPFCloth3D` |
|------|------------------------|
| Skin shows through | Raise `thickness` |
| Fast turns throw clothes about | Lower `inertia` (1 to 0) |
| Cloth ends far from the body | Set `max_distance` (metres from the animated shape, 0 is off) |
| Stiff or shaped garment | Raise `shape_follow`, or pick a `fabric` such as `FABRIC_DENIM` |

## Rules

1. **Set up on load.** Changing `colliders` or `target_mesh` restarts the simulation and snaps to the animated shape.
2. **Call `reset()` after a teleport or camera cut.** Jumps over `teleport_distance` (1 m) in one frame are caught without it.
3. **Animate and use IK as usual.** The nodes run after animation, IK and `skeleton_updated`, on the pose of the same frame.
4. **Move characters in `_process()`,** or turn on physics interpolation.
5. **Give garments real skin weights.** Loose cloth is still guided by its animated shape.
6. **Of two garments that touch, only one lists the other.** When both do, they tangle.

Read [references/touching-characters.md](references/touching-characters.md) for hugs, holds, throws and floor contact. [assets/soft_fighter_3d.gd](assets/soft_fighter_3d.gd) wires up a pair.

## Measure

```gdscript
func print_cost(node: PPFSoftBody3D) -> void:
    var stats := node.get_stats()
    print("waited %.1f ms, graphics card %.1f ms, %d vertices %s" % [
            stats.frame_ms, stats.gpu_ms, stats.particles, PPFDeformable3D.get_gpu_problem()])
```

- `frame_ms`: how long the game waits for all nodes. Under 1 ms with compute shaders, so also measure the whole frame with V-Sync off (`--disable-vsync`).
- `gpu_ms`: graphics card time of all nodes together. It is 0 where Godot cannot time the card, such as on a virtual Mac.
- With compute shaders, `contacts`, `self_contacts` and `max_strain` stay 0.
- `get_simulated_positions()` waits for the graphics card. Use it in tests, not every frame.
- A headless run measures the processor, never the compute shaders.

For scale: two characters with 79,744 simulated vertices in contact took about 9 ms per whole frame on an M4 Max.

Too slow? In this order: `PIN_ALL` for tight clothes, shorter `colliders`, `self_collision` off on tight cloth, lighter meshes, fewer `substeps`, `enabled = false` for characters far away.

## Common pitfalls

| Symptom | Cause |
|---------|-------|
| Bodies pass into each other | Neither lists the other in `colliders`, or only meshes that are not soft bodies give way |
| Soft body does nothing | No `Skeleton3D`, or its bones all match `rigid_bones` |
| A hand or grip stays a few cm inside | It is stiff. Pose it less deep |
| A knee or other very fast blow sinks in for 2 or 3 frames | Known limit. Hide it with the camera or effects, or slow the blow |
| Two folds of one belly overlap | Skin does not collide with skin of the same bone |
| "No vertex is pinned, so the garment would fall off" | Pin settings match nothing. Check `pin_bones` names or vertex colors |
| Two skirts tangle | Both list each other |
| A tight top stays inside its wearer after a hard fall | Known limit. `reset()` out of sight |
| Blend shape changes are ignored | Read at the start. Call `rebuild()`, which restarts |
| Works in the game, slow in CI | CI is headless or has no usable graphics card, so the processor runs |
