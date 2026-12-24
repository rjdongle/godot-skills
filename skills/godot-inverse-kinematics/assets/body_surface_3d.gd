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


## Average radius of a limb segment: how far the skin (or sleeve) that follows
## [param from_bone] is from the line between two bones, around [param along] (0 at the first
## bone, 1 at the second). Rest space.
func thickness(from_bone: String, to_bone: String, along := 0.5) -> float:
	var bone := skeleton.find_bone(from_bone)
	var from := skeleton.get_bone_global_rest(bone).origin
	var line := skeleton.get_bone_global_rest(skeleton.find_bone(to_bone)).origin - from
	var total := 0.0
	var count := 0
	for i in points.size():
		if bones[i / 3] != bone:
			continue
		var t := (points[i] - from).dot(line) / line.length_squared()
		if absf(t - along) < 0.15:
			total += points[i].distance_to(from + line * t)
			count += 1
	return total / count if count > 0 else 0.0


## Replaces the guessed thickness of IKLimb3D objects with the real one, once. Reads the
## mesh on every call, so pass all limbs of a character together.
static func measure_limbs(limbs: Array, ignore: Array[MeshInstance3D] = []) -> void:
	limbs = limbs.filter(func(limb: RefCounted) -> bool: return not limb.measured)
	if limbs.is_empty():
		return
	var names: PackedStringArray = []
	var skel: Skeleton3D = limbs[0].skeleton
	for limb: RefCounted in limbs:
		names.append(skel.get_bone_name(limb.root_bone))
		names.append(skel.get_bone_name(limb.middle_bone))
	var surface := create(skel, names, ignore)
	for limb: RefCounted in limbs:
		var chain: Array[String] = []
		for bone: int in [limb.root_bone, limb.middle_bone, limb.end_bone]:
			chain.append(skel.get_bone_name(bone))
		for i in 4:
			var radius := surface.thickness(chain[i / 2], chain[i / 2 + 1], 0.25 + 0.5 * (i % 2))
			if radius > 0.0:
				limb.radii[i] = radius
		limb.measured = true


## Signed distance in metres from a world point to the torso, measured level and outward from
## the body's axis: negative is inside. INF above or below the torso. Uses the current pose,
## so call it where animated poses are readable.
func clearance(world_point: Vector3) -> float:
	# The hips and the chest can bend apart: use the one whose half of the torso is level.
	var chest := skeleton.find_bone("Chest")
	var waist := skeleton.find_bone("Spine")
	var bone := chest if chest >= 0 else waist
	var point := _to_rest(bone) * world_point
	if waist >= 0 and point.y < skeleton.get_bone_global_rest(waist).origin.y:
		bone = skeleton.find_bone("Hips")
		point = _to_rest(bone) * world_point
	var axis := Vector3(0.0, point.y, skeleton.get_bone_global_rest(bone).origin.z)
	var outward := point - axis
	if outward.is_zero_approx():
		return -1.0
	var hit := project(axis + outward.normalized() * 2.0, -outward)
	if hit.is_empty():
		return INF
	return (outward.length() - axis.distance_to(hit.position)) * skeleton.global_basis.get_scale().x


## Every [param step]th triangle corner in world space, in the current pose.
func posed_points(step := 1) -> PackedVector3Array:
	var to_world := {}
	var posed: PackedVector3Array = []
	for i in range(0, points.size(), 3 * step):
		var bone := bones[i / 3]
		if not to_world.has(bone):
			to_world[bone] = _to_rest(bone).affine_inverse()
		posed.append(to_world[bone] * points[i])
	return posed


func _to_rest(bone: int) -> Transform3D:
	return (skeleton.global_transform * skeleton.get_bone_global_pose(bone)
			* skeleton.get_bone_global_rest(bone).affine_inverse()).affine_inverse()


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
