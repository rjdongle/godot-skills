class_name SoftFighter3D
extends Node3D
## Gives one character soft skin and live clothes with the PPF Cloth plugin, and wires up
## two of them to touch. It moves nothing: animation and IK pose the skeletons.
## Works with plugin version 0.1.x. Godot 4.8.
##
## var red := SoftFighter3D.dress(red_body, [red_belt_ends], [red_shorts])
## var blue := SoftFighter3D.dress(blue_body, [blue_skirt], [blue_top])
## SoftFighter3D.pair(red, blue) # On load, not when the grab begins.

var body: MeshInstance3D
var flesh: Node3D ## The PPFSoftBody3D.
var loose: Array[Node3D] = [] ## A PPFCloth3D per garment that hangs and swings.
var fitted: Array[Node3D] = [] ## A PPFCloth3D per garment that only rides on the skin.


## [param hanging] lists the innermost garment first: each one stays outside those before it.
## The node becomes a child of the body's parent, so it leaves with the character.
static func dress(body_mesh: MeshInstance3D, hanging: Array[MeshInstance3D] = [],
		tight: Array[MeshInstance3D] = []) -> SoftFighter3D:
	if not ClassDB.class_exists(&"PPFCloth3D"):
		push_error("SoftFighter3D: the PPF Cloth plugin is not loaded.")
		return null
	var fighter := SoftFighter3D.new()
	fighter.name = "SoftFighter3D"
	fighter.body = body_mesh
	body_mesh.get_parent().add_child(fighter)
	fighter.flesh = fighter._add(&"PPFSoftBody3D", body_mesh, [])
	for garment in tight:
		var node := fighter._add(&"PPFCloth3D", garment, [body_mesh])
		node.set(&"pin_mode", ClassDB.class_get_integer_constant(&"PPFCloth3D", &"PIN_ALL"))
		fighter.fitted.append(node)
	var inside: Array[MeshInstance3D] = [body_mesh]
	for garment in hanging:
		fighter.loose.append(fighter._add(&"PPFCloth3D", garment, inside))
		inside.append(garment)
	return fighter


## Lets the two touch. Changing colliders restarts the simulation, which snaps the clothes
## to the animated shape, so call it once, while nobody sees it.
static func pair(first: SoftFighter3D, second: SoftFighter3D) -> void:
	for both: Array in [[first, second], [second, first]]:
		var me: SoftFighter3D = both[0]
		var other: SoftFighter3D = both[1]
		for node: Node3D in [me.flesh] + me.loose:
			me._collide(node, [other.body])
	# Clothes against clothes: only one side gives way. When both do, they tangle.
	for node in first.loose:
		first._collide(node, second.loose.map(func(garment: Node3D) -> Node: return garment.get_node(garment.get(&"target_mesh"))))


## Keeps hanging clothes within this many metres of their animated shape. About 0.08 lets them
## recover from falls and floor work, where they otherwise stay tangled. 0 lets them swing
## freely. May change at any time; fade it from about 0.4, because a sudden small value snaps.
func hold_close(metres: float) -> void:
	for node in loose:
		node.set(&"max_distance", metres)


## After a teleport, a new round or a camera cut: clothes and skin take the animated pose.
func reset() -> void:
	for node: Node3D in [flesh] + fitted + loose:
		node.call(&"reset")


## Milliseconds per frame that the game waits for all cloth and skin in the scene.
func frame_ms() -> float:
	var stats: Dictionary = flesh.call(&"get_stats")
	return stats.get("frame_ms", 0.0)


func _add(type: StringName, mesh: MeshInstance3D, colliders: Array) -> Node3D:
	var node: Node3D = ClassDB.instantiate(type)
	add_child(node)
	_collide(node, colliders)
	node.set(&"target_mesh", node.get_path_to(mesh))
	return node


func _collide(node: Node3D, meshes: Array) -> void:
	var paths: Array[NodePath] = node.get(&"colliders")
	for mesh: Node in meshes:
		var path := node.get_path_to(mesh)
		if not paths.has(path):
			paths.append(path)
	node.set(&"colliders", paths)
