---
name: character-contact
description: How two-character contact works in Godot IK, with hug, skin placement and multiplayer recipes.
---

# Character Contact

Two characters touching is the hardest common IK case: two skeletons must agree on one point. Read this for handshakes, high-fives, a hand on a shoulder and hugs.

## Quick start (3D)

Copy `../assets/ik_limb_3d.gd`, `../assets/character_contact_3d.gd` and, for closed hands, `../assets/finger_curl_3d.gd` into the project. Requirements: humanoid bone names (set a BoneMap with `SkeletonProfileHumanoid` in the import settings) and a model that faces +Z.

```gdscript
# Handshake. skeleton_a and skeleton_b are the two characters' Skeleton3D nodes.
var contact := CharacterContact3D.new()

func shake_hands() -> void:
    add_child(contact)
    contact.add_palm_meet(
            IKLimb3D.create_arm(skeleton_a, "Right"),
            IKLimb3D.create_arm(skeleton_b, "Right"),
            CharacterContact3D.Meet.HANDSHAKE) # or HIGH_FIVE
    contact.broken.connect(func() -> void: print("someone walked away"))
    if contact.required_stretch() > 0.95:
        return # Too far apart: walk the characters closer first.
    contact.begin(0.35)
    await contact.reached
    await get_tree().create_timer(1.5).timeout
    contact.end()
```

```gdscript
# Hand on shoulder. Point, normal and fingers are in the touched skeleton's rest space.
var bone := skeleton_b.find_bone("LeftUpperArm")
var skin_point := skeleton_b.get_bone_global_rest(bone).origin + Vector3(0, 0.05, 0)
contact.add_touch(IKLimb3D.create_arm(skeleton_a, "Right"), skeleton_b, "LeftShoulder",
        skin_point, Vector3.UP, Vector3.FORWARD)
```

```gdscript
# Hug. Fits both bodies by reading their meshes. Also copy hug_3d.gd and body_surface_3d.gd.
func hug(character_b: Node3D, hair: Array[MeshInstance3D]) -> void:
    var pair := Hug3D.new(skeleton_a, skeleton_b, hair) # About 0.2 s: do it on load and keep it.
    character_b.global_position = pair.partner_transform().origin
    character_b.global_rotation = pair.partner_transform().basis.get_euler()
    var hug_contact := pair.prepare(self)
    hug_contact.begin(0.6)
```

Create each limb **once per character** and reuse it. Every call adds modifier nodes.

### Rules that make contact work

If you write your own system, keep these.

1. **Never aim A's hand at B's hand while B's aims at A's.** Each skeleton solves separately, so both chase a stale pose. In testing the hands stayed 11 cm apart. Aim both at one shared anchor that neither owns.
2. **Compute the anchor from animated poses, late in the frame.** A node with `process_priority = 1000` runs after animation, and modifiers run deferred after it. Both characters then solve from the same data.
3. **Aim the palm, not the wrist.** The IK end bone is the wrist. Offset the target by the palm.
4. **Match rotation separately.** `TwoBoneIK3D` positions the hand but does not orient it to the target.
5. **Check reach first and let go on overstretch.** Out of reach, the arm goes straight and stops short with no error.
6. **Full contact needs `influence = 1.0`.** Lower values blend bone rotations, so the hand is off the target.

## Quick start (2D)

Copy `../assets/character_contact_2d.gd`.

```gdscript
var contact := CharacterContact2D.new()
add_child(contact)
# Skeleton, upper arm, lower arm, hand (all Bone2D), wrist-to-palm distance, flip elbow.
contact.add_arm(skeleton_a, upper_a, lower_a, hand_a, 12.0, true)
contact.add_arm(skeleton_b, upper_b, lower_b, hand_b, 12.0, true)
contact.meet_halfway(Vector2(0, 25)) # Or contact.touch(torso_b, Vector2(0, -66))
contact.begin()
```

Set `flip` so the IK elbow bends the same way as the animation. Mirrored characters (`scale.x = -1`) work and use the same `flip` value.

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

A hug depends on body shape more than any other contact, so `Hug3D` measures both meshes instead of using fixed offsets. Copy `../assets/hug_3d.gd` and `../assets/body_surface_3d.gd` as well.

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
