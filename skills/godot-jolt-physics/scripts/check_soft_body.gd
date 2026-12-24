extends SceneTree
## Finds SoftBody3D setups that fail silently. Run from the project root:
##   godot --headless --path . -s path/to/check_soft_body.gd -- res://level.tscn
## Exit code 1 when a problem is found. Nodes built in _ready() are included.

var _problems := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var paths := OS.get_cmdline_user_args()
	if paths.is_empty():
		print("usage: godot --headless --path . -s check_soft_body.gd -- res://scene.tscn [...]")
		quit(2)
		return
	if ProjectSettings.get_setting("physics/3d/physics_engine") != "Jolt Physics":
		_problem("project.godot", "physics/3d/physics_engine is not \"Jolt Physics\". DEFAULT means Godot Physics")
	for path in paths:
		var packed := load(path) as PackedScene
		if packed == null:
			_problem(path, "not a scene")
			continue
		var scene := packed.instantiate()
		# Before the tree: a soft body resets its own transform when it enters.
		_scan(scene, scene, Transform3D.IDENTITY, false)
		root.add_child(scene)
		await process_frame
		_scan(scene, scene, Transform3D.IDENTITY, true)
		scene.queue_free()
		await process_frame
	print("%d problem(s)" % _problems)
	quit(1 if _problems else 0)


func _scan(node: Node, scene: Node, above: Transform3D, in_tree: bool) -> void:
	var where := str(scene.get_path_to(node))
	var here := above * (node as Node3D).transform if node is Node3D else above
	if not in_tree:
		if node is SoftBody3D and not here.basis.get_scale().is_equal_approx(Vector3.ONE):
			_problem(where, "is scaled by %s. Jolt drops the scale. Bake it into the mesh" % here.basis.get_scale())
	elif node is SoftBody3D:
		_check_soft(node, where)
	elif node is AnimatableBody3D and node.sync_to_physics and _follows_bone(node):
		_problem(where, "sync_to_physics is on under a BoneAttachment3D, so the body stays behind. Turn it off")
	for child in node.get_children():
		_scan(child, scene, here, in_tree)


func _check_soft(soft: SoftBody3D, where: String) -> void:
	if soft.mesh == null or soft.mesh.get_surface_count() == 0:
		_problem(where, "has no mesh")
		return
	if soft.mesh.get_surface_count() > 1:
		_problem(where, "only the first of %d mesh surfaces is simulated and drawn" % soft.mesh.get_surface_count())
	var arrays := soft.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_INDEX] == null:
		_problem(where, "the mesh has no index array. Run SurfaceTool.index() on it")
		return
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var edges := {} # Welded by position, as Jolt does.
	var volume := 0.0
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		if a == b or b == c or c == a:
			continue
		volume -= a.dot(b.cross(c)) / 6.0 # Godot winds front faces clockwise.
		for pair: Array in [[a, b], [b, c], [c, a]]:
			var key: Array = pair if pair[0] < pair[1] else [pair[1], pair[0]]
			edges[key] = edges.get(key, 0) + 1
	var longest := 0.0
	var open := false
	for key: Array in edges:
		longest = maxf(longest, key[0].distance_to(key[1]))
		open = open or edges[key] == 1
	if soft.pressure_coefficient > 0.0 and open:
		_problem(where, "has pressure but the mesh is not closed, so it flies off or does nothing")
	elif soft.pressure_coefficient > 0.0 and volume <= 0.0:
		_problem(where, "has pressure but the faces point inward, so the pressure does nothing")
	if soft.linear_stiffness <= 0.0:
		_problem(where, "linear_stiffness 0 divides by zero. Use 0.01 or more")
	if soft.simulation_precision < 5:
		_problem(where, "simulation_precision below 5 tends to collapse")
	if soft.collision_mask == 0 and soft.collision_layer == 0:
		_problem(where, "collision layer and mask are both 0, so it touches nothing")
	print("info %s: longest edge %.3f m, so colliders under about %.3f m radius slip through" % [where, longest, longest])


func _follows_bone(node: Node) -> bool:
	while node != null:
		if node is BoneAttachment3D:
			return true
		node = node.get_parent()
	return false


func _problem(where: String, what: String) -> void:
	_problems += 1
	print("PROBLEM %s: %s" % [where, what])
