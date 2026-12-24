extends SceneTree
## Finds IK setups that fail silently. Run from the project root:
##   godot --headless --path . -s path/to/check_ik.gd -- res://player.tscn
## Exit code 1 when a problem is found. Nodes built in _ready() are included.

var _problems := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var paths := OS.get_cmdline_user_args()
	if paths.is_empty():
		print("usage: godot --headless --path . -s check_ik.gd -- res://scene.tscn [...]")
		quit(2)
		return
	for path in paths:
		var packed := load(path) as PackedScene
		if packed == null:
			_problem(path, "not a scene")
			continue
		var scene := packed.instantiate()
		root.add_child(scene)
		await process_frame
		_scan(scene, scene)
		scene.queue_free()
		await process_frame
	print("%d problem(s)" % _problems)
	quit(1 if _problems else 0)


func _scan(node: Node, scene: Node) -> void:
	var where := str(scene.get_path_to(node))
	if node.is_class("SkeletonIK3D"):
		_problem(where, "SkeletonIK3D is deprecated. Use TwoBoneIK3D, or FABRIK3D/CCDIK3D for chains")
	if node is SkeletonModifier3D and node.get_skeleton() == null:
		_problem(where, "a SkeletonModifier3D must be a direct child of its Skeleton3D")
	elif node is TwoBoneIK3D:
		_check_two_bone(node, where)
	elif node is IterateIK3D:
		_check_iterate(node, where)
	elif node is Skeleton2D:
		_check_2d(node, where)
	for child in node.get_children():
		_scan(child, scene)


func _check_two_bone(ik: TwoBoneIK3D, where: String) -> void:
	if ik.setting_count == 0:
		_problem(where, "setting_count is 0, so there is nothing to solve")
	for i in ik.setting_count:
		var at := "%s[%d]" % [where, i]
		if ik.get_root_bone(i) < 0 or ik.get_middle_bone(i) < 0 \
				or (ik.get_end_bone(i) < 0 and not ik.is_using_virtual_end(i)):
			_problem(at, "root, middle or end bone not found in the skeleton")
		_check_target(ik, ik.get_target_node(i), at, "target")
		_check_target(ik, ik.get_pole_node(i), at, "pole (required: without it nothing solves)")
		if ik.get_pole_direction(i) == SkeletonModifier3D.SECONDARY_DIRECTION_NONE:
			_problem(at, "pole direction is NONE, so the forearm or shin will twist")


func _check_iterate(ik: IterateIK3D, where: String) -> void:
	for i in ik.setting_count:
		var at := "%s[%d]" % [where, i]
		if ik.get_joint_count(i) == 0:
			_problem(at, "empty joint list: check root and end bone names")
		_check_target(ik, ik.get_target_node(i), at, "target")
	var per_frame := rad_to_deg(ik.angular_delta_limit) * ik.max_iterations
	if ik.deterministic and per_frame < 90.0:
		_problem(where, "deterministic allows only %.0f degrees in total, so it stops short of the target. Raise max_iterations and angular_delta_limit" % per_frame)


func _check_2d(skeleton: Skeleton2D, where: String) -> void:
	var stack := skeleton.get_modification_stack()
	if stack == null:
		return
	if not stack.enabled:
		_problem(where, "modification stack is disabled")
	var players := skeleton.owner.find_children("*", "AnimationMixer", true, false) if skeleton.owner else []
	for player: Node in players:
		var runs_after := player.process_priority > skeleton.process_priority \
				or (player.process_priority == skeleton.process_priority and player.is_greater_than(skeleton))
		if runs_after:
			_problem(where, "%s runs after this Skeleton2D and overwrites its IK. Give the skeleton a higher process_priority" % player.name)


func _check_target(from: Node, path: NodePath, where: String, what: String) -> void:
	if path.is_empty() or from.get_node_or_null(path) == null:
		_problem(where, "missing " + what)


func _problem(where: String, what: String) -> void:
	_problems += 1
	print("PROBLEM %s: %s" % [where, what])
