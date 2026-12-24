---
name: character-contact
description: How two-character contact works in Godot IK, with hug, skin placement and multiplayer recipes.
---

# Character Contact

## Frame order

1. `AnimationPlayer` / `AnimationTree` write the animated pose.
2. `CharacterContact3D._process()` runs (`process_priority = 1000`). `get_bone_global_pose()` returns the animated pose for **both** characters here.
3. Each `Skeleton3D` runs its modifiers, deferred, in child order.
4. `skeleton_updated` fires with the final pose.

Measured with a swaying partner, one hand following the other character's shoulder:

| Method | Error |
|--------|-------|
| `BoneAttachment3D` on the partner, touched character solved **after** the toucher | one frame behind |
| Same, touched character solved **first** (earlier in the tree or lower `process_priority`) | none |
| Late node reading animated poses | none, in either order |

An attachment is fine when only one side touches. When both touch each other, no order is right for both, so use the late node.

The late node sees the pose before modifiers. If a character's **torso** is moved by a modifier (look-at on the spine, for example), its shoulder ends up somewhere else. Move the torso with animation or `add_posture()` during contact, and leave the spine out of look-at.

## Palm frame

`IKLimb3D.palm` is a frame in hand-bone space: +Y along the fingers, +Z out of the palm. `create_arm()` derives it from the finger bones. Two palms touch when their origins match and their +Z axes are opposite. Raise `palm_thickness` (default 1.5 cm) if hands intersect.

For a rig without finger bones, or one with odd hands, set it yourself:

```gdscript
limb.palm = Transform3D(CharacterContact3D.palm_basis(fingers_local, palm_normal_local), palm_center_local)
```

## Hug

A hug depends on body shape more than any other contact, so `Hug3D` measures both meshes instead of using fixed offsets. Copy `assets/hug_3d.gd` and `assets/body_surface_3d.gd` as well.

```gdscript
var hug: Hug3D # Build once per pair and keep it: it reads both meshes (about 0.2 s).

func setup_hug(a: Skeleton3D, b: Skeleton3D, hair: Array[MeshInstance3D]) -> void:
    hug = Hug3D.new(a, b, hair) # Hair may overlap. Everything else keeps its distance.

func start_hug(b_character: Node3D) -> CharacterContact3D:
    # Walk b here first in a real game. a stays where it is.
    b_character.global_position = hug.partner_transform().origin
    b_character.global_rotation = hug.partner_transform().basis.get_euler()
    var contact := hug.prepare(self)
    contact.begin(0.6)
    return contact
```

Call `contact.end()`, wait for `finished`, then `queue_free()` it. The `Hug3D` object can prepare the next one.

What it works out:

1. **Distance.** Compares the front of both bodies cell by cell, in the leaned pose, and stands them where the clothes just meet. This assumes that each `Skeleton3D` sits at its character's origin.
2. **Heads.** Shifts the pair sideways, leans each body to its own right and turns the faces apart so the heads pass each other.
3. **Arms.** The taller character's arms go over, the shorter one's go under.
4. **Hands.** Tries spots across the partner's back and several elbow directions, and keeps the one that wraps farthest without passing through the torso or the other arms.

Tune `sidestep`, `lean`, `side_lean`, `head_tilt`, `head_turn`, `squeeze` and `arm_radius`, then call `measure()` before `prepare()`.

Checked on a detailed character mesh with a same-size partner and one 12% larger: palms stayed on the clothes, torsos overlapped by at most 9 mm at isolated points, and forearms dipped into the partner by at most 4 mm. Loose hair and flowing cloth still need their own collision (`SpringBoneSimulator3D`).

## Leaning during contact

Use `contact.add_posture(skeleton, "Spine", rotation)` to lean a body while the contact lasts. It edits the pose before the goals are computed, so hands reach for where the bodies really are. A modifier that moves the torso would run too late.

## Where is the skin?

IK knows bones, not meshes. `BodySurface3D` reads the skinned mesh at rest and answers "where is the surface from here?":

```gdscript
func touch_upper_back(contact: CharacterContact3D, limb: IKLimb3D, body: Skeleton3D) -> void:
    var surface := BodySurface3D.create(body) # Once per model. Torso bones by default.
    var chest := body.get_bone_global_rest(body.find_bone("UpperChest")).origin
    # A ray from behind (-Z) toward the body.
    var spot := surface.project_palm(Vector3(0.05, chest.y, -1.0), Vector3.BACK)
    if not spot.is_empty():
        contact.add_touch(limb, body, "UpperChest", spot.position, spot.normal, Vector3(-1, 0.3, 0))
```

It keeps only triangles that follow the chosen bones, so long hair or an arm in front does not stop the ray. Do this once and keep the result. Repeating it every frame is slow and makes the hand slide.

Different heights need no extra work: goals are computed in world space from both bodies. Only uniform skeleton scale is supported.

## Making it read well

- Start from a rough animation (arm half raised) and let IK do the last part. IK from a hanging arm looks robotic.
- Turn heads toward each other with `LookAtModifier3D` on `Head` only.
- Close the hands with `FingerCurl3D`, tweening `curl` from the `reached` signal.
- For a high-five, use a short `begin(0.12)`, play the sound on `reached`, then call `end()` at once.
- Lock player movement during contact, or connect `broken` and let them walk away.
- Ask the partner's state machine before starting. A contact is one shared state for two characters.

## Multiplayer

Do not send bone poses. Send the contact type, the two character ids and a start time. Each client runs the contact locally on its own copies. Results stay close because each client computes both hands from the same shared anchor.

## Do not

- Drive the partner's skeleton with `BoneAttachment3D.override_pose`. The engine docs warn that it misbehaves with modifiers.
- Reparent one character to the other to keep hands together.
- Join hands with physics joints for posed contact. Keep those for ragdolls.
