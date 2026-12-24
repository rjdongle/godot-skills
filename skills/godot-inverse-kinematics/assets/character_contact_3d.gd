class_name CharacterContact3D
extends Node
## Drives physical contact between two characters: handshake, high-five, hand on
## shoulder, hug, or any palm-to-body touch. Requires ik_limb_3d.gd. Godot 4.8.
##
## Why this is a separate node: each Skeleton3D solves on its own, so if A's hand
## targets B's solved hand while B's targets A's, both chase last frame's pose.
## This node runs after all animation but before any modifier (modifiers are
## deferred), reads both ANIMATED poses, and gives both characters goals computed
## from the same data. No feedback loop, no one-frame lag, any tree order.

signal reached ## Blend-in finished: play the sound, start the dialogue.
signal broken ## Someone moved out of range. The release has already started.
signal finished ## Blend-out finished and the limbs are back to pure animation.

enum Meet { HANDSHAKE, HIGH_FIVE }

@export var approach_distance := 0.08 ## Palms close this gap during the blend-in.
@export var max_stretch := 1.02 ## Release when an arm would need more than this.
@export var break_grace := 0.2 ## Seconds out of range before releasing.
@export var shake_height := 0.03 ## Metres. HANDSHAKE only.
@export var shake_speed := 2.2 ## Shakes per second.

var weight := 0.0
var _contacts: Array[Dictionary] = []
var _limbs: Array[IKLimb3D] = []
var _postures: Array[Dictionary] = []
var _tween: Tween
var _time := 0.0
var _out_of_range := 0.0
var _active := false


func _init() -> void:
	process_priority = 1000 # After AnimationPlayer/AnimationTree and gameplay code.


## Two palms meet at one shared point that neither character owns.
func add_palm_meet(limb_a: IKLimb3D, limb_b: IKLimb3D, style: Meet) -> void:
	_contacts.append({ "type": "meet", "a": limb_a, "b": limb_b, "style": style })
	_register(limb_a)
	_register(limb_b)


## Leans a bone while the contact lasts, for example the spine into a hug or the head to
## one side. [param rotation] is in skeleton space. This edits the pose before the goals are
## computed, so both characters reach for where the bodies really are. A modifier would be
## too late for that.
func add_posture(skeleton: Skeleton3D, bone_name: String, rotation: Quaternion) -> void:
	var bone := skeleton.find_bone(bone_name)
	if bone < 0:
		push_error("CharacterContact3D: no bone named " + bone_name)
		return
	_postures.append({ "skeleton": skeleton, "bone": bone, "rotation": rotation,
			"written": null, "base": Quaternion.IDENTITY })


## A palm rests on the other character's body. [param point], [param normal] and
## [param fingers] are in the touched skeleton's space, measured at its rest pose:
## the skin point, the outward surface direction, and where the fingers lie.
## [param pole] optionally moves the elbow's pole, relative to the shoulder, in the
## reaching skeleton's space.
func add_touch(limb: IKLimb3D, body: Skeleton3D, bone_name: String,
		point: Vector3, normal: Vector3, fingers: Vector3, pole := Vector3.ZERO) -> void:
	var bone := body.find_bone(bone_name)
	if bone < 0:
		push_error("CharacterContact3D: no bone named " + bone_name)
		return
	var local := body.get_bone_global_rest(bone).affine_inverse() \
			* Transform3D(palm_basis(fingers, -normal), point)
	_contacts.append({ "type": "touch", "a": limb, "body": body, "bone": bone, "local": local })
	_register(limb)
	if pole != Vector3.ZERO:
		limb.pole.position = limb.skeleton.get_bone_global_rest(limb.root_bone).origin + pole


## How far the worst arm must stretch from the current pose: 1.0 is fully straight.
## Check it before begin(), and step the characters closer while it is above ~0.95.
func required_stretch() -> float:
	var saved := weight
	weight = 1.0
	_apply_postures()
	_update_goals()
	var worst := _worst_stretch()
	weight = saved
	_apply_postures()
	return worst


func begin(duration := 0.35) -> void:
	_active = true
	_time = 0.0
	_out_of_range = 0.0
	_blend(1.0, duration)
	_tween.tween_callback(reached.emit)


func end(duration := 0.3) -> void:
	if not _active:
		return
	_active = false
	_blend(0.0, duration)
	_tween.tween_callback(_finish)


func _finish() -> void:
	_apply_postures()
	for limb in _limbs:
		limb.influence = 0.0
	finished.emit()


