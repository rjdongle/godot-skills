---
name: ik-and-soft-bodies
description: IK arms that press, grip and lift soft bodies, and cloth pinned to a skeleton.
---

# IK and Soft Bodies

IK moves bones. Bones have no collision, so a hand passes through a cushion until a physics body follows it. The order is:

1. Set the IK target.
2. The skeleton solves the pose.
3. A collider moves to the solved hand.
4. Jolt dents the soft body around the collider.

Copy `../assets/soft_touch_3d.gd` and `../assets/soft_grip_3d.gd` from this skill, and `ik_limb_3d.gd` from the skill `godot-inverse-kinematics`. For any other rig or limb, build the arm with `IKLimb3D.create()` as described there.

## Press a hand into a cushion

```gdscript
var touch: SoftTouch3D

func setup_press(skeleton: Skeleton3D, cushion: SoftBody3D) -> void:
    # Solve on physics ticks, so the collider moves evenly at any frame rate.
    skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
    var arm := IKLimb3D.arm_of(skeleton, "Right")
    arm.influence = 1.0
    touch = SoftTouch3D.create(arm)
    touch.touched.connect(func(_soft: SoftBody3D) -> void: print("contact"))
    touch.press(cushion, Vector3.DOWN, 0.05, Vector3.BACK) # 5 cm deep, fingers forward.
```

The hand travels at `touch.speed` (0.8 m/s), slow enough not to pass through. Raise it only along with `palm_radius` or the tick rate.

**Do not aim the hand at a ray hit on the dented surface.** The dent moves away from the hand, the target follows, and the hand goes straight through. `press()` measures the shape once and then follows the body's middle.

## Grip and lift

Do not lift by squeezing. In tests, friction between two pressing hands and a soft ball held only by luck. Press for the look, then pin the points under each palm:

```gdscript
func lift_with_both_hands(soft: SoftBody3D, left: SoftTouch3D, right: SoftTouch3D, middle: Vector3) -> void:
    left.press(soft, Vector3.LEFT, 0.05, Vector3.BACK) # Character faces +Z.
    right.press(soft, Vector3.RIGHT, 0.05, Vector3.BACK)
    await get_tree().create_timer(1.0).timeout
    var grips: Array[SoftGrip3D] = []
    for touch: SoftTouch3D in [left, right]:
        var grip := SoftGrip3D.new()
        add_child(grip)
        if grip.grab(soft, touch.palm_body, touch.palm_radius + 0.04) == 0:
            push_warning("The hand is not close enough to grip")
        grips.append(grip)
    for i in 60:
        middle.y += 0.004
        left.hold_center = middle # Both hands follow one moving point.
        right.hold_center = middle
        await get_tree().physics_frame
```

`middle` starts as the soft body's current middle. Let go with `grip.release()`, and `touch.stop()` for each hand. The body keeps the speed it was carried at. For a harder throw, pass extra speed: `grip.release(Vector3(0, 2, 4))`.

`SoftGrip3D` also works alone, for example to pick up a cloth by a corner. `grab()` takes any `Node3D` as the hand.

## Why not plain pins

`set_point_pinned(i, true, path)` attaches a point to a node and is fine for a cape. For hands it has two traps:

- A point that is moving when pinned keeps that speed and drifts away unless something moves it every tick.
- Attachments are updated on drawn frames, not on physics ticks, and never in a headless run.

## A cape or skirt on the skeleton

```gdscript
func attach_cape(skeleton: Skeleton3D, cape: SoftBody3D, body: CharacterBody3D) -> void:
    var neck := BoneAttachment3D.new()
    neck.bone_name = "Neck"
    skeleton.add_child(neck)
    # Read this first: add_child() replaces the plane with an ArrayMesh.
    var columns: int = (cape.mesh as PlaneMesh).subdivide_width + 2
    add_child(cape) # Not under the bone: the pins carry it.
    cape.add_collision_exception_with(body) # The big capsule would push it off the back.
    for i in columns: # At once, while no point is moving yet.
        cape.set_point_pinned(i, true, cape.get_path_to(neck))
```

Turn the cape with `rotation_degrees.x = -90` first, so the pinned edge is on top. Give the back, hips and legs their own capsules, as below, or the cape goes through them. If hair and skirt already have bones, `SoftChains3D` in `godot-inverse-kinematics` is cheaper and clips less.

## Colliders on other bones

```gdscript
func add_bone_collider(skeleton: Skeleton3D, bone: String, radius: float, layer: int) -> AnimatableBody3D:
    var attachment := BoneAttachment3D.new()
    attachment.bone_name = bone
    skeleton.add_child(attachment)
    var body := AnimatableBody3D.new()
    body.sync_to_physics = false # On, the body stays where it started.
    body.collision_layer = layer
    body.collision_mask = 0
    var collider := CollisionShape3D.new()
    collider.shape = SphereShape3D.new()
    collider.shape.radius = radius
    body.add_child(collider)
    attachment.add_child(body)
    return body
```

Use a layer of its own and add it to the soft body's mask, so that these colliders do not push props around.

## Limits

- The hand is not pushed back. It goes as deep as you ask. Keep the depth under a quarter of the body's width.
- Two characters touching each other's flesh is not soft body work. Use the contact modules in `godot-inverse-kinematics`.
- Fingers are thinner than the point spacing, so only the palm dents. Curl the fingers with `finger_curl_3d.gd` for the look.
