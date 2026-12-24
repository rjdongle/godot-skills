class_name IKLimb3D
extends RefCounted
## Any two-segment limb (arm, leg, wing, insect leg) solved by TwoBoneIK3D, with the end
## bone oriented by CopyTransformModifier3D. Use create() for any rig. create_arm() is a
## shortcut for rigs with SkeletonProfileHumanoid bone names. Tested with Godot 4.8.
##
## Palm frame convention: +Y points along the fingers, +Z points out of the palm.

var skeleton: Skeleton3D
var root_bone: int
var middle_bone: int
var end_bone: int
var ik: TwoBoneIK3D
var orient: CopyTransformModifier3D
var target: Node3D ## Where the END BONE (wrist) goes. Prefer set_palm_goal().
var pole: Node3D ## The elbow or knee bends toward this node.
var palm := Transform3D.IDENTITY ## Palm frame in end-bone space.
## Thickness of the limb in skeleton units, a quarter and three quarters along each segment.
## A guess from the length until BodySurface3D.measure_limbs() reads the real mesh.
var radii: PackedFloat32Array = []
var measured := false
var influence := 0.0: set = set_influence
## Turn off for limbs that end in a point, such as insect legs.
var match_rotation := true: set = set_match_rotation


## [param bend_hint] is the direction the elbow/knee points at rest, in skeleton
## space. It is only used when the rest pose is perfectly straight.
static func create(skel: Skeleton3D, root_name: String, middle_name: String,
		end_name: String, bend_hint: Vector3) -> IKLimb3D:
	var limb := IKLimb3D.new()
	limb.skeleton = skel
	limb.root_bone = skel.find_bone(root_name)
	limb.middle_bone = skel.find_bone(middle_name)
	limb.end_bone = skel.find_bone(end_name)
	if limb.root_bone < 0 or limb.middle_bone < 0 or limb.end_bone < 0:
		push_error("IKLimb3D: missing bone among %s, %s, %s" % [root_name, middle_name, end_name])
		return null
	if not _is_ancestor(skel, limb.root_bone, limb.middle_bone) \
			or not _is_ancestor(skel, limb.middle_bone, limb.end_bone):
		push_error("IKLimb3D: %s > %s > %s is not one parent chain. Export a game rig, not a control rig."
				% [root_name, middle_name, end_name])
		return null

	var a := skel.get_bone_global_rest(limb.root_bone).origin
	var b := skel.get_bone_global_rest(limb.middle_bone).origin
	var c := skel.get_bone_global_rest(limb.end_bone).origin
	var axis := (c - a).normalized()
	var bend := (b - a) - axis * (b - a).dot(axis)
	if bend.length() < 0.02 * a.distance_to(c):
		bend = bend_hint - axis * bend_hint.dot(axis)
	bend = bend.normalized()

	limb.target = Node3D.new()
	limb.target.name = end_name + "IKTarget"
	limb.pole = Node3D.new()
	limb.pole.name = end_name + "IKPole"
	skel.add_child(limb.target)
	skel.add_child(limb.pole)
	limb.target.transform = skel.get_bone_global_rest(limb.end_bone)
	limb.pole.position = b + bend * a.distance_to(c)

	limb.ik = TwoBoneIK3D.new()
	limb.ik.name = end_name + "IK"
	skel.add_child(limb.ik)
	limb.ik.setting_count = 1
	limb.ik.set_root_bone_name(0, root_name)
	limb.ik.set_middle_bone_name(0, middle_name)
	limb.ik.set_end_bone_name(0, end_name)
	limb.ik.set_target_node(0, limb.ik.get_path_to(limb.target))
	limb.ik.set_pole_node(0, limb.ik.get_path_to(limb.pole)) # Required: no pole, no solve.
	# The pole direction is in the MIDDLE bone's local space. Deriving it from the
	# rest pose avoids guessing an axis, which would twist the forearm.
	limb.ik.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_CUSTOM)
	limb.ik.set_pole_direction_vector(0,
			skel.get_bone_global_rest(limb.middle_bone).basis.inverse() * bend)

	# TwoBoneIK3D places the end bone but never rotates it to match the target.
	limb.orient = CopyTransformModifier3D.new()
	limb.orient.name = end_name + "Orient"
	skel.add_child(limb.orient) # After the IK node: children run top to bottom.
	limb.orient.setting_count = 1
	limb.orient.set_apply_bone_name(0, end_name)
	limb.orient.set_reference_type(0, BoneConstraint3D.REFERENCE_TYPE_NODE)
	limb.orient.set_reference_node(0, limb.orient.get_path_to(limb.target))
	limb.orient.set_copy_flags(0, CopyTransformModifier3D.TRANSFORM_FLAG_ROTATION)
	limb.orient.set_axis_flags(0, CopyTransformModifier3D.AXIS_FLAG_ALL)
	limb.influence = 0.0
	for share: float in [0.09, 0.08, 0.075, 0.06]:
		limb.radii.append(share * limb.length_at_rest())
	return limb