func _process(delta: float) -> void:
	for limb in _limbs:
		if not is_instance_valid(limb.skeleton) or not limb.skeleton.is_inside_tree():
			_abort()
			return
	if weight <= 0.0 and not _active:
		return
	_time += delta
	_apply_postures()
	if not _update_goals():
		_abort()
		return
	for limb in _limbs:
		limb.influence = weight
	_check_range(delta)


func _apply_postures() -> void:
	for p in _postures:
		if not is_instance_valid(p.skeleton):
			continue
		var skel: Skeleton3D = p.skeleton
		var pose := skel.get_bone_pose_rotation(p.bone)
		# If nothing animated the bone since our last write, start from the stored base
		# again. Otherwise the lean would add up every frame.
		if p.written == null or not pose.is_equal_approx(p.written):
			p.base = pose
		var parent := skel.get_bone_parent(p.bone)
		var to_parent := Quaternion.IDENTITY
		if parent >= 0:
			to_parent = skel.get_bone_global_rest(parent).basis.get_rotation_quaternion().inverse()
		var lean := Quaternion.IDENTITY.slerp(p.rotation, weight)
		p.written = to_parent * lean * to_parent.inverse() * p.base
		skel.set_bone_pose_rotation(p.bone, p.written)


func _update_goals() -> bool:
	for contact in _contacts:
		if contact.type == "meet":
			_solve_meet(contact)
		elif is_instance_valid(contact.body):
			var goal: Transform3D = IKLimb3D.animated_bone(contact.body, contact.bone) * contact.local
			_apply(contact.a, goal.orthonormalized())
		else:
			return false
	return true


func _worst_stretch() -> float:
	var worst := 0.0
	for limb in _limbs:
		worst = maxf(worst, limb.stretch())
	return worst


func _solve_meet(contact: Dictionary) -> void:
	var a: IKLimb3D = contact.a
	var b: IKLimb3D = contact.b
	var from := a.shoulder_position()
	var to := b.shoulder_position()
	# Use the body axis, not shoulder to shoulder, which is diagonal for right-to-right.
	var forward := b.skeleton.global_position - a.skeleton.global_position
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.0001 else a.skeleton.global_basis.z
	var arm := minf(a.length_at_rest() * a.world_scale(), b.length_at_rest() * b.world_scale())
	var anchor := from.lerp(to, 0.5)
	var fingers_a := forward
	var fingers_b := -forward
	var normal_a := forward
	if contact.style == Meet.HANDSHAKE:
		anchor.y -= 0.45 * arm
		anchor.y += sin(_time * TAU * shake_speed) * shake_height * weight
		# Right palm faces the character's left. Left palms are mirrored.
		normal_a = Vector3.UP.cross(forward) * (-1.0 if a.is_left() else 1.0)
	else:
		anchor.y += 0.3 * arm
		fingers_a = Vector3.UP
		fingers_b = Vector3.UP
	_apply(a, Transform3D(palm_basis(fingers_a, normal_a), anchor))
	_apply(b, Transform3D(palm_basis(fingers_b, -normal_a), anchor))


func _apply(limb: IKLimb3D, goal: Transform3D) -> void:
	goal.origin -= goal.basis.z * approach_distance * (1.0 - weight)
	limb.set_palm_goal(goal)


func _check_range(delta: float) -> void:
	if not _active or weight < 1.0:
		return # Bodies are still leaning in, so reach is not final yet.
	_out_of_range = _out_of_range + delta if _worst_stretch() > max_stretch else 0.0
	if _out_of_range > break_grace:
		end()
		broken.emit()


func _blend(to: float, duration: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, "weight", to, maxf(duration, 0.001))


func _abort() -> void:
	if _tween:
		_tween.kill()
	weight = 0.0
	_active = false
	_apply_postures()
	for limb in _limbs:
		if is_instance_valid(limb.skeleton):
			limb.influence = 0.0
	_contacts.clear()
	_postures.clear()
	_limbs.clear()
	broken.emit()
	finished.emit()


func _register(limb: IKLimb3D) -> void:
	if not _limbs.has(limb):
		_limbs.append(limb)


## +Y along the fingers, +Z out of the palm.
static func palm_basis(fingers: Vector3, palm_normal: Vector3) -> Basis:
	var z := palm_normal.normalized()
	var y := (fingers - z * fingers.dot(z)).normalized()
	return Basis(y.cross(z), y, z)
