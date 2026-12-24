---
name: hair-and-clothing
description: Hair, skirts, coats and capes that swing and stay clear of two characters in contact.
---

# Hair and Clothing

Long hair and skirts swing with `SpringBoneSimulator3D`. That node alone is not enough when characters touch: its collision shapes test the end of each bone only, and they follow bones of the same skeleton. A hand slips through between two bones, and a raised thigh comes out between two skirt panels.

`SoftChains3D` keeps the spring node for the swing and does the collisions itself. Copy `../assets/soft_chains_3d.gd`, `../assets/ik_limb_3d.gd` and `../assets/body_surface_3d.gd`. The bodies need humanoid bone names. Hair and clothing bones can have any name.

```gdscript
var soft_a: SoftChains3D
var soft_b: SoftChains3D

func setup_soft(a: Skeleton3D, b: Skeleton3D) -> void: # About 0.2 s per character: do it on load.
    soft_a = SoftChains3D.attach(a) # Finds bones named hair, braid, skirt, coat, cape...
    soft_b = SoftChains3D.attach(b)

func on_hold_begins(a: Skeleton3D, b: Skeleton3D) -> void: # Works with every contact module.
    soft_a.avoid(b)
    soft_b.avoid(a)

func on_hold_finished(a: Skeleton3D, b: Skeleton3D) -> void:
    soft_a.stop_avoiding(b)
    soft_b.stop_avoiding(a)
```

Bones with other names:

```gdscript
func setup_custom(skeleton: Skeleton3D) -> SoftChains3D:
    var soft := SoftChains3D.new()
    skeleton.add_child(soft)
    soft.add_strands(["Ponytail_01", "SideLock_L_01"]) # First bone of each chain.
    soft.add_sheet(["Hem_F_01", "Hem_L_01", "Hem_B_01", "Hem_R_01"]) # Panels round the hips.
    return soft
```

## The model needs bones for this

Check first: `SoftChains3D.find_roots(skeleton, SoftChains3D.HAIR_WORDS)`. If the list is empty, the hair or skirt is skinned to the head or hips and can only move rigidly. No code can bend it.

- **Bones are often lost on export.** Control rigs keep hair and skirt bones apart from the body. Export them as plain chains: each hair chain under `Head`, each skirt chain under `Hips`.
- **Hair:** 4 to 10 bones per strand. A wide back of hair needs three or more strands side by side.
- **Skirt:** 8 to 12 panels round the hips, 2 to 3 bones each. With fewer panels a knee shows between them.
- Bones must point down the chain, one child each. A branch starts a new chain.

## What it does each frame

1. The spring node swings the bones.
2. Hair turns to hang down again when the head tilts. A skirt panel follows a leg that swings toward it, then drapes over the thigh.
3. Every bone segment is pushed out of the measured arms, legs, heads and torsos of both characters. Where the mesh joins two chains, the cloth between them is tested too.
4. Hair goes over an arm that rests on this character's back, because there is no room below it.

The node keeps itself last among the skeleton's modifiers, so it reacts to the solved IK pose. It reads the partner's pose from that skeleton's last update, so it can be one frame behind.

## Tuning

| Setting | Effect |
|---------|--------|
| `stiffness`, `drag` | Swing. Set them before adding chains, so use `new()` and the add functions instead of `attach()`. Afterwards, edit the nodes in `springs` |
| `gravity`, `cloth_gravity` | 1 hangs straight down, 0 keeps the modelled shape. Use a low value for hair in a stiff style |
| `hair_radius`, `cloth_radius` | Room round the bones. Raise for thick hair. Too much makes hair fight over narrow gaps. Set before adding chains |
| `settle_time` | Longer glides more softly on and off an arm |
| `short_length` | Shorter strands bend at most 45 degrees, so bangs do not stand up |

Call `reset()` after a teleport or a cut.

## Limits

- An arm pressed against the head or neck covers the roots of the hair there. Those strands still clip.
- Thighs raised high can still show slightly at the waist crease, where the panel starts inside the leg.
- It moves bones, not cloth. For real cloth, such as a wide skirt, a gown or a cape, and for skin that gives way, use the PPF Cloth plugin (skill `godot-soft-body-cloth`), `SoftBody3D` (skill `godot-jolt-physics`) or a baked simulation.
- Cost is a few milliseconds per character in the editor build, more with many chains. Turn `active` off, or skip `avoid()`, for characters far from the camera.
- It does not handle hair or clothing touching the floor, walls or the partner's own hair.
