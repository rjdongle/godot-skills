---
name: wrestling
description: Tie-ups, body locks, takedowns and pins between two characters with Godot IK.
---

# Wrestling: Clinch, Takedown, Pin

Read [character-contact.md](character-contact.md) first for the rules all contacts share. Copy `../assets/wrestling_hold_3d.gd`, `../assets/character_contact_3d.gd`, `../assets/ik_limb_3d.gd` and `../assets/body_surface_3d.gd`. Humanoid bone names, both models facing +Z.

```gdscript
var bout: WrestlingHold3D

func lock_up(a: Skeleton3D, a_root: Node3D, b: Skeleton3D, b_root: Node3D) -> void:
    bout = WrestlingHold3D.new()
    add_child(bout)
    bout.setup(a, a_root, b, b_root) # A attacks. Reads both meshes (0.4 to 1.2 s): do it on load.
    bout.begin(0.4) # Both step into the tie-up.

func single_leg() -> void:
    await bout.go_to(WrestlingHold3D.Stage.SHOT, 0.3)
    await bout.go_to(WrestlingHold3D.Stage.PIN, 0.7)

func sprawl_out() -> void:
    bout.go_to(WrestlingHold3D.Stage.TIE_UP, 0.4) # Works in the middle of a shot too.
```

| Stage | A | B |
|-------|---|---|
| `TIE_UP` | Hand behind the neck, other hand on the partner's arm | The same |
| `BODY_LOCK` | Both arms round the waist | Arms over A's shoulders, or round the ribs when A is much taller |
| `SHOT` | Down low with the head outside, both hands locked behind the near leg | Bent over A's back |
| `PIN` | Chest across chest, holding the far arm and far leg | On the back, knees bent |

Every stage is a set of parts in one contact. `go_to()` fades one set out while the next fades in, so hands travel from grip to grip and the bodies move with them. Feet are IK goals too: the hips can sink without the feet leaving the mat.

## What the game must add

1. **One state machine for both.** Position (tie-up, shot, pin), who attacks, and a timer. Send only that over the network. Each client poses both bodies from it.
2. **Animation for effort.** The holds are poses. Add small additive clips for breathing, pushing and hand fighting. The contact follows them, because it reads animated poses.
3. **Root motion off, collision off** between the two, while `bout` runs. It places both character nodes itself, on level ground at the middle point between them.
4. **Impact.** A straight blend from `SHOT` to `PIN` tips B over like a plank. For a heavier fall, use a short duration (0.4 to 0.5), shake the camera on `stage_reached`, and play a landing clip on B's spine and head.
5. **Getting up.** `end()` leaves both where they are, still lying down, and returns the limbs to animation. At that moment stand the character nodes upright and start get-up clips whose first frame is lying on the back (B) and on the front (A).

## Adding a hold

Copy the shape of `_body_lock()`: place both bodies, crouch, plant feet, then add hands with `add_skin_touch()` or `add_grip()`. Add its name to `Stage`, one empty array to `_parts`, and a `_fit_stage()` call. Hands that grip an arm go after the hand that moves that arm.

Ragdolls are the better tool once nobody controls the fall. Blend to `PhysicalBoneSimulator3D` after `end()`, never during a hold.
