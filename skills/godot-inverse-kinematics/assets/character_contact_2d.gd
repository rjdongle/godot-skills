class_name CharacterContact2D
extends Node
## Makes a hand of one 2D character meet a hand (or the body) of another.
## Uses Skeleton2D modification stacks, which Godot still marks experimental. Godot 4.8.
##
## Every bone in the arm must be keyed by an AnimationPlayer. The per-frame order is:
## AnimationPlayer (priority 0) -> this node (100) -> Skeleton2D (200).
## With the default order, an AnimationPlayer placed below the Skeleton2D
## overwrites the IK result every frame and IK appears to do nothing.

signal reached
signal finished

const SKELETON_PRIORITY := 200

var weight := 0.0
var _arms: Array[Dictionary] = []
var _anchor: Callable
var _tween: Tween


func _init() -> void:
	process_priority = 100


## [param palm_length] is the distance from the wrist to the contact point, along the
## hand bone. Set [param flip] when the elbow bends the wrong way.
func add_arm(skeleton: Skeleton2D, upper: Bone2D, lower: Bone2D, hand: Bone2D,
		palm_length: float, flip := false) -> void:
	skeleton.process_priority = SKELETON_PRIORITY
	for pair: Array in [[upper, lower], [lower, hand]]:
		var length: float = (pair[1] as Bone2D).position.length()
		if absf((pair[0] as Bone2D).get_length() - length) > 0.05 * length:
			push_warning("%s: bone length %.1f does not match its child at %.1f. IK will miss."
					% [pair[0].name, (pair[0] as Bone2D).get_length(), length])
	var wrist := Node2D.new()
	var aim := Node2D.new()
	skeleton.add_child(wrist)
	skeleton.add_child(aim)

	# Stacks are Resources: build one per character, or instances share targets.
	var stack := skeleton.get_modification_stack()
	if stack == null:
		stack = SkeletonModificationStack2D.new()
		skeleton.set_modification_stack(stack)
	stack.enabled = true

	var ik := SkeletonModification2DTwoBoneIK.new()
	ik.enabled = false
	stack.add_modification(ik)
	ik.target_nodepath = skeleton.get_path_to(wrist)
	ik.flip_bend_direction = flip
	ik.set_joint_one_bone2d_node(skeleton.get_path_to(upper))
	ik.set_joint_two_bone2d_node(skeleton.get_path_to(lower))

	# Two-bone IK only places the wrist. Aiming the hand puts the palm on the point.
	var look := SkeletonModification2DLookAt.new()
	look.enabled = false
	stack.add_modification(look)
	look.target_nodepath = skeleton.get_path_to(aim)
	look.set_bone2d_node(skeleton.get_path_to(hand))

	_arms.append({ "upper": upper, "hand": hand, "palm": palm_length,
			"wrist": wrist, "aim": aim, "mods": [ik, look] })


## Both hands meet halfway between the two shoulders, plus [param offset].
func meet_halfway(offset := Vector2.ZERO) -> void:
	_anchor = func() -> Vector2:
		var sum := Vector2.ZERO
		for arm in _arms:
			sum += (arm.upper as Bone2D).global_position
		return sum / _arms.size() + offset


## The hand rests on a point of the other character, given in that node's space.
func touch(body: Node2D, local_point: Vector2) -> void:
	_anchor = func() -> Vector2:
		return body.to_global(local_point) if is_instance_valid(body) else Vector2.INF


func begin(duration := 0.3) -> void:
	_blend(1.0, duration).tween_callback(reached.emit)


func end(duration := 0.3) -> void:
	_blend(0.0, duration).tween_callback(_finish)


func _finish() -> void:
	for arm in _arms:
		for mod: SkeletonModification2D in arm.mods:
			mod.enabled = false
	finished.emit()


## A partner was freed: let go at once instead of reaching for a dead node.
func _abort() -> void:
	_tween.kill()
	weight = 0.0
	_finish()
	_arms.clear()
	_anchor = Callable()


func _process(_delta: float) -> void:
	if weight <= 0.0 or not _anchor.is_valid():
		return
	if _arms.any(func(arm: Dictionary) -> bool: return not is_instance_valid(arm.hand)):
		_abort()
		return
	var anchor: Vector2 = _anchor.call()
	if not anchor.is_finite():
		_abort()
		return
	for arm in _arms:
		var hand: Bone2D = arm.hand
		var upper: Bone2D = arm.upper
		# hand.global_transform is still the ANIMATED pose here, so weight blends cleanly.
		var axis := Vector2.from_angle(hand.get_bone_angle()) * (arm.palm as float)
		var animated_palm := hand.to_global(axis)
		var palm_world := animated_palm.distance_to(hand.global_position)
		var wrist_goal := anchor - upper.global_position.direction_to(anchor) * palm_world
		(arm.wrist as Node2D).global_position = hand.global_position.lerp(wrist_goal, weight)
		(arm.aim as Node2D).global_position = animated_palm.lerp(anchor, weight)
		# Enable only once the goals are placed, or the arm snaps for one frame.
		for mod: SkeletonModification2D in arm.mods:
			mod.enabled = true


func _blend(to: float, duration: float) -> Tween:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, "weight", to, maxf(duration, 0.001))
	return _tween
