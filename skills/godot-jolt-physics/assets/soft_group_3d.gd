class_name SoftGroup3D
extends Node
## Makes SoftBody3D nodes collide with each other. Jolt has no soft-against-soft collision,
## so they pass through one another. This node gives each member a set of invisible spheres
## that follow its surface, and the other members collide with those. Godot 4.8, Jolt.
##
## Add it to the scene, then call add() once per soft body, after the bodies are in the tree.

## Physics layer for the spheres. Keep it free of everything else.
@export_flags_3d_physics var proxy_layer := 1 << 31
## Spheres per body. 24 suits a ball or a cushion. Use more for long or lumpy shapes.
@export_range(4, 128) var proxies_per_body := 24
## Metres added round solid members. Raise it when they show through cloth. Set before add().
@export var skin := 0.0

var _members: Array[Dictionary] = []


## [param solid] is for closed, blob-like shapes. Pass false for cloth: it then collides with
## the solid members, but nothing collides with it. Two pieces of cloth never collide.
func add(soft: SoftBody3D, solid := true) -> void:
	soft.collision_mask |= proxy_layer
	if not solid:
		return
	var body := soft.get_physics_rid()
	var points: PackedVector3Array = []
	for i in soft.get_point_count():
		points.append(PhysicsServer3D.soft_body_get_point_global_position(body, i))
	var gaps: PackedFloat32Array = []
	var chosen := _spread(points, gaps)
	var radius := 0.01
	for gap in gaps:
		radius = maxf(radius, gap) # Big enough that neighbouring spheres leave no hole.
	var member := { "soft": soft, "body": body, "chosen": chosen, "radius": radius,
			"shape": PhysicsServer3D.sphere_shape_create(), "spheres": [] as Array[RID] }
	PhysicsServer3D.shape_set_data(member.shape, radius + skin)
	for i in chosen:
		var sphere := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(sphere, PhysicsServer3D.BODY_MODE_KINEMATIC)
		PhysicsServer3D.body_add_shape(sphere, member.shape)
		PhysicsServer3D.body_set_collision_layer(sphere, proxy_layer)
		PhysicsServer3D.body_set_collision_mask(sphere, 0)
		PhysicsServer3D.soft_body_add_collision_exception(body, sphere)
		member.spheres.append(sphere)
	_members.append(member)
	_place(member)
	# Enter the space only once in place, or the first step sweeps them in from the origin.
	for sphere: RID in member.spheres:
		PhysicsServer3D.body_set_space(sphere, soft.get_world_3d().space)
	soft.tree_exiting.connect(remove.bind(soft), CONNECT_ONE_SHOT)


func remove(soft: SoftBody3D) -> void:
	soft.collision_mask &= ~proxy_layer
	for member in _members.duplicate():
		if member.soft == soft:
			_members.erase(member)
			_free_member(member)


func _physics_process(_delta: float) -> void:
	for member in _members:
		_place(member)


func _exit_tree() -> void:
	for member in _members:
		_free_member(member)
	_members.clear()


## Each sphere sits just inside the surface point it follows.
func _place(member: Dictionary) -> void:
	var points: PackedVector3Array = []
	var center := Vector3.ZERO
	for i: int in member.chosen:
		points.append(PhysicsServer3D.soft_body_get_point_global_position(member.body, i))
		center += points[-1]
	center /= points.size()
	for k in points.size():
		var inside := points[k].move_toward(center, member.radius)
		PhysicsServer3D.body_set_state(member.spheres[k], PhysicsServer3D.BODY_STATE_TRANSFORM,
				Transform3D(Basis.IDENTITY, inside))


## Picks evenly spread points: each new one is the farthest from those already picked.
func _spread(points: PackedVector3Array, gaps: PackedFloat32Array) -> PackedInt32Array:
	var chosen: PackedInt32Array = [0]
	for point in points:
		gaps.append(point.distance_to(points[0]))
	while chosen.size() < proxies_per_body:
		var farthest := 0
		for i in points.size():
			if gaps[i] > gaps[farthest]:
				farthest = i
		if gaps[farthest] < 0.001:
			break
		chosen.append(farthest)
		for i in points.size():
			gaps[i] = minf(gaps[i], points[i].distance_to(points[farthest]))
	return chosen


func _free_member(member: Dictionary) -> void:
	for sphere: RID in member.spheres:
		PhysicsServer3D.free_rid(sphere)
	PhysicsServer3D.free_rid(member.shape)
