class_name CarryHold3D
extends CharacterContact3D
## One character holds up another: walking support, piggyback, or carried in both arms.
## The carrier keeps its own movement and animation. The carried character rides along.
## Requires ik_limb_3d.gd, character_contact_3d.gd and body_surface_3d.gd. Humanoid bone
## names, both models facing +Z. Godot 4.8.
##
## var carry := CarryHold3D.new()
## add_child(carry)
## carry.setup(CarryHold3D.Style.PIGGYBACK, carrier_skeleton, carried_skeleton, carried_root)
## carry.begin(0.8)

enum Style {
	SUPPORT, ## Side by side, arm over the shoulders. The carried character walks along.
	PIGGYBACK, ## On the back, arms over the shoulders, thighs held.
	CRADLE, ## Across both arms, in front of the chest.
}

@export var squeeze := 0.0 ## Metres the clothes may press together.

var carrier: Skeleton3D
var carried: Skeleton3D
var ride: Part
var _under_knees: Part
var _body_a: BodySurface3D
var _body_b: BodySurface3D
var _ratio := 1.0 # Carried size in carrier units.


## [param surfaces] can pass the BodySurface3D of [carrier, carried] when you already have them.
func setup(style: Style, carrier_skeleton: Skeleton3D, carried_skeleton: Skeleton3D,
		carried_root: Node3D, surfaces: Array[BodySurface3D] = []) -> void:
	carrier = carrier_skeleton
	carried = carried_skeleton
	if surfaces.is_empty():
		surfaces = [BodySurface3D.create(carrier), BodySurface3D.create(carried)]
	_body_a = surfaces[0]
	_body_b = surfaces[1]
	_ratio = carried.global_basis.get_scale().x / carrier.global_basis.get_scale().x
	var legs: Array[IKLimb3D] = [IKLimb3D.leg_of(carried, "Left"), IKLimb3D.leg_of(carried, "Right")]
	BodySurface3D.measure_limbs([IKLimb3D.arm_of(carrier, "Left"), IKLimb3D.arm_of(carrier, "Right")])
	BodySurface3D.measure_limbs([IKLimb3D.arm_of(carried, "Left"), IKLimb3D.arm_of(carried, "Right"),
			legs[0], legs[1]])
	match style:
		Style.SUPPORT:
			_support(carried_root)
		Style.PIGGYBACK:
			_piggyback(carried_root)
		Style.CRADLE:
			_cradle(carried_root)
	# The first placement ignores how both bodies bend. Now close or open the last gap.
	var facing := carrier.global_basis.orthonormalized()
	var away: Vector3 = { Style.SUPPORT: -facing.x, Style.PIGGYBACK: -facing.z,
			Style.CRADLE: facing.z }[style]
	var check: Array[IKLimb3D] = legs.duplicate()
	if style == Style.SUPPORT:
		check.append_array([IKLimb3D.leg_of(carrier, "Left"), IKLimb3D.leg_of(carrier, "Right")])
	elif style == Style.PIGGYBACK:
		check.clear() # The thighs are meant to press against the carrier's sides.
	settle(ride, away, _body_b, _body_a, squeeze, check)
	fit(surfaces, legs)
	if required_stretch() > 0.96:
		if style == Style.CRADLE: # A wide body: hold the near leg instead of both.
			_under_knees.held = legs[0]
		elif style == Style.PIGGYBACK: # Sit higher, closer to the carrier's hands.
			close_in({ ride: Vector3.UP }, 0.93, 0.15)
		fit(surfaces, legs)


## Carried on the carrier's right, both facing the same way.
func _support(root: Node3D) -> void:
	var apart := _body_a.extent(0.0, INF, Vector3.LEFT) \
			+ _body_b.extent(0.0, INF, Vector3.RIGHT) * _ratio - _units(squeeze)
	ride = add_ride(root, carrier, "", Transform3D(Basis.IDENTITY, Vector3(-apart, 0.0, 0.0)))
	add_posture(carried, "Spine", _roll(-6.0) * _pitch(10.0))
	add_posture(carried, "Neck", _pitch(18.0))
	add_posture(carrier, "Spine", _roll(-3.0) * _pitch(4.0))

	# Arm across the carrier's shoulders, hand hanging in front of the far one.
	var arm := IKLimb3D.arm_of(carried, "Left")
	var far := _rest(carrier, "LeftUpperArm")
	var chest := _rest(carrier, "UpperChest")
	add_skin_touch(arm, _body_a, "UpperChest", Vector3(far.x * 0.3, chest.y, 1.0),
			Vector3.FORWARD, Vector3(0.25, -1.0, 0.0), Vector3(far.x * -0.8, 0.0, 0.0)) \
			.pole = Vector3(0.6, 0.7, -0.9) * arm.length_at_rest()
	add_grip(IKLimb3D.arm_of(carrier, "Left"), arm, 1.85, 0.0, Vector3(0.35, -0.2, 1.0))
	# Other arm round the back.
	var waist := _rest(carried, "Spine").lerp(_rest(carried, "Chest"), 0.5)
	var near := IKLimb3D.arm_of(carrier, "Right")
	add_skin_touch(near, _body_b, "Spine", Vector3(-0.3 * far.x, waist.y, -1.0), Vector3.BACK,
			Vector3(-1.0, 0.1, 0.0), Vector3.ZERO, -1.3) \
			.pole = Vector3(-0.3, -0.5, -1.0) * near.length_at_rest()


