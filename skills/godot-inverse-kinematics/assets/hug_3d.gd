class_name Hug3D
extends RefCounted
## Sets up a hug that fits both bodies: how far apart to stand, which arms go over and
## under, and where each hand rests on the partner's back. Reads the real meshes through
## BodySurface3D, so different builds and heights need no hand-tuned offsets. Godot 4.8.
##
## var hug := Hug3D.new(skeleton_a, skeleton_b)      # heavy: do it on load, then reuse
## contact = hug.prepare(self)                       # a stays put; move b to hug.partner_transform()
## contact.begin(0.6)

const CELL := 0.02 ## Metres, for the front-of-body depth maps.
const FRONT: PackedStringArray = ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head",
		"LeftShoulder", "RightShoulder"]

var sidestep := 0.1 ## Sideways offset, so the heads pass each other.
var lean := deg_to_rad(7.0) ## Upper body toward the partner.
var side_lean := deg_to_rad(4.0) ## Upper body to its own right, away from the partner's head.
var head_tilt := deg_to_rad(10.0)
var head_turn := deg_to_rad(25.0) ## Face past the partner's shoulder.
var arm_radius := 0.035 ## Metres the forearm's centre keeps from the partner's clothes.
var squeeze := 0.01 ## Metres the clothes may press together.
var max_stretch := 0.93 ## Straighter arms look stiff.
var distance := 0.0 ## Between the two skeleton origins. Set by the constructor.
var first_contact := 0.0 ## Height in metres where the bodies touch first.

var a: Skeleton3D
var b: Skeleton3D
var back_a: BodySurface3D
var back_b: BodySurface3D
var _front_a: BodySurface3D
var _front_b: BodySurface3D
var _limbs := {}


## [param ignore] lists meshes that may overlap freely, usually hair.
func _init(skeleton_a: Skeleton3D, skeleton_b: Skeleton3D, ignore: Array[MeshInstance3D] = []) -> void:
	a = skeleton_a
	b = skeleton_b
	back_a = BodySurface3D.create(a, BodySurface3D.TORSO, ignore)
	back_b = BodySurface3D.create(b, BodySurface3D.TORSO, ignore)
	_front_a = BodySurface3D.create(a, FRONT, ignore)
	_front_b = BodySurface3D.create(b, FRONT, ignore)
	for side: String in ["Left", "Right"]:
		_limbs["a" + side] = IKLimb3D.create_arm(a, side)
		_limbs["b" + side] = IKLimb3D.create_arm(b, side)
	measure()


## Call again after changing any of the settings above.
func measure() -> void:
	var map_a := _front_map(_front_a)
	var map_b := _front_map(_front_b)
	distance = 0.0
	for cell: Vector2i in map_a:
		# b faces a, so its left and right are mirrored, and it is shifted sideways.
		var other := Vector2i(roundi(sidestep / CELL) - cell.x, cell.y)
		if map_b.has(other):
			var needed: float = map_a[cell] + map_b[other]
			if needed > distance:
				distance = needed
				first_contact = cell.y * CELL
	distance -= squeeze


## Where b must stand, facing a, with feet on a's floor level. World space.
func partner_transform() -> Transform3D:
	var stand := a.global_transform.orthonormalized()
	return stand * Transform3D(Basis(Vector3.UP, PI), Vector3(sidestep, 0.0, distance))


