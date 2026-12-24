class_name SoftTouch3D
extends Node3D
## Lets an IK arm press into SoftBody3D nodes. Needs ik_limb_3d.gd from the skill
## godot-inverse-kinematics. Godot 4.8, Jolt.
##
## The palm and forearm get colliders that follow the solved pose, so the soft body dents
## where the hand is seen. press() moves the hand slowly enough not to pass through.

signal touched(soft: SoftBody3D)
signal left(soft: SoftBody3D)

var limb: IKLimb3D
var layer := 1 << 30 ## Physics layer of the colliders. Soft bodies get it in add().
var palm_radius := 0.05
## Metres per second. A hand that moves more than about half its own radius per physics
## tick goes through a soft body instead of pushing it.
var speed := 0.8
var palm_body: AnimatableBody3D
var arm_body: AnimatableBody3D
var pressing: SoftBody3D
## While finite, the hand presses round this point instead of the body's own middle. Give two
## hands the same moving point to squeeze a soft body and lift it.
var hold_center := Vector3.INF
var _direction := Vector3.FORWARD
var _fingers := Vector3.UP
var _depth := 0.0
var _extent := 0.0
var _probe := PhysicsShapeQueryParameters3D.new()
var _touching: Array[SoftBody3D] = []


static func create(for_limb: IKLimb3D, radius := 0.05) -> SoftTouch3D:
	var touch := SoftTouch3D.new()
	touch.limb = for_limb
	touch.palm_radius = radius
	for_limb.skeleton.add_child(touch)
	return touch


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	var ball := SphereShape3D.new()
	ball.radius = palm_radius
	palm_body = _make_body(ball)
	var capsule := CapsuleShape3D.new()
	capsule.radius = limb.radius_at(1.5)
	capsule.height = limb.lengths().y * limb.world_scale()
	arm_body = _make_body(capsule)
	# Points rest a little off the surface, so look for them slightly farther out.
	var reach := SphereShape3D.new()
	reach.radius = palm_radius + 0.025
	_probe.shape = reach
	_probe.exclude = [palm_body.get_rid(), arm_body.get_rid()]
	limb.skeleton.skeleton_updated.connect(_follow_pose)


## Call once for every soft body this arm may touch.
func add(soft: SoftBody3D) -> void:
	soft.collision_mask |= layer


## Moves the palm onto [param soft] along [param direction] (world space, into the body) and
## [param depth] metres past its surface. Fade limb.influence in yourself.
func press(soft: SoftBody3D, direction: Vector3, depth := 0.04, fingers := Vector3.UP) -> void:
	add(soft)
	pressing = soft
	_direction = direction.normalized()
	_fingers = fingers
	_depth = depth
	# Measured once. Reading the surface again while the hand dents it would chase the dent.
	var center := _center(soft)
	_extent = 0.0
	for i in soft.get_point_count():
		_extent = maxf(_extent, (soft.get_point_transform(i) - center).dot(-_direction))


func stop() -> void:
	pressing = null
	hold_center = Vector3.INF


func is_touching(soft: SoftBody3D) -> bool:
	return _touching.has(soft)


func _physics_process(delta: float) -> void:
	if is_instance_valid(pressing):
		var center := hold_center if hold_center.is_finite() else _center(pressing)
		# The collider's far side is one radius ahead of its centre.
		var goal := center - _direction * (_extent - _depth + palm_radius)
		var side := _fingers.cross(_direction)
		if side.is_zero_approx():
			side = _direction.cross(Vector3.RIGHT)
		side = side.normalized()
		var palm_frame := Transform3D(Basis(side, _direction.cross(side), _direction), goal)
		palm_frame.origin = palm_position().move_toward(goal, speed * delta)
		limb.set_palm_goal(palm_frame)
	_report_touches()


## Where the palm target is now.
func palm_position() -> Vector3:
	var target := limb.target.global_transform.orthonormalized()
	return target * (limb.palm.origin * limb.world_scale())


func _follow_pose() -> void:
	# skeleton_updated is the only signal that sees the finished pose.
	var skeleton := limb.skeleton
	var hand := (skeleton.global_transform * skeleton.get_bone_global_pose(limb.end_bone))
	palm_body.global_position = hand * limb.palm.origin
	var elbow := (skeleton.global_transform * skeleton.get_bone_global_pose(limb.middle_bone)).origin
	var along := elbow.direction_to(hand.origin)
	arm_body.global_transform = Transform3D(
			Basis(Quaternion(Vector3.UP, along)) if along.y > -0.999 else Basis(Vector3.RIGHT, PI),
			(elbow + hand.origin) * 0.5)


## SoftBody3D has no contact signals, so ask the space around the palm.
func _report_touches() -> void:
	_probe.transform = palm_body.global_transform
	var now: Array[SoftBody3D] = []
	for hit in get_world_3d().direct_space_state.intersect_shape(_probe):
		if hit.collider is SoftBody3D:
			now.append(hit.collider)
	var before := _touching
	_touching = now
	for soft in now:
		if not before.has(soft):
			touched.emit(soft)
	for soft in before:
		if is_instance_valid(soft) and not now.has(soft):
			left.emit(soft)


func _center(soft: SoftBody3D) -> Vector3:
	var total := Vector3.ZERO
	var count := soft.get_point_count()
	var step := maxi(1, count / 40)
	var used := 0
	for i in range(0, count, step):
		total += soft.get_point_transform(i)
		used += 1
	return total / used


func _make_body(shape: Shape3D) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false # On, it ignores the transforms set here.
	body.collision_layer = layer
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
	return body
