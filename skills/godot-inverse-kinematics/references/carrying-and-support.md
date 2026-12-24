---
name: carrying-and-support
description: Walking support, piggyback and carrying someone in both arms with Godot IK.
---

# Carrying and Supporting Someone

Read [character-contact.md](character-contact.md) first for the rules all contacts share. Copy `../assets/carry_hold_3d.gd`, `../assets/character_contact_3d.gd`, `../assets/ik_limb_3d.gd` and `../assets/body_surface_3d.gd`. Humanoid bone names, both models facing +Z.

```gdscript
var carry: CarryHold3D

func pick_up(carrier: Skeleton3D, carried: Skeleton3D, carried_body: CharacterBody3D) -> bool:
    carry = CarryHold3D.new()
    add_child(carry)
    carry.setup(CarryHold3D.Style.PIGGYBACK, carrier, carried, carried_body)
    if carry.required_stretch() > 1.0:
        carry.queue_free() # These two bodies do not fit this hold.
        return false
    carried_body.set_physics_process(false) # The carrier moves both now.
    carried_body.collision_layer = 0
    carried_body.collision_mask = 0
    carry.begin(0.8)
    return true

func put_down() -> void:
    carry.end(0.6)
    await carry.finished
    carry.queue_free() # Then restore physics and collision on the carried character.
```

| Style | What holds what | The carried character's legs |
|-------|-----------------|------------------------------|
| `SUPPORT` | Arm over the carrier's shoulders, held at the wrist. Carrier's other arm round the back | Animated: play a limp in step with the carrier |
| `PIGGYBACK` | Thighs held from outside, arms over the shoulders onto the chest | Bent round the carrier's sides |
| `CRADLE` | One arm under the back, one under the knees. Near arm round the neck | Bent over the arm |

## How it stays together

1. **The carried character is moved, not reparented.** `add_ride()` follows the carrier's animated chest every frame, so breathing and steps carry over without lag. Its own parent, scripts and save data stay as they are.
2. **Bodies are fitted from the meshes.** Distance and seat height come from `BodySurface3D`, so sizes can differ. When a body is too wide to reach round, `CRADLE` holds the near leg only and `PIGGYBACK` sits higher.
3. **Hands go last.** The carrier leans first, then the carried body is placed, then all hands are solved.

On `end()`, the carried character returns to where it stood relative to the carrier when the hold began. To put it down elsewhere, set `return_riders = false`, call `end()`, then move it with your own code.

## Things to get right

- **Lifting is the hard part.** `begin()` blends straight into the hold. For a believable lift, play a crouch-and-reach clip on the carrier, begin the hold at the bottom, and let the stand-up animation raise both.
- **Weight.** Slow the carrier's walk (0.7 to 0.85), lower its hips a few centimetres with `add_posture(skeleton, "Hips", Quaternion.IDENTITY, Vector3(0, -0.04, 0))`, and keep the feet down with `foot_planter_3d.gd`.
- **Limp or awake.** For someone unconscious, drop the hands that hold on: set `amount = 0.0` on their parts, add a head roll with `add_posture()`, and use a limp clip.
- **Collision.** Give the carrier a wider shape while carrying, or doors will clip the carried character.
- **Thick clothes or a big size difference** leave some overlap between arms and thighs. Set `squeeze` below zero (before `setup()`) to add room.
- **Skirts, coats and long hair** are not limbs or torso to the fitting. Give them cloth, spring bones or their own skinning, or raised thighs and arms will pass through.
- **Setup takes 0.1 to 0.4 s** because it reads the meshes. Do it before the scene needs it.
