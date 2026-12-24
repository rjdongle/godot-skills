---
name: sparring
description: Forearm blocks, wrist grabs, parries and counters between two characters with Godot IK.
---

# Sparring: Blocks and Grabs

Read [character-contact.md](character-contact.md) first for the rules all contacts share. Copy `../assets/ik_limb_3d.gd` and `../assets/character_contact_3d.gd`.

A block differs from every other contact: the **forearm** has to land on the strike, not the hand. `add_block()` works out the elbow so that a chosen point of the forearm sits on the striking limb, square to both, with the skin of each just touching.

## Block, then grab

```gdscript
var guard: CharacterContact3D
var block: CharacterContact3D.Part
var grab: CharacterContact3D.Part

func setup_guard(defender: Skeleton3D, attacker: Skeleton3D) -> void:
    guard = CharacterContact3D.new()
    add_child(guard)
    # The strike comes from animation. A limb with influence 0 is only read, never moved.
    var strike := IKLimb3D.arm_of(attacker, "Right")
    block = guard.add_block(IKLimb3D.arm_of(defender, "Left"), strike)
    grab = guard.add_grip(IKLimb3D.arm_of(defender, "Right"), strike, 1.8)
    grab.amount = 0.0

func defend() -> void:
    guard.begin(0.08) # Blocks are fast. Start it when the strike's wind-up ends.

func counter() -> void:
    guard.fade(block, 0.0, 0.2)
    await guard.fade(grab, 1.0, 0.15).finished
```

`add_block(limb, strike, at, along, guard, radius)`:

| Argument | Meaning |
|----------|---------|
| `at` | Where on the blocking limb. 1 is the elbow, 2 the wrist. Default 1.7 |
| `along` | Where on the strike, same scale. Default 1.6 |
| `guard` | Where the blocking hand points, in the blocker's space. Default: up and inward |
| `radius` | Both limb thicknesses added, in metres. 0 uses each limb's own `radii`, a guess until you call `BodySurface3D.measure_limbs([limb, ...])` once per character |

Useful `guard` values: `Vector3.UP` against a hook, `Vector3(-1, 0.2, 0)` for a left arm raised against an overhead strike, `Vector3.DOWN` against a kick or a body shot. For a shin block, pass legs from `IKLimb3D.leg_of()`.

## Things to get right

1. **A block meets the strike. It does not stop it.** The attacker's animation keeps going, and the guard follows it. On `reached`, pause the attacker's animation for 2 to 4 frames, then blend to a recoil.
2. **Decide the outcome in game code first.** Hitboxes and timing windows say whether the block works. IK only makes it look right. Never read IK bones to decide a hit.
3. **Check `required_stretch()` at the moment of impact, not at the wind-up.** A strike still far away gives a straight, floating arm.
4. **Close the hand.** Put `FingerCurl3D` on the grabbing side and tween `curl` with the grip.

## Holding a limb that IK also moves

When the attacker's fist is itself IK-driven (aimed at a head, or pulled after a grab), read it with `IKLimb3D.joints()`. It predicts this frame's solved shoulder, elbow and wrist. `add_grip()` and `add_block()` already do.

To pull a held arm around, move the **held** arm with a goal, and let the grip follow. Add the held arm first:

```gdscript
func pull_wrist(hold: CharacterContact3D, holder: IKLimb3D, held: IKLimb3D, where: Node3D) -> void:
    hold.add_goal(held, func() -> Transform3D: return where.global_transform)
    hold.add_grip(holder, held, 1.8)
```

If the strike lives in a different `CharacterContact3D`, give that node a lower `process_priority` (for example 900) so that its goal is set first.
