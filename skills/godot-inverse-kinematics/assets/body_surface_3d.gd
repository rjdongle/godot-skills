class_name BodySurface3D
extends RefCounted
## The skin (and clothes) of a character, in skeleton rest space, so contact points can
## sit on the real surface for any body shape. Build it once per character model: it reads
## the whole mesh. Godot 4.8.

const TORSO: PackedStringArray = ["Hips", "Spine", "Chest", "UpperChest", "LeftShoulder", "RightShoulder"]

var skeleton: Skeleton3D
var points: PackedVector3Array = [] ## Triangle corners in rest space.
var bones: PackedInt32Array = [] ## Main bone of each triangle in [member points].
var _mesh := TriangleMesh.new()
var _pivot := -1


## Only triangles that mainly follow [param bone_names] are kept, so rays toward the back
## are not stopped by arms or long hair. Skip meshes such as hair with [param ignore].
static func create(skel: Skeleton3D, bone_names := TORSO, ignore: Array[MeshInstance3D] = []) -> BodySurface3D:
	var surface := BodySurface3D.new()
	surface.skeleton = skel
	var keep := {}
	for bone_name in bone_names:
		keep[skel.find_bone(bone_name)] = true
	for node in skel.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh != null and instance.skin != null and not ignore.has(instance):
			surface._add_mesh(instance, keep)
	if surface.points.is_empty():
		push_warning("BodySurface3D: no skinned triangles found on those bones")
	else:
		surface._mesh.create_from_faces(surface.points)
	return surface


## First surface hit by a ray in rest space: { position, normal }, or empty on a miss.
func project(from: Vector3, direction: Vector3) -> Dictionary:
	return {} if points.is_empty() else _mesh.intersect_ray(from, direction.normalized())


## Like project(), but samples a palm-sized patch: the slope is averaged so the hand lies
## flat, and a single ray slipping through a seam or an open hem cannot misplace it.
func project_palm(from: Vector3, direction: Vector3, patch := 0.03) -> Dictionary:
	direction = direction.normalized()
	var side := direction.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	var up := side.cross(direction).normalized()
	var depths: Array[float] = []
	var normal := Vector3.ZERO
	for offset: Vector3 in [Vector3.ZERO, side, -side, up, -up]:
		var hit := project(from + offset * patch, direction)
		if not hit.is_empty():
			depths.append((hit.position - from).dot(direction))
			normal -= hit.normal * signf(direction.dot(hit.normal))
	if depths.size() < 3:
		return {}
	depths.sort()
	return { "position": from + direction * depths[depths.size() / 2], "normal": normal.normalized() }


## How far the surface reaches along [param direction], measured from the skeleton origin
## between two heights. For example extent(1.0, 1.3, Vector3.BACK) is how deep the chest is
## in front. Rest space; multiply by the skeleton's scale for metres.
func extent(low: float, high: float, direction: Vector3) -> float:
	var farthest := -INF
	for i in range(0, points.size(), 3):
		var middle := (points[i] + points[i + 1] + points[i + 2]) / 3.0
		if middle.y >= low and middle.y <= high:
			for k in 3:
				farthest = maxf(farthest, points[i + k].dot(direction))
	return farthest if farthest > -INF else 0.0


## Average radius of a limb segment: how far the skin is from the line between two bones,
## around [param along] (0 at the first bone, 1 at the second). Rest space.
func thickness(from_bone: String, to_bone: String, along := 0.5) -> float:
	var from := skeleton.get_bone_global_rest(skeleton.find_bone(from_bone)).origin
	var line := skeleton.get_bone_global_rest(skeleton.find_bone(to_bone)).origin - from
	var total := 0.0
	var count := 0
	for point in points:
		var t := (point - from).dot(line) / line.length_squared()
		if absf(t - along) < 0.15:
			total += point.distance_to(from + line * t)
			count += 1
	return total / count if count > 0 else 0.0


## Signed distance in metres from a world point to the torso, measured level and outward from
## the body's axis: negative is inside. INF above or below the torso. Uses the current pose,
## so call it where animated poses are readable. The chest bone stands for the whole torso.
func clearance(world_point: Vector3) -> float:
	if _pivot < 0:
		for bone_name: String in ["Chest", "Spine", "Hips"]:
			_pivot = skeleton.find_bone(bone_name) if _pivot < 0 else _pivot
	var to_world := skeleton.global_transform * skeleton.get_bone_global_pose(_pivot) \
			* skeleton.get_bone_global_rest(_pivot).affine_inverse()
	var point := to_world.affine_inverse() * world_point
	var axis := Vector3(0.0, point.y, skeleton.get_bone_global_rest(_pivot).origin.z)
	var outward := point - axis
	if outward.is_zero_approx():
		return -1.0
	var hit := project(axis + outward.normalized() * 2.0, -outward)
	if hit.is_empty():
		return INF
	return (outward.length() - axis.distance_to(hit.position)) * to_world.basis.get_scale().x


func _add_mesh(instance: MeshInstance3D, keep: Dictionary) -> void:
	var skin := instance.skin
	var bind_bones: PackedInt32Array = []
	for i in skin.get_bind_count():
		var bind_name := skin.get_bind_name(i)
		bind_bones.append(skeleton.find_bone(bind_name) if bind_name != &"" else skin.get_bind_bone(i))
	# Vertices are stored in mesh space. Any bind maps them to rest space.
	var to_rest := skeleton.get_bone_global_rest(bind_bones[0]) * skin.get_bind_pose(0)
	for s in instance.mesh.get_surface_count():
		var arrays := instance.mesh.surface_get_arrays(s)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_INDEX] == null:
			continue
		var influences: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per_vertex := influences.size() / vertices.size()
		var main: PackedInt32Array = []
		main.resize(vertices.size())
		for v in vertices.size():
			var best := v * per_vertex
			for k in range(best + 1, (v + 1) * per_vertex):
				if weights[k] > weights[best]:
					best = k
			main[v] = bind_bones[influences[best]]
			vertices[v] = to_rest * vertices[v]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			if keep.has(main[indices[i]]):
				for k in 3:
					points.append(vertices[indices[i + k]])
				bones.append(main[indices[i]])
