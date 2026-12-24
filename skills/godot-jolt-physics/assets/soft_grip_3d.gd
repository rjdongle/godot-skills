class_name SoftGrip3D
extends Node
## A hand that grabs part of a SoftBody3D, carries it and lets go. Godot 4.8, Jolt.
##
## It pins the points near the hand and moves them every physics tick. The engine's own pin
## attachments move on drawn frames only (never in a headless run), and a point that is
## pinned while moving keeps drifting at its old speed. Both are handled here.

var soft: SoftBody3D ## What is held, or null.
var hand: Node3D
var _points: PackedInt32Array = []
var _offsets: PackedVector3Array = [] ## Held points in hand space.
var _sent: PackedVector3Array = [] ## Where each point was told to be last tick.


## Grabs every point within [param radius] of [param hand_node], usually a Marker3D in the palm
## under a BoneAttachment3D. Returns how many points were caught. 0 means too far away.
func grab(target: SoftBody3D, hand_node: Node3D, radius := 0.08) -> int:
	release()
	var to_hand := hand_node.global_transform.affine_inverse()
	for i in target.get_point_count():
		var at := target.get_point_transform(i) # World space, whatever the docs say.
		# Mesh vertices in the same place are one point in Jolt. Moving it twice would tear it.
		if at.distance_to(hand_node.global_position) <= radius and not _sent.has(at):
			_points.append(i)
			_offsets.append(to_hand * at)
			_sent.append(at)
	if _points.is_empty():
		return 0
	soft = target
	hand = hand_node
	for i in _points:
		soft.set_point_pinned(i, true)
	return _points.size()


## Lets go. The body flies on at the speed it was carried. [param boost] adds to that, in m/s.
func release(boost := Vector3.ZERO) -> void:
	if is_instance_valid(soft):
		for i in _points:
			soft.set_point_pinned(i, false)
		if not boost.is_zero_approx():
			soft.apply_central_impulse(boost * soft.total_mass)
	soft = null
	_points.clear()
	_offsets.clear()
	_sent.clear()


func _physics_process(_delta: float) -> void:
	if soft == null:
		return
	if not is_instance_valid(soft) or not is_instance_valid(hand):
		release()
		return
	var frame := hand.global_transform
	var body := soft.get_physics_rid()
	for k in _points.size():
		# A pinned point moves by its frozen velocity each tick. Aim that much short.
		var drift := PhysicsServer3D.soft_body_get_point_global_position(body, _points[k]) - _sent[k]
		_sent[k] = frame * _offsets[k] - drift
		PhysicsServer3D.soft_body_move_point(body, _points[k], _sent[k])
