class_name WrestlingHold3D
extends CharacterContact3D
## Sport wrestling between two characters: collar tie-up, body lock, single-leg takedown and
## cross-body pin. One node holds every stage; go_to() cross-fades between them, so hands,
## bodies and leans travel together. Requires ik_limb_3d.gd, character_contact_3d.gd and
## body_surface_3d.gd. Humanoid bone names, both models facing +Z. Godot 4.8.
##
## var bout := WrestlingHold3D.new()
## add_child(bout)
## bout.setup(a_skeleton, a_root, b_skeleton, b_root)
## bout.begin(0.4)                                  # Tie-up.
## await bout.go_to(WrestlingHold3D.Stage.SHOT, 0.35)
## await bout.go_to(WrestlingHold3D.Stage.PIN, 0.7)

signal stage_reached(stage: Stage)

enum Stage {
	TIE_UP, ## Collar tie: one hand behind the neck, one on the partner's arm. Symmetric.
	BODY_LOCK, ## A's arms round B's waist, B's arms over A's shoulders.
	SHOT, ## A drops under B's arms and takes the near leg.
	PIN, ## B on the back, A chest to chest across them.
}

@export var squeeze := 0.005 ## Metres the clothes may press together.
@export var sidestep := 0.13 ## Sideways offset in the standing holds, so the heads pass each other.

var stage := Stage.TIE_UP
var a: Skeleton3D
var b: Skeleton3D
var _mat := Transform3D.IDENTITY
var _parts: Array[Array] = [[], [], [], []] # Per stage.
var _body := {} # Skeleton: its BodySurface3D.
var _root := {} # Skeleton: the character node to move.
var _change: Tween


## A attacks. The middle point between the two when this is called becomes the mat centre.
func setup(a_skeleton: Skeleton3D, a_root: Node3D, b_skeleton: Skeleton3D, b_root: Node3D,
		surfaces: Array[BodySurface3D] = []) -> void:
	a = a_skeleton
	b = b_skeleton
	_root = { a: a_root, b: b_root }
	if surfaces.is_empty():
		surfaces = [BodySurface3D.create(a), BodySurface3D.create(b)]
	_body = { a: surfaces[0], b: surfaces[1] }
	return_riders = false
	var toward := b_root.global_position - a_root.global_position
	toward.y = 0.0
	toward = toward.normalized() if toward.length() > 0.01 else a_root.global_basis.z.normalized()
	_mat = Transform3D(Basis(Vector3.UP.cross(toward), Vector3.UP, toward),
			a_root.global_position.lerp(b_root.global_position, 0.5))
	for who: Skeleton3D in [a, b]:
		BodySurface3D.measure_limbs([_arm(who, "Left"), _arm(who, "Right"),
				_leg(who, "Left"), _leg(who, "Right")])
	var legs: Array[IKLimb3D] = [_leg(b, "Left"), _leg(b, "Right"), _leg(a, "Left"), _leg(a, "Right")]
	_tie_up()
	_fit_stage(Stage.TIE_UP, [])
	_body_lock()
	_fit_stage(Stage.BODY_LOCK, [])
	_shot()
	_fit_stage(Stage.SHOT, legs)
	_pin()
	_fit_stage(Stage.PIN, legs)
	_fade_to(Stage.TIE_UP, 0.0)


## Moves to another stage. Await it, or connect to [signal stage_reached]. Calling it again
## before it is done changes direction from the current pose: that is a counter.
func go_to(next: Stage, duration := 0.6) -> void:
	stage = next
	_fade_to(next, duration)
	var change := _change
	await change.finished
	if change == _change:
		stage_reached.emit(next)


func _fade_to(next: Stage, duration: float) -> void:
	if _change:
		_change.kill()
	_change = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for kind in _parts.size():
		for part: Part in _parts[kind]:
			if duration <= 0.0:
				part.amount = 1.0 if kind == next else 0.0
			else:
				_change.tween_property(part, "amount", 1.0 if kind == next else 0.0, duration)
	if duration <= 0.0:
		_change.kill()


