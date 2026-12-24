---
name: legs-and-creatures
description: Foot placement on uneven ground and procedural walking for any number of legs in Godot 4.6+.
---

# Legs and Creatures

## Feet on uneven ground

Copy `../assets/foot_planter_3d.gd` and `../assets/ik_limb_3d.gd`. Works with any walk cycle and any number of legs.

```gdscript
func plant_feet(skeleton: Skeleton3D, character: CharacterBody3D) -> void:
    var planter := FootPlanter3D.new()
    planter.hips_bone = "Hips"
    planter.exclude = [character.get_rid()] # Do not stand on yourself.
    skeleton.add_child(planter)
    for side: String in ["Left", "Right"]:
        planter.add_leg(IKLimb3D.create(skeleton,
                side + "UpperLeg", side + "LowerLeg", side + "Foot", Vector3.BACK))
```

How it works, in case you write your own:

1. Read each **animated** foot inside a modifier placed above the leg IK.
2. Cast a ray down through the foot. The ground's height relative to the character's origin is the foot's offset.
3. Add the offset to the animated height, so a lifted foot stays lifted.
4. Lower the hips by the lowest offset. Skip this and the downhill leg cannot reach.
5. Tilt the foot to the ground normal, then let the leg IK run.

Set `grounded = false` while jumping. On stairs, use a ramp collider for the character's movement and real steps on a separate physics layer for `ground_mask`.

Raycasts here run outside the physics step. Do not combine this with the `physics/3d/run_on_separate_thread` project setting.

## Walking without animation

Copy `../assets/procedural_legs_3d.gd`. It moves IK targets only, so any solver works.

```gdscript
func build_spider(body: Node3D, skeleton: Skeleton3D) -> void:
    var gait := ProceduralLegs3D.new()
    gait.body = body
    add_child(gait)
    for i in 6:
        var leg := IKLimb3D.create(skeleton, "Hip%d" % i, "Knee%d" % i, "Tip%d" % i, Vector3.UP)
        leg.match_rotation = false # The leg ends in a point.
        leg.pole.position += Vector3.UP * 2.0 # Knees up.
        leg.influence = 1.0
        # Legs 0, 3, 4 step together, then 1, 2, 5: alternating tripods.
        gait.add_leg(leg.target, 0 if i in [0, 3, 4] else 1)
```

This assumes even numbers on one side and odd on the other, front to back. Start it after the body is standing on the ground and one physics frame has passed.

| Creature | Groups |
|----------|--------|
| Biped | Left 0, right 1 |
| Quadruped, trot | Diagonal pairs: front-left + back-right 0, the others 1 |
| Quadruped, walk | One group per leg |
| Six legs | Alternating tripods |
| Eight legs | Alternate along each side, opposite across the body |

Fast bodies need a shorter `step_time`, long legs a longer `step_distance`. Make the body ride the terrain with `body.global_position.y = lerpf(body.global_position.y, ride_height + gait.average_foot_height(), 0.1)`.

Legs with three or more segments: use `CCDIK3D` or `FABRIK3D` and pass its target node to `add_leg()`.