## Arm on a humanoid-named rig, with the palm frame derived from the finger bones.
## [param side] is "Left" or "Right". The rig must face +Z (Godot's model front).
static func create_arm(skel: Skeleton3D, side: String, palm_thickness := 0.015) -> IKLimb3D:
	var limb := create(skel, side + "UpperArm", side + "LowerArm", side + "Hand", Vector3.FORWARD)
	if limb == null:
		return null
	var hand := skel.get_bone_global_rest(limb.end_bone)
	var middle := skel.find_bone(side + "MiddleProximal")
	var index := skel.find_bone(side + "IndexProximal")
	var little := skel.find_bone(side + "LittleProximal")
	var fingers: Vector3
	var across := Vector3.BACK # Rest-pose guess: thumbs forward, palms down.
	var palm_length := 0.15 * limb.length_at_rest()
	if middle >= 0:
		fingers = skel.get_bone_global_rest(middle).origin - hand.origin
		palm_length = fingers.length()
	else:
		fingers = hand.origin - skel.get_bone_global_rest(limb.middle_bone).origin
	if index >= 0 and little >= 0:
		across = skel.get_bone_global_rest(index).origin - skel.get_bone_global_rest(little).origin
	fingers = fingers.normalized()
	var normal := fingers.cross(across).normalized() * (1.0 if side == "Left" else -1.0)
	var frame := Basis(fingers.cross(normal), fingers, normal)
	var center := hand.origin + fingers * palm_length * 0.7 + normal * palm_thickness
	limb.palm = hand.affine_inverse() * Transform3D(frame, center)
	# Relaxed elbow: down, slightly back, slightly out.
	var out := 1.0 if side == "Left" else -1.0
	var shoulder := skel.get_bone_global_rest(limb.root_bone).origin
	limb.pole.position = shoulder + Vector3(0.35 * out, -1.0, -0.5) * limb.length_at_rest()
	return limb


## The skeleton's arm, created on first use and shared after that. Humanoid bone names.
## Only one contact may drive it at a time.
static func arm_of(skel: Skeleton3D, side: String) -> IKLimb3D:
	var key := "ik_arm_" + side
	if not skel.has_meta(key):
		skel.set_meta(key, create_arm(skel, side))
	return skel.get_meta(key)


## Same for a leg. Its palm frame is the foot bone itself.
static func leg_of(skel: Skeleton3D, side: String) -> IKLimb3D:
	var key := "ik_leg_" + side
	if not skel.has_meta(key):
		skel.set_meta(key, create(skel, side + "UpperLeg", side + "LowerLeg", side + "Foot", Vector3.BACK))
	return skel.get_meta(key)


func set_influence(value: float) -> void:
	influence = clampf(value, 0.0, 1.0)
	for modifier: SkeletonModifier3D in [ik, orient]:
		modifier.influence = influence
	ik.active = influence > 0.0
	orient.active = influence > 0.0 and match_rotation


func set_match_rotation(value: bool) -> void:
	match_rotation = value
	orient.active = influence > 0.0 and match_rotation