## Builds the contact for bodies standing [member distance] apart. Add no other goals to it.
func prepare(parent: Node) -> CharacterContact3D:
	var contact := CharacterContact3D.new()
	parent.add_child(contact)
	for skel: Skeleton3D in [a, b]:
		# Both lean to their own right, which moves the two heads apart.
		contact.add_posture(skel, "Spine", _torso_rotation())
		contact.add_posture(skel, "Neck", _head_rotation())
	# The taller character's arms go over, the shorter one's go under.
	var a_over := _shoulder_height(a) >= _shoulder_height(b)
	# Each arm avoids the partner's arms as placed so far, so a second pass lets the
	# first two arms react to the last two.
	var spots := {}
	for round in 2:
		for key: String in (["a", "b"] if a_over else ["b", "a"]):
			for side: String in ["Left", "Right"]:
				var body := back_b if key == "a" else back_a
				var others: Array = []
				for other: String in spots:
					if not other.begins_with(key):
						others.append(spots[other].arm)
				var found := _best_spot(_limbs[key + side], body, (key == "a") == a_over, others)
				if not found.is_empty():
					spots[key + side] = found
	for key: String in _limbs:
		if not spots.has(key):
			push_warning("Hug3D: no reachable spot for hand %s. Bodies too far apart?" % key)
			continue
		var spot: Dictionary = spots[key]
		var target := b if key.begins_with("a") else a
		contact.add_touch(_limbs[key], target, _bone_at(target, spot.position.y),
				spot.position, spot.normal, spot.fingers, spot.pole)
	return contact


## Tries spots across the back with several elbow directions. Prefers the spot that wraps
## farthest while the arm goes around the partner's torso instead of through it.
func _best_spot(limb: IKLimb3D, body: BodySurface3D, over: bool, others: Array) -> Dictionary:
	var own := limb.skeleton
	var out := 1.0 if limb.is_left() else -1.0
	# Facing each other, a right hand lands on the partner's left (+X) half.
	var x_sign := out * -1.0
	var place := _other_to_own(own, body.skeleton)
	var to_partner := place.affine_inverse()
	var scale := own.global_basis.get_scale().x
	var shoulder := _leaned(own, own.get_bone_global_rest(limb.root_bone).origin)
	var middle := own.get_bone_global_rest(limb.middle_bone).origin
	var upper := own.get_bone_global_rest(limb.root_bone).origin.distance_to(middle)
	var lower := middle.distance_to(own.get_bone_global_rest(limb.end_bone).origin)
	var fingers := Vector3(-x_sign, 0.3 if over else 0.15, 0.0)
	var target := body.skeleton
	var low := target.get_bone_global_rest(target.find_bone("Spine")).origin.y
	var high := target.get_bone_global_rest(target.find_bone("UpperChest")).origin.y
	var best := {}
	var best_score := -INF
	for candidate in 3 * 13:
		var level := candidate / 13 # Three heights.
		var step := candidate % 13 - 3 # From past the spine out to the near side.
		var height := lerpf(low, high, (1.0 + 0.12 * level) if over else (0.5 - 0.15 * level))
		var hit := body.project_palm(Vector3(x_sign * step * 0.015, height, -1.0), Vector3.BACK)
		if hit.is_empty():
			continue
		# The hand's own frame leans with the partner's torso.
		var basis := Basis(_torso_rotation()) * CharacterContact3D.palm_basis(fingers, -hit.normal)
		var goal := (place * Transform3D(basis, _leaned(body.skeleton, hit.position))).orthonormalized()
		var wrist := goal * limb.palm.orthonormalized().affine_inverse().origin
		var reach := shoulder.distance_to(wrist)
		if reach > (upper + lower) * max_stretch:
			continue
		var axis := (wrist - shoulder) / reach
		var along := (upper * upper - lower * lower + reach * reach) / (2.0 * reach)
		var bend := sqrt(maxf(upper * upper - along * along, 0.0))
		for degrees in range(-90, 91, 15): # Elbow from straight down, through outward, to up.
			var angle := deg_to_rad(degrees)
			var pole := Vector3(cos(angle) * out, sin(angle), 0.0) * (upper + lower)
			var side := (pole - axis * pole.dot(axis)).normalized()
			var elbow := shoulder + axis * along + side * bend
			var clearance := INF
			for i in 8: # The last part of the forearm touches the back on purpose.
				var on_arm := elbow.lerp(wrist, i / 9.0)
				clearance = minf(clearance, _clearance(body, to_partner * on_arm) * scale)
			var arm: PackedVector3Array = [shoulder, elbow, wrist]
			var arm_gap := INF
			for other: PackedVector3Array in others:
				for i in 2:
					for j in 2:
						var near := Geometry3D.get_closest_points_between_segments(
								arm[i], arm[i + 1], place * other[j], place * other[j + 1])
						arm_gap = minf(arm_gap, near[0].distance_to(near[1]) * scale)
			# Going through a body or an arm is worst, then come wrapping far and relaxed elbows.
			var score := minf(clearance - arm_radius, 0.0) * 100.0 \
					+ minf(arm_gap - 2.0 * arm_radius, 0.0) * 60.0 \
					- step * 0.1 - absf(angle - deg_to_rad(-15.0)) * 0.15
			if score > best_score:
				best_score = score
				best = { "position": hit.position, "normal": hit.normal, "fingers": fingers,
						"pole": pole, "arm": arm }
	return best