func _piggyback(root: Node3D) -> void:
	var hips := _rest(carrier, "Hips")
	var chest := _rest(carrier, "UpperChest")
	var apart := _body_a.extent(hips.y, INF, Vector3.FORWARD) \
			+ _body_b.extent(0.0, INF, Vector3.BACK) * _ratio - _units(squeeze)
	var seat := lerpf(hips.y, chest.y, 0.5)
	add_posture(carrier, "Spine", _pitch(16.0))
	add_posture(carrier, "Neck", _pitch(-12.0))
	ride = add_ride(root, carrier, "Chest",
			Transform3D(Basis.IDENTITY, Vector3(0.0, seat - _rest(carried, "Hips").y * _ratio, -apart)))
	# Knees wide enough to pass the carrier's sides.
	var thigh := _rest(carried, "LeftUpperLeg").distance_to(_rest(carried, "LeftLowerLeg")) * _ratio
	var width := _body_a.extent(hips.y - 0.05, chest.y, Vector3.RIGHT) \
			+ IKLimb3D.leg_of(carried, "Left").radii[1] * _ratio
	var spread := asin(clampf((width - _rest(carried, "LeftUpperLeg").x * _ratio) / (thigh * 0.75), 0.2, 0.85))
	for side: String in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		add_posture(carried, side + "UpperLeg", Quaternion(Vector3.UP, spread * out) * _pitch(-72.0))
		add_posture(carried, side + "LowerLeg", _pitch(62.0))
		add_grip(IKLimb3D.arm_of(carrier, side), IKLimb3D.leg_of(carried, side), 0.72, 0.0,
				Vector3(0.5 * out, -1.0, 0.0), -0.4)
		var arm := IKLimb3D.arm_of(carried, side)
		var from := Vector3(_rest(carrier, "LeftUpperArm").x * 0.45 * out, chest.y, 1.0)
		add_skin_touch(arm, _body_a, "UpperChest", from, Vector3.FORWARD,
				Vector3(-0.5 * out, -1.0, 0.0), Vector3(0.06 * out, 0.1, 0.0)) \
				.pole = Vector3(0.8 * out, 0.6, 0.3) * arm.length_at_rest()


## Head on the carrier's right, legs over the left arm.
func _cradle(root: Node3D) -> void:
	add_posture(carrier, "Spine", _pitch(-7.0))
	var up := Vector3(-1.0, 0.45, 0.0).normalized() # Along the carried body, toward the head.
	var face := (Vector3(0.45, 1.0, -0.25)).normalized()
	face = (face - up * face.dot(up)).normalized()
	var lying := Basis(up.cross(face), up, face)
	var chest := _rest(carrier, "Chest")
	var apart := _body_a.extent(chest.y - 0.1, INF, Vector3.BACK) \
			+ _body_b.extent(0.0, INF, Vector3.RIGHT) * _ratio - _units(squeeze)
	var seat := Vector3(-0.05 * _ratio, _rest(carrier, "Spine").lerp(chest, 0.8).y, apart)
	ride = add_ride(root, carrier, "Chest",
			Transform3D(lying, seat - lying * (_rest(carried, "Hips") * _ratio)))
	for side: String in ["Left", "Right"]:
		add_posture(carried, side + "UpperLeg", _pitch(-62.0))
		add_posture(carried, side + "LowerLeg", _pitch(70.0))
	# One arm under the back, one under both knees. Each hand ends on the far side.
	var under_back := IKLimb3D.arm_of(carrier, "Right")
	var ribs := _rest(carried, "UpperChest")
	add_skin_touch(under_back, _body_b, "UpperChest",
			Vector3(-_rest(carried, "LeftUpperArm").x * 0.7, ribs.y, -1.0), Vector3.BACK,
			Vector3(-1.0, 0.2, 0.0), Vector3(_rest(carried, "LeftUpperArm").x * 1.4, 0.0, 0.0)) \
			.pole = Vector3(-0.6, -1.0, 0.1) * under_back.length_at_rest()
	var under_knees := IKLimb3D.arm_of(carrier, "Left")
	_under_knees = add_grip(under_knees, IKLimb3D.leg_of(carried, "Right"), 0.95, 0.0,
			Vector3.DOWN, -0.35, 0.0)
	_under_knees.pole = Vector3(0.8, -1.0, 0.0) * under_knees.length_at_rest()
	# Near arm round the carrier's neck, the other on the lap.
	var near := IKLimb3D.arm_of(carried, "Left")
	add_skin_touch(near, _body_a, "UpperChest",
			Vector3(0.05, _rest(carrier, "UpperChest").lerp(_rest(carrier, "Neck"), 0.8).y, -1.0), Vector3.BACK,
			Vector3(1.0, -0.2, 0.0), Vector3(-0.15, 0.0, 0.0)) \
			.pole = Vector3(0.5, 1.0, -0.3) * near.length_at_rest()
	var lap := IKLimb3D.arm_of(carried, "Right")
	add_skin_touch(lap, _body_b, "Spine", Vector3(0.0, _rest(carried, "Spine").y, 1.0),
			Vector3.FORWARD, Vector3(1.0, -0.2, 0.0))


func _pitch(degrees: float) -> Quaternion:
	return Quaternion(Vector3.RIGHT, deg_to_rad(degrees)) # Positive bends forward.


func _roll(degrees: float) -> Quaternion:
	return Quaternion(Vector3.BACK, deg_to_rad(degrees)) # Positive leans to its own right.


func _units(metres: float) -> float:
	return metres / carrier.global_basis.get_scale().x


func _rest(skeleton: Skeleton3D, bone_name: String) -> Vector3:
	return skeleton.get_bone_global_rest(skeleton.find_bone(bone_name)).origin