## Puts the palm (not the wrist) on a world-space palm frame.
func set_palm_goal(goal: Transform3D) -> void:
	var rotation := goal.basis.orthonormalized() * palm.basis.orthonormalized().inverse()
	target.global_transform = Transform3D(rotation, goal.origin - rotation * (palm.origin * world_scale()))


## Bone transform in world space, as animated this frame and before any modifier.
## Only valid from _process() with a late process_priority, never from a modifier signal.
static func animated_bone(skel: Skeleton3D, bone: int) -> Transform3D:
	return skel.global_transform * skel.get_bone_global_pose(bone)


func shoulder_position() -> Vector3:
	return animated_bone(skeleton, root_bone).origin


## 0..1 is reachable. Above 1 the limb is straight and falls short.
func stretch() -> float:
	return shoulder_position().distance_to(target.global_position) / (length_at_rest() * world_scale())


## Shoulder, elbow and wrist in world space as they will be after this frame's solve, so
## another character can hold this limb without waiting for the solved pose. Set the goal,
## pole and influence first. Exact at influence 0 and 1, close in between.
func joints() -> PackedVector3Array:
	var shoulder := shoulder_position()
	var elbow := animated_bone(skeleton, middle_bone).origin
	var wrist := animated_bone(skeleton, end_bone).origin
	if influence <= 0.0:
		return [shoulder, elbow, wrist]
	var size := lengths() * world_scale()
	var goal := target.global_position
	var solved_elbow := bend(shoulder, goal, size.x, size.y, pole.global_position - shoulder)
	var solved_wrist := solved_elbow + (goal - solved_elbow).normalized() * size.y
	if influence < 1.0:
		var upper := (elbow - shoulder).normalized().slerp((solved_elbow - shoulder).normalized(), influence)
		var lower := (wrist - elbow).normalized().slerp((solved_wrist - solved_elbow).normalized(), influence)
		solved_elbow = shoulder + upper * size.x
		solved_wrist = solved_elbow + lower * size.y
	return [shoulder, solved_elbow, solved_wrist]


## Where the middle joint goes for a two-segment chain from [param from] to [param to].
## [param toward] is the direction it bends in.
static func bend(from: Vector3, to: Vector3, upper: float, lower: float, toward: Vector3) -> Vector3:
	var reach := clampf(from.distance_to(to), absf(upper - lower) + 0.0001, upper + lower)
	var axis := from.direction_to(to)
	var along := (upper * upper - lower * lower + reach * reach) / (2.0 * reach)
	var side := (toward - axis * toward.dot(axis)).normalized()
	return from + axis * along + side * sqrt(maxf(upper * upper - along * along, 0.0))


## Upper and lower segment, in skeleton units.
func lengths() -> Vector2:
	var middle := skeleton.get_bone_global_rest(middle_bone).origin
	return Vector2(middle.distance_to(skeleton.get_bone_global_rest(root_bone).origin),
			middle.distance_to(skeleton.get_bone_global_rest(end_bone).origin))


## Radius in metres at [param along]: 0 is the shoulder, 1 the elbow, 2 the wrist.
func radius_at(along: float) -> float:
	var station := clampf((along - 0.25) * 2.0, 0.0, 3.0)
	var first := mini(int(station), 2)
	return lerpf(radii[first], radii[first + 1], station - first) * world_scale()


func length_at_rest() -> float:
	return lengths().x + lengths().y


func is_left() -> bool:
	return skeleton.get_bone_global_rest(end_bone).origin.x > 0.0


func free_nodes() -> void:
	for node: Node in [ik, orient, target, pole]:
		if is_instance_valid(node):
			node.queue_free()


func world_scale() -> float:
	return skeleton.global_basis.get_scale().x # Uniform scale only.


static func _is_ancestor(skel: Skeleton3D, ancestor: int, bone: int) -> bool:
	var parent := skel.get_bone_parent(bone)
	while parent >= 0:
		if parent == ancestor:
			return true
		parent = skel.get_bone_parent(parent)
	return false