## Distance from a point (partner's leaned space) to the torso, measured level and outward
## from the body's axis. Negative inside.
func _clearance(body: BodySurface3D, point: Vector3) -> float:
	var skel := body.skeleton
	var pivot := skel.get_bone_global_rest(skel.find_bone("Spine")).origin
	var p := point
	if point.y > pivot.y:
		p = pivot + _torso_rotation().inverse() * (point - pivot)
	var axis := Vector3(0.0, p.y, 0.04)
	var outward := p - axis
	if outward.is_zero_approx():
		return -1.0
	var hit := body.project(axis + outward.normalized(), -outward)
	return INF if hit.is_empty() else outward.length() - axis.distance_to(hit.position)


func _torso_rotation() -> Quaternion:
	return Quaternion(Vector3.BACK, side_lean) * Quaternion(Vector3.RIGHT, lean)


func _head_rotation() -> Quaternion:
	return Quaternion(Vector3.BACK, head_tilt) * Quaternion(Vector3.UP, -head_turn)


## Maps the partner's skeleton space into [param own]'s, for the hugging stance.
func _other_to_own(own: Skeleton3D, other: Skeleton3D) -> Transform3D:
	var own_scale := own.global_basis.get_scale().x
	var ratio := other.global_basis.get_scale().x / own_scale
	return Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * ratio),
			Vector3(sidestep, 0.0, distance) / own_scale)


## Deepest point toward +Z in each cell of the leaned body, in metres.
func _front_map(surface: BodySurface3D) -> Dictionary:
	var skel := surface.skeleton
	var scale := skel.global_basis.get_scale().x
	var head := [skel.find_bone("Head"), skel.find_bone("Neck")]
	var neck := skel.get_bone_global_rest(skel.find_bone("Neck")).origin
	var map := {}
	for i in range(0, surface.points.size(), 3):
		var tilt := head.has(surface.bones[i / 3])
		var corners: Array[Vector3] = []
		for k in 3:
			var p := surface.points[i + k]
			if tilt:
				p = neck + _head_rotation() * (p - neck)
			corners.append(_leaned(skel, p) * scale)
		corners.append((corners[0] + corners[1] + corners[2]) / 3.0)
		for p in corners:
			var cell := Vector2i(roundi(p.x / CELL), roundi(p.y / CELL))
			map[cell] = maxf(map.get(cell, -INF), p.z)
	return map


func _leaned(skel: Skeleton3D, point: Vector3) -> Vector3:
	var pivot := skel.get_bone_global_rest(skel.find_bone("Spine")).origin
	return point if point.y < pivot.y else pivot + _torso_rotation() * (point - pivot)


func _bone_at(skel: Skeleton3D, height: float) -> String:
	var best := "Spine"
	for bone_name: String in ["Spine", "Chest", "UpperChest"]:
		var bone := skel.find_bone(bone_name)
		if bone >= 0 and skel.get_bone_global_rest(bone).origin.y <= height + 0.001:
			best = bone_name
	return best


func _shoulder_height(skel: Skeleton3D) -> float:
	return (skel.global_basis * skel.get_bone_global_rest(skel.find_bone("LeftUpperArm")).origin).y