func _fit_stage(kind: Stage, obstacles: Array[IKLimb3D]) -> void:
	_fade_to(kind, 0.0)
	if kind == Stage.TIE_UP:
		close_in({ _ride(kind, a): _mat.basis.z * 0.5, _ride(kind, b): _mat.basis.z * -0.5 })
	else: # Chests may only just touch, however the bodies are bent.
		var away := _mat.basis.y if kind == Stage.PIN else -_mat.basis.z
		settle(_ride(kind, a), away, _body[a], _body[b], squeeze, obstacles)
	fit(_body.values(), obstacles)
	if kind != Stage.TIE_UP and required_stretch() > 0.96: # Short arms: press a little closer.
		close_in({ _ride(kind, a): _mat.basis.y * -1.0 if kind == Stage.PIN else _mat.basis.z },
				0.95, 0.05)
		fit(_body.values(), obstacles)


func _check_range(delta: float) -> void:
	if _change and _change.is_running():
		return # Hands may pass out of reach for a moment on the way.
	super(delta)


func _tie_up() -> void:
	var kind := Stage.TIE_UP
	var apart := minf(_height(a), _height(b)) * 0.53
	_stand(kind, a, -apart * 0.5, sidestep * 0.5)
	_stand(kind, b, apart * 0.5, sidestep * 0.5)
	for me: Skeleton3D in [a, b]:
		var other := b if me == a else a
		# The taller one sinks lower, so both can reach.
		var taller := maxf(_height(me) / _height(other) - 1.0, 0.0)
		_crouch(kind, me, 0.08 + minf(taller, 0.3), 28.0, -18.0)
		_feet(kind, me, Vector3(0.05, 0.0, 0.12), Vector3(-0.05, 0.0, -0.12), 0.0)
		# Right hand behind the neck.
		var neck := _rest(other, "Neck").lerp(_rest(other, "Head"), 0.8)
		neck.z -= _arm(other, "Left").length_at_rest() * 0.11
		_use(kind, add_touch(_arm(me, "Right"), other, "Neck", neck, Vector3.FORWARD,
				Vector3(-1.0, 0.25, 0.0)))
	for me: Skeleton3D in [a, b]:
		# Left hand on the arm that holds my neck. Added last: that arm's goal must exist first.
		var other := b if me == a else a
		_use(kind, add_grip(_arm(me, "Left"), _arm(other, "Right"), 0.85, 0.0,
				Vector3(1.0, -0.2, 0.0), -0.3))


func _body_lock() -> void:
	var kind := Stage.BODY_LOCK
	var apart := _depth(a, Vector3.BACK) + _depth(b, Vector3.BACK) - squeeze + 0.03
	_stand(kind, a, -apart * 0.5, sidestep * 0.5)
	_stand(kind, b, apart * 0.5, sidestep * 0.5)
	_crouch(kind, a, 0.1, 4.0, 0.0)
	_crouch(kind, b, 0.08, 4.0, 0.0)
	_feet(kind, a, Vector3(0.05, 0.0, -0.08), Vector3(-0.08, 0.0, -0.25), 0.0)
	_feet(kind, b, Vector3(0.05, 0.0, -0.08), Vector3(-0.08, 0.0, -0.17), 0.0)
	for side: String in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		# A: hands meet at the small of the back, one above the other.
		var waist := _rest(b, "Spine").lerp(_rest(b, "Chest"), 0.5) \
				+ Vector3(0.02 * -out, 0.03 * out, -1.0)
		_use(kind, add_skin_touch(_arm(a, side), _body[b], "Spine", waist, Vector3.BACK,
				Vector3(out, 0.0, 0.0), Vector3.ZERO, 1.6 * out))
		# B: over A's shoulders onto the upper back.
		var back := _rest(a, "UpperChest") + Vector3(-out * 0.05, 0.03, -1.0)
		_use(kind, add_skin_touch(_arm(b, side), _body[a], "UpperChest", back, Vector3.BACK,
				Vector3(out, -0.6, 0.0), Vector3(0.0, -0.08, 0.0), 1.2 * out))


