---
name: touching-characters
description: Two soft, clothed characters that press against each other, from a hug to a throw, with the PPF Cloth plugin.
---

# Characters That Touch

The plugin moves no bones. Animation or IK poses the bodies, and the skin and clothes give way between them. For the poses, see the contact modules of the `godot-inverse-kinematics` skill (hug, sparring, carrying, wrestling).

## Set up a pair

Copy `../assets/soft_fighter_3d.gd`. It finds the plugin through `ClassDB`, so it also compiles without it.

```gdscript
var red: SoftFighter3D
var blue: SoftFighter3D

func dress_both(red_body: MeshInstance3D, red_skirt: MeshInstance3D, red_top: MeshInstance3D,
        blue_body: MeshInstance3D, blue_coat: MeshInstance3D) -> void:
    red = SoftFighter3D.dress(red_body, [red_skirt], [red_top]) # Hanging, then tight.
    blue = SoftFighter3D.dress(blue_body, [blue_coat])
    SoftFighter3D.pair(red, blue) # On load. Later it would make the clothes jump.

func on_new_round() -> void:
    red.reset()
    blue.reset()
```

By hand, the same rules are:

1. Each soft body lists the other character's body.
2. Each loose garment lists its own body, the clothes underneath it, and the other's body.
3. Garment against garment: **one side only**. That one gives way. In a test, two skirts that listed each other tangled into a ball and doubled the solver time.

Pairing costs a little even while the two are apart. In a test it was 4.9 ms instead of 3.5 ms on four cores.

## Aim hands into the skin

Skin and cloth keep a small distance. Aim the palm about **1 cm below the surface** of soft skin. Aimed exactly at it, hands hovered up to 6 mm above. Hang the IK target on the other character's skeleton with a `BoneAttachment3D`, so that the hand goes along with the body.

Arms, hands, feet and heads are nearly all bone and hardly give way. Lead them around each other. Torsos and thighs can overlap by 2 to 3 cm in the pose, and the flesh takes that up.

## Takedowns, throws and floor contact

Tested with `WrestlingHold3D` on a simple figure in skirts:

| Stage | Result |
|-------|--------|
| Tie-up, body lock | Clothes stayed clean |
| Leg shot, and the fall into the pin | The cloth was torn and tangled for a moment, because the poses pass up to 11 cm through each other |
| Pin | Stayed tangled for good, unless the cloth was held close |

So hold the clothes close before the fall and let them go afterwards:

```gdscript
func hold_clothes(fighter: SoftFighter3D, close: bool) -> void:
    var tween := create_tween()
    if close:
        tween.tween_method(fighter.hold_close, 0.4, 0.08, 0.2)
    else:
        tween.tween_method(fighter.hold_close, 0.08, 0.4, 0.5)
        tween.tween_callback(fighter.hold_close.bind(0.0)) # 0 is no limit.
```

- The garment must be weighted to the legs as well as the hips. It is kept near its animated shape, and a skirt weighted to the hips alone let the thighs through.
- Holding close repairs the cloth after the fall. It does not prevent the bad moment in between. Keep the bodies further apart on the way, or hide it with the camera.
- Use tight clothes (`PIN_ALL`) where you can. They cannot tangle.
- After a cut or in the dark, `reset()` cleans up at once.
- The floor is not a collider. To keep a coat above it, add a floor `MeshInstance3D` to `colliders`. A flat plane with few triangles is enough.

## Limits

- **Cloth cannot be gripped.** A hand that pulls a collar or a belt does not drag it. Pose the garment with bones instead.
- A pinned edge such as a waistband does not give way to the other character. In a hug it sank in by 8 mm.
- A hard kick can knot a cape that hangs over a skirt.
- Two nodes that list each other see one another one frame late.
- Skin that is pressed by cloth dents one frame later.