func _shot() -> void:
	var kind := Stage.SHOT
	# A's right shoulder into B's hip, head outside.
	var side_offset := _rest(b, "LeftUpperLeg").x * _size(b) + _rest(a, "Head").y * _size(a) * 0.11
	var bend := 42.0
	var torso := (_rest(a, "UpperChest").y - _rest(a, "Spine").y) * _size(a)
	var apart := torso * sin(deg_to_rad(bend)) + _depth(a, Vector3.BACK) * 0.9
	_stand(kind, a, -apart * 0.5, side_offset)
	_stand(kind, b, apart * 0.5, 0.0)
	_crouch(kind, a, 0.36, bend, -30.0)
	_crouch(kind, b, 0.1, 40.0, -10.0, -0.1)
	_feet(kind, a, Vector3(0.02, 0.0, 0.16), Vector3(0.0, 0.0, -0.36), 50.0)
	_feet(kind, b, Vector3(0.06, 0.0, 0.0), Vector3(-0.06, 0.0, -0.28), 0.0)
	for side: String in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		# Both hands lock behind the near leg, one above the other.
		_use(kind, add_grip(_arm(a, side), _leg(b, "Right"), 0.95 if side == "Left" else 0.65,
				0.0, Vector3(0.5 * out, 0.0, 1.0), -0.3, 0.35))
		var back := _rest(a, "UpperChest") + Vector3(-0.07 * out, 0.0, -1.0)
		_use(kind, add_skin_touch(_arm(b, side), _body[a], "UpperChest", back, Vector3.BACK,
				Vector3(0.2 * out, -1.0, 0.0), Vector3(-0.04 * out, 0.12, 0.0)))


func _pin() -> void:
	var kind := Stage.PIN
	# B falls straight back: head away from A, face up.
	var lying := Basis(Vector3.LEFT, Vector3.BACK, Vector3.UP)
	var under := _depth(b, Vector3.FORWARD)
	_place(kind, b, Transform3D(lying, Vector3(0.0, under, 0.05)))
	for side: String in ["Left", "Right"]:
		_use(kind, add_posture(b, side + "UpperLeg", _pitch(-48.0)))
		_use(kind, add_posture(b, side + "LowerLeg", _pitch(80.0)))
	# A lies across, chest on chest, feet on the mat.
	var chest := Vector3(0.0, under + _depth(b, Vector3.BACK) + _depth(a, Vector3.BACK) - squeeze,
			0.05 + _rest(b, "Chest").y * _size(b))
	var length := _rest(a, "Chest").y * _size(a)
	var slope := asin(clampf((chest.y - 0.1 * _size(a)) / length, 0.0, 0.7))
	var up := Vector3(cos(slope), sin(slope), 0.0)
	var face := Vector3(sin(slope), -cos(slope), 0.0)
	var across := Basis(up.cross(face), up, face)
	_place(kind, a, Transform3D(across, chest - across * (_rest(a, "Chest") * _size(a))))
	_use(kind, add_posture(a, "Neck", _pitch(-25.0)))
	for side: String in ["Left", "Right"]:
		_use(kind, add_posture(a, side + "UpperLeg",
				Quaternion(Vector3.BACK, deg_to_rad(14.0 if side == "Left" else -14.0))))
	# B's far arm lies out on the mat and A holds it down.
	var size := _size(b)
	var far := _arm(b, "Right")
	var shoulder := _mat * Vector3(-_rest(b, "RightUpperArm").x * size, 0.0,
			0.05 + _rest(b, "RightUpperArm").y * size)
	var hand := shoulder + _mat.basis * Vector3(0.45, 0.0, 0.5) * far.length_at_rest() * size
	hand.y += 0.03 * size
	var flat := Transform3D(palm_basis(_mat.basis * Vector3(0.6, 0.0, 1.0), Vector3.UP), hand)
	var held := add_goal(far, func() -> Transform3D: return flat)
	held.pole = Vector3(-1.0, -0.6, -0.1) * far.length_at_rest()
	_use(kind, held)
	_use(kind, add_grip(_arm(a, "Right"), far, 1.5, 0.0, Vector3(-0.3, 0.0, -1.0), -1.1))
	# Other hand hooks the far leg. B's near hand pushes at A's side.
	_use(kind, add_grip(_arm(a, "Left"), _leg(b, "Right"), 0.8, 0.0,
			Vector3(0.0, 0.4, -1.0), -0.25, 0.0))
	_use(kind, add_skin_touch(_arm(b, "Left"), _body[a], "Spine",
			_rest(a, "Chest") + Vector3(-0.06, -0.03, -1.0), Vector3.BACK, Vector3(1.0, -0.3, 0.0),
			Vector3(-0.08, 0.05, 0.0)))


func _use(kind: Stage, part: Part) -> void:
	if part:
		_parts[kind].append(part)


func _ride(kind: Stage, who: Skeleton3D) -> Part:
	return _parts[kind].filter(func(part: Part) -> bool: return part.rider == _root[who])[0]


func _place(kind: Stage, who: Skeleton3D, on_mat: Transform3D) -> void:
	_use(kind, add_ride(_root[who], null, "", _mat * on_mat))


## Standing at [param along] the line between the two, facing the other one.
func _stand(kind: Stage, who: Skeleton3D, along: float, aside: float) -> void:
	var facing := Basis.IDENTITY if who == a else Basis(Vector3.UP, PI)
	_place(kind, who, Transform3D(facing, Vector3(aside if who == a else -aside, 0.0, along)))


## Sinks the hips and bends the upper body. Lengths are for a character 1 unit of leg tall.
func _crouch(kind: Stage, who: Skeleton3D, sink: float, bend: float, neck: float, back := 0.0) -> void:
	var leg := _leg(who, "Left").length_at_rest()
	_use(kind, add_posture(who, "Hips", Quaternion.IDENTITY, Vector3(0.0, -sink, back) * leg / 0.75))
	_use(kind, add_posture(who, "Spine", _pitch(bend)))
	_use(kind, add_posture(who, "Neck", _pitch(neck)))


## Plants both feet, offset from their rest position. [param heel] lifts the back foot's heel.
func _feet(kind: Stage, who: Skeleton3D, left: Vector3, right: Vector3, heel: float) -> void:
	var ride := _ride(kind, who)
	var scale := _leg(who, "Left").length_at_rest() / 0.75 * _size(who)
	for side: String in ["Left", "Right"]:
		var offset := left if side == "Left" else right
		var rest := who.get_bone_global_rest(who.find_bone(side + "Foot"))
		var lift := heel if offset.z < minf(left.z, right.z) + 0.001 else 0.0
		var foot := Transform3D(Basis(_pitch(lift)) * rest.basis.orthonormalized(),
				rest.origin * _size(who) + offset * scale + Vector3.UP * lift * 0.0022 * scale)
		_use(kind, add_goal(_leg(who, side), func() -> Transform3D: return ride.place * foot))


func _arm(who: Skeleton3D, side: String) -> IKLimb3D:
	return IKLimb3D.arm_of(who, side)


func _leg(who: Skeleton3D, side: String) -> IKLimb3D:
	return IKLimb3D.leg_of(who, side)


func _pitch(degrees: float) -> Quaternion:
	return Quaternion(Vector3.RIGHT, deg_to_rad(degrees)) # Positive bends forward.


func _size(who: Skeleton3D) -> float:
	return who.global_basis.get_scale().x


## Metres from the skeleton's origin line to the clothes, in front, behind or at the side.
func _depth(who: Skeleton3D, direction: Vector3) -> float:
	return (_body[who] as BodySurface3D).extent(0.0, INF, direction) * _size(who)


func _height(who: Skeleton3D) -> float:
	return _rest(who, "Head").y * _size(who)


func _rest(who: Skeleton3D, bone_name: String) -> Vector3:
	return who.get_bone_global_rest(who.find_bone(bone_name)).origin
