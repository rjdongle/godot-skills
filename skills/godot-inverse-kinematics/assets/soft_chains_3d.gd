class_name SoftChains3D
extends SkeletonModifier3D
## Swings hair and clothing bones, then pushes them clear of the character's own limbs and of
## another character's arms, legs, head and torso. Works on any bone chains.
## Requires ik_limb_3d.gd and body_surface_3d.gd, and humanoid bone names for the bodies.
## Godot 4.8.
##
## var soft := SoftChains3D.attach(skeleton) # Finds hair, skirt, cape... bones by name.
## soft.avoid(partner_skeleton) # For the time they are close. stop_avoiding() ends it.
##
## The swing is a normal SpringBoneSimulator3D per kind, found in [member springs]. Its own
## collision shapes only test the end of each bone against shapes on the same skeleton, so
## this modifier does the collisions instead: whole bone segments, the gaps between skirt
## panels, and the measured limbs of both characters.

const HAIR_WORDS: PackedStringArray = ["hair", "ponytail", "braid", "bangs", "scarf", "ribbon"]
const CLOTH_WORDS: PackedStringArray = ["skirt", "kilt", "dress", "coat", "cape", "cloak", "robe"]
const _TURN := 24 # Directions stored around the torso.

@export var stiffness := 1.0 ## How fast the shape returns. Set before adding chains.
@export_range(0.0, 1.0) var drag := 0.6 ## Higher stops swinging sooner. Set before adding chains.
@export_range(0.0, 1.0) var gravity := 1.0 ## How far hair hangs down again when the head tilts.
@export_range(0.0, 1.0) var cloth_gravity := 0.8 ## The same for cloth, against following the legs.
@export var hair_radius := 0.02 ## Metres kept between a strand's bones and a limb.
@export var cloth_radius := 0.012
## Shorter strands, such as bangs, bend at most 45 degrees for an obstacle. They cannot drape
## over an arm, and clipping a little looks better than hair standing on end.
@export var short_length := 0.25
@export var settle_time := 0.06 ## Seconds to glide on or off a limb instead of popping.


## One line of bones from the head or the hips to a tip.
class Chain extends RefCounted:
	var bones: PackedInt32Array = []
	var tip := Vector3.ZERO ## End of the last bone, in that bone's space.
	var radius := 0.0
	var cloth := false
	var length := 0.0 ## Metres.
	var outward := Vector3.ZERO ## Cloth: the side of the hips it hangs on, rest space.
	var front := Vector3.ZERO ## Cloth: that side now, after following the legs. World space.
	var left := 0.5 ## Cloth: how much it follows the left leg.
	var gaps: PackedFloat32Array = [] ## Room to the own torso in the rest pose, per joint.
	var sides: PackedVector3Array = [] ## Level direction from the torso's axis to each joint, at rest.
	var snug: Array[PackedFloat32Array] = [] ## How deep each segment is modelled into each own tube.
	var bases: Array[Basis] = []
	var goal: PackedVector3Array = [] ## Joints before collisions, world space.
	var joints: PackedVector3Array = [] ## Joints after collisions, world space.
	var pushed: PackedVector3Array = [] ## Last frame's difference, in the parent bone's space.
	var shift: PackedVector3Array = [] ## The same, smoothed. This is what gets written.


## The surface between two neighbouring chains, which a limb could slip through.
class Link extends RefCounted:
	var a: Chain
	var b: Chain
	var rows: Array[Vector2i] = [] ## Joints of a and b that sit side by side.
	var snug: Array[PackedFloat32Array] = [] ## Like Chain.snug, for the line in the middle.


## A character to stay clear of: limbs as tapered tubes, the torso as a measured outline.
class Body extends RefCounted:
	var skeleton: Skeleton3D
	var limbs: Array[IKLimb3D] = []
	var ends: PackedInt32Array = [] ## Finger or toe bone per limb, or -1.
	var halves: PackedInt32Array = [] ## Hips and chest bone.
	var waist := 0.0
	var low := 0.0
	var high := 0.0
	var outline: PackedFloat32Array = [] ## Torso radius by height band and direction.
	var head := -1
	var head_center := Vector3.ZERO
	var head_radius := 0.0
	# Posed, world space: [from, to, from radius, to radius, may lie on the back, index if own].
	var tubes: Array[Array] = []
	var to_rest: Array[Transform3D] = []
	var scale := 1.0


var chains: Array[Chain] = []
var springs: Array[SpringBoneSimulator3D] = [] ## Hair, then cloth, when present.
var _own: Body
var _others: Array[Body] = []
var _links: Array[Link] = []


## Adds a SoftChains3D with every hair and clothing chain found by bone name. For other
## names, pass your own word lists, or call new(), add_child() and the add functions.
static func attach(skel: Skeleton3D, hair_words := HAIR_WORDS, cloth_words := CLOTH_WORDS) -> SoftChains3D:
	var soft := SoftChains3D.new()
	soft.name = "SoftChains"
	skel.add_child(soft)
	var hair := find_roots(skel, hair_words)
	var cloth := find_roots(skel, cloth_words)
	if hair.is_empty() and cloth.is_empty():
		push_warning("SoftChains3D: no hair or clothing bones found. A mesh without them can only move rigidly.")
	if not hair.is_empty():
		soft.add_strands(hair)
	if not cloth.is_empty():
		soft.add_sheet(cloth)
	return soft


## First bone of every chain whose name contains one of [param words]. A branch starts a new chain.
static func find_roots(skel: Skeleton3D, words: PackedStringArray) -> PackedStringArray:
	var roots: PackedStringArray = []
	for bone in skel.get_bone_count():
		var parent := skel.get_bone_parent(bone)
		if _matches(skel, bone, words) and (parent < 0 or not _matches(skel, parent, words)
				or skel.get_bone_children(parent)[0] != bone):
			roots.append(skel.get_bone_name(bone))
	return roots


## Chains that move on their own: hair, ribbons, tails. Pass the first bone of each.
func add_strands(roots: PackedStringArray, radius := hair_radius) -> void:
	_add_chains(roots, radius, false)


## Panels around the body that form one surface: skirt, coat, cape. They also follow the
## legs, and the cloth between two panels is kept clear too.
func add_sheet(roots: PackedStringArray, radius := cloth_radius) -> void:
	_add_chains(roots, radius, true)


## Keeps every chain clear of another character until stop_avoiding(). Pass its
## BodySurface3D when you already have one: measuring reads the whole mesh.
func avoid(other: Skeleton3D, surface: BodySurface3D = null) -> void:
	for body in _others:
		if body.skeleton == other:
			return
	var body := _measure(other, surface)
	_others.append(body)
	# Each skeleton solves on its own. This is the first moment its final pose can be read.
	other.skeleton_updated.connect(_read_pose.bind(body))


func stop_avoiding(other: Skeleton3D) -> void:
	for body in _others.duplicate():
		if body.skeleton == other:
			_others.erase(body)
			if is_instance_valid(other):
				other.skeleton_updated.disconnect(_read_pose.bind(body))


## Call after a teleport or a cut, so nothing whips across the screen.
func reset() -> void:
	for spring in springs:
		spring.reset()
	for chain in chains:
		chain.pushed.fill(Vector3.ZERO)
		chain.shift.fill(Vector3.ZERO)


func _process(_delta: float) -> void:
	# Modifiers run top to bottom, and IK limbs may be created later. Stay below them.
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	for i in range(skeleton.get_child_count() - 1, get_index(), -1):
		var node := skeleton.get_child(i)
		if node is SkeletonModifier3D and not node is SoftChains3D:
			for spring in springs:
				skeleton.move_child(spring, -1)
			skeleton.move_child(self, -1)
			break


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or chains.is_empty():
		return
	_read_pose(_own)
	for i in range(_others.size() - 1, -1, -1):
		if not is_instance_valid(_others[i].skeleton):
			_others.remove_at(i)
	var tubes: Array[Array] = []
	var blend := 1.0 if settle_time <= 0.0 else 1.0 - exp(-delta / settle_time)
	for chain in chains:
		_read_chain(chain, 1.0 - blend)
		tubes.append(_near_tubes(chain))
	for step in 3:
		for i in chains.size():
			_clear_chain(chains[i], tubes[i])
		if step < 2:
			for link in _links:
				_clear_between(link, tubes[chains.find(link.a)])
	for chain in chains:
		if not chain.cloth and chain.length < short_length:
			_limit_bend(chain)
		_write_chain(chain, blend)


func _add_chains(roots: PackedStringArray, radius: float, cloth: bool) -> void:
	var skeleton := get_skeleton()
	if _own == null:
		_own = _measure(skeleton, null)
	var spring := SpringBoneSimulator3D.new()
	spring.name = "ClothSprings" if cloth else "HairSprings"
	for root in roots:
		var bone := skeleton.find_bone(root)
		if bone < 0:
			push_error("SoftChains3D: no bone named " + root)
			continue
		var chain := Chain.new()
		chain.radius = radius
		chain.cloth = cloth
		while bone >= 0:
			chain.bones.append(bone)
			var children := skeleton.get_bone_children(bone)
			bone = children[0] if not children.is_empty() else -1
		_finish_chain(skeleton, chain)
		chains.append(chain)
		# The swing.
		var i := spring.setting_count
		spring.setting_count = i + 1
		spring.set_root_bone(i, chain.bones[0])
		spring.set_end_bone(i, chain.bones[-1])
		spring.set_extend_end_bone(i, true)
		spring.set_end_bone_direction(i, SkeletonModifier3D.BONE_DIRECTION_FROM_PARENT)
		spring.set_end_bone_length(i, chain.tip.length())
		spring.set_stiffness(i, stiffness)
		spring.set_drag(i, drag)
	if spring.setting_count == 0:
		spring.free()
		return
	skeleton.add_child(spring)
	skeleton.move_child(spring, get_index())
	springs.append(spring)
	_find_links()


func _finish_chain(skeleton: Skeleton3D, chain: Chain) -> void:
	var last := skeleton.get_bone_global_rest(chain.bones[-1])
	if chain.bones.size() > 1:
		var before := skeleton.get_bone_global_rest(chain.bones[-2]).origin
		chain.tip = last.basis.inverse() * (last.origin - before)
	else:
		chain.tip = Vector3.UP * 0.1 # Bones of one-bone chains point along +Y.
	var points := _rest_joints(chain)
	for i in range(1, points.size()):
		chain.length += points[i].distance_to(points[i - 1]) * skeleton.global_basis.get_scale().x
	for point in points:
		chain.gaps.append(_rest_gap(_own, point))
		chain.sides.append(Vector3(point.x, 0.0, point.z - _axis_z(_own, point.y)).normalized())
	chain.pushed.resize(points.size())
	chain.shift.resize(points.size())
	chain.snug = _snug(points, chain.radius)
	if chain.cloth:
		var parent := skeleton.get_bone_parent(chain.bones[0])
		var hip := skeleton.get_bone_global_rest(parent).origin if parent >= 0 else Vector3.ZERO
		chain.outward = ((points[-1] - hip) * Vector3(1.0, 0.0, 1.0)).normalized()
		var leg := skeleton.find_bone("LeftUpperLeg")
		var width := skeleton.get_bone_global_rest(leg).origin.x if leg >= 0 else 0.1
		chain.left = clampf(0.5 + 0.5 * points[-1].x / width, 0.0, 1.0)


func _rest_joints(chain: Chain) -> PackedVector3Array:
	var skeleton := get_skeleton()
	var points: PackedVector3Array = []
	for bone in chain.bones:
		points.append(skeleton.get_bone_global_rest(bone).origin)
	points.append(skeleton.get_bone_global_rest(chain.bones[-1]) * chain.tip)
	return points


func _snug(points: PackedVector3Array, radius: float) -> Array[PackedFloat32Array]:
	var result: Array[PackedFloat32Array] = []
	for i in range(1, points.size()):
		var depths: PackedFloat32Array = []
		for tube in _rest_tubes(_own):
			var closest := Geometry3D.get_closest_points_between_segments(points[i - 1], points[i], tube[0], tube[1])
			depths.append(maxf(radius + maxf(tube[2], tube[3]) - closest[0].distance_to(closest[1]), 0.0))
		result.append(depths)
	return result


## Two chains are neighbours when the mesh between them is skinned to both.
func _find_links() -> void:
	_links.clear()
	var skeleton := get_skeleton()
	var owner_of := {}
	for i in chains.size():
		for bone in chains[i].bones:
			owner_of[bone] = i
	var shared := {}
	for node in skeleton.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null or instance.skin == null:
			continue
		var owners: PackedInt32Array = []
		for i in instance.skin.get_bind_count():
			var bind_name := instance.skin.get_bind_name(i)
			var bone := skeleton.find_bone(bind_name) if bind_name != &"" else instance.skin.get_bind_bone(i)
			owners.append(owner_of.get(bone, -1))
		if owners.count(-1) == owners.size():
			continue
		for surface in instance.mesh.get_surface_count():
			_count_shared(instance.mesh.surface_get_arrays(surface), owners, shared)
	for pair: Vector2i in shared:
		if shared[pair] >= 4:
			_links.append(_link(chains[pair.x], chains[pair.y]))


func _count_shared(arrays: Array, owners: PackedInt32Array, shared: Dictionary) -> void:
	if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_INDEX] == null:
		return
	var influences: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	var per_vertex := influences.size() / count
	var main: PackedInt32Array = []
	for v in count:
		var best := -1
		var most := 0.15
		for k in range(v * per_vertex, (v + 1) * per_vertex):
			var chain := owners[influences[k]]
			if chain < 0 or weights[k] < 0.15:
				continue
			if best >= 0 and best != chain:
				var pair := Vector2i(mini(best, chain), maxi(best, chain))
				shared[pair] = shared.get(pair, 0) + 1
			if weights[k] >= most:
				best = chain
				most = weights[k]
		main.append(best)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		for k in 3:
			var one := main[indices[i + k]]
			var two := main[indices[i + (k + 1) % 3]]
			if one >= 0 and two >= 0 and one != two:
				var pair := Vector2i(mini(one, two), maxi(one, two))
				shared[pair] = shared.get(pair, 0) + 1


func _link(a: Chain, b: Chain) -> Link:
	var link := Link.new()
	link.a = a
	link.b = b
	var points_a := _rest_joints(a)
	var points_b := _rest_joints(b)
	var middle: PackedVector3Array = []
	for i in points_a.size():
		var nearest := 0
		for k in points_b.size():
			if points_a[i].distance_to(points_b[k]) < points_a[i].distance_to(points_b[nearest]):
				nearest = k
		if link.rows.is_empty() or nearest > link.rows[-1].y:
			link.rows.append(Vector2i(i, nearest))
			middle.append((points_a[i] + points_b[nearest]) * 0.5)
	link.snug = _snug(middle, a.radius)
	return link


func _read_chain(chain: Chain, keep: float) -> void:
	var skeleton := get_skeleton()
	var to_world := skeleton.global_transform
	chain.goal.clear()
	chain.bases.clear()
	for bone in chain.bones:
		var pose := to_world * skeleton.get_bone_global_pose(bone)
		chain.goal.append(pose.origin)
		chain.bases.append(pose.basis)
	chain.goal.append(chain.goal[-1] + chain.bases[-1] * chain.tip)
	if chain.cloth:
		var modelled := chain.goal.duplicate()
		var turn := _leg_turn(chain)
		for i in range(1, chain.goal.size()):
			chain.goal[i] = chain.goal[0] + turn * (chain.goal[i] - chain.goal[0])
		for i in chain.bases.size():
			chain.bases[i] = Basis(turn) * chain.bases[i]
		chain.front = turn * (_turn(skeleton.get_bone_parent(chain.bones[0])) * chain.outward)
		_hang(chain, modelled, cloth_gravity)
	else:
		_hang(chain, chain.goal.duplicate(), gravity)
	# Start near last frame's answer, so a strand stays on the side of an arm it is already on.
	var frame := _frame(chain)
	chain.joints = chain.goal.duplicate()
	for i in range(1, chain.joints.size()):
		chain.joints[i] += frame * chain.pushed[i] * keep


## Everything was modelled on an upright body. Turns each segment toward the direction it would
## have there, in full from the third joint on. Gravity in the springs would curl a strand
## instead, because each joint only knows its parent.
func _hang(chain: Chain, modelled: PackedVector3Array, amount: float) -> void:
	if amount <= 0.0:
		return
	var down := _turn(get_skeleton().get_bone_parent(chain.bones[0])) * Vector3.DOWN
	var upright := Quaternion(down, Vector3.DOWN)
	var before := chain.goal.duplicate()
	for i in chain.bases.size():
		var line := before[i + 1] - before[i]
		var hanging := upright * (modelled[i + 1] - modelled[i])
		var turn := Quaternion.IDENTITY.slerp(Quaternion(line.normalized(), hanging.normalized()),
				amount * minf((i + 1) / 3.0, 1.0))
		chain.goal[i + 1] = chain.goal[i] + turn * line
		chain.bases[i] = Basis(turn) * chain.bases[i]


## Orientation of the bone a chain hangs from, without scale.
func _frame(chain: Chain) -> Basis:
	var skeleton := get_skeleton()
	var parent := skeleton.get_bone_parent(chain.bones[0])
	if parent < 0:
		return skeleton.global_basis.orthonormalized()
	return (skeleton.global_basis * skeleton.get_bone_global_pose(parent).basis).orthonormalized()


## Cloth moves with a leg that swings toward it, and hangs when the leg swings away.
func _leg_turn(chain: Chain) -> Quaternion:
	var skeleton := get_skeleton()
	var hips := _turn(skeleton.get_bone_parent(chain.bones[0]))
	var total := Quaternion.IDENTITY
	for side: String in ["Left", "Right"]:
		var weight := chain.left if side == "Left" else 1.0 - chain.left
		var upper := skeleton.find_bone(side + "UpperLeg")
		var lower := skeleton.find_bone(side + "LowerLeg")
		if weight <= 0.0 or upper < 0 or lower < 0:
			continue
		var rest := (skeleton.get_bone_global_rest(lower).origin
				- skeleton.get_bone_global_rest(upper).origin).normalized()
		var posed := hips.inverse() * (skeleton.global_basis * (skeleton.get_bone_global_pose(lower).origin
				- skeleton.get_bone_global_pose(upper).origin)).normalized()
		var swing := (posed - rest) * Vector3(1.0, 0.0, 1.0)
		var toward := clampf(swing.normalized().dot(chain.outward), 0.0, 1.0)
		var turn := hips * Quaternion(rest, posed) * hips.inverse()
		total = Quaternion.IDENTITY.slerp(turn, weight * toward) * total
	return total.normalized()


## Tubes that this chain can touch at all.
func _near_tubes(chain: Chain) -> Array[Array]:
	var reach := chain.radius
	for i in range(1, chain.goal.size()):
		reach += chain.goal[i].distance_to(chain.goal[i - 1])
	var near: Array[Array] = []
	for body: Body in _others + [_own]:
		for tube in body.tubes:
			var closest := Geometry3D.get_closest_point_to_segment(chain.goal[0], tube[0], tube[1])
			if closest.distance_to(chain.goal[0]) < reach + maxf(tube[2], tube[3]):
				near.append(tube)
	return near


func _clear_chain(chain: Chain, tubes: Array[Array]) -> void:
	for i in range(1, chain.goal.size()):
		var from := chain.joints[i - 1]
		var size := chain.goal[i].distance_to(chain.goal[i - 1])
		# Aim at the free position, so the chain drapes over an obstacle and hangs on.
		var tail := from + from.direction_to(chain.joints[i]) * size
		for tube in tubes:
			var snug := chain.snug[i - 1][tube[5]] if tube.size() > 5 else 0.0
			tail += _push(from, tail, tube, chain.radius - snug, chain)
			tail = from + from.direction_to(tail) * size
		for body in _others:
			# Pressed between two bodies there is nowhere to go, and nobody can see it.
			var gap := _clearance(body, tail)
			if gap < chain.radius:
				var space := smoothstep(chain.radius, chain.radius * 3.0, gap + _clearance(_own, tail))
				tail += _outward(body, tail) * (chain.radius - gap) * space
				tail = from + from.direction_to(tail) * size
		tail += _own_torso_push(tail, chain, i)
		tail = from + from.direction_to(tail) * size
		chain.joints[i] = tail


func _clear_between(link: Link, tubes: Array[Array]) -> void:
	for i in range(1, link.rows.size()):
		var row := link.rows[i]
		var above := link.rows[i - 1]
		var from := (link.a.joints[above.x] + link.b.joints[above.y]) * 0.5
		var tail := (link.a.joints[row.x] + link.b.joints[row.y]) * 0.5
		var push := Vector3.ZERO
		for tube in tubes:
			var snug := link.snug[i - 1][tube[5]] if tube.size() > 5 else 0.0
			push += _push(from, tail + push, tube, link.a.radius - snug, link.a)
		link.a.joints[row.x] += push
		link.b.joints[row.y] += push


func _limit_bend(chain: Chain) -> void:
	for i in range(1, chain.goal.size()):
		var free := chain.goal[i] - chain.goal[i - 1]
		var bent := free.normalized().angle_to(chain.joints[i] - chain.goal[i - 1])
		if bent > deg_to_rad(45.0):
			chain.joints[i] = chain.goal[i - 1] + free.slerp(
					(chain.joints[i] - chain.goal[i - 1]).normalized() * free.length(), deg_to_rad(45.0) / bent)


## How far the end of a segment has to move for the segment to clear a tube.
func _push(from: Vector3, tail: Vector3, tube: Array, radius: float, chain: Chain) -> Vector3:
	var closest := Geometry3D.get_closest_points_between_segments(from, tail, tube[0], tube[1])
	var axis: Vector3 = tube[1] - tube[0]
	var along := clampf((closest[1] - tube[0]).dot(axis) / maxf(axis.length_squared(), 0.000001), 0.0, 1.0)
	var room := lerpf(tube[2], tube[3], along) + radius
	var away := closest[0] - closest[1]
	if away.length() >= room:
		return Vector3.ZERO
	var direction := away.normalized()
	# Which side to pass on. Cloth stays in front of its own legs. Hair goes over an arm that
	# lies on this body, because there is no room below it. Faded in, so nothing flickers.
	var side := Vector3.ZERO
	var need := 1.0
	if chain.cloth and not tube[4] and tube.size() > 5:
		side = chain.front
	elif not chain.cloth and tube[4]:
		need = smoothstep(room + 3.0 * radius, room + radius, _clearance(_own, closest[1], true))
		side = _outward(_own, closest[1], true) if need > 0.0 else Vector3.ZERO
	if side != Vector3.ZERO:
		need *= smoothstep(0.6, 0.0, direction.dot(side))
		direction = (direction * (1.0 - need) + side * need).normalized()
	# Along that direction, how far to the skin of the tube.
	var ahead := away.dot(direction)
	var depth := sqrt(maxf(ahead * ahead + room * room - away.length_squared(), 0.0)) - ahead
	var share := from.distance_to(closest[0]) / maxf(from.distance_to(tail), 0.0001)
	return direction * depth / maxf(share, 0.5)


func _write_chain(chain: Chain, blend: float) -> void:
	var skeleton := get_skeleton()
	var parent := skeleton.get_bone_parent(chain.bones[0])
	var frame := _frame(chain)
	var above := skeleton.global_basis
	if parent >= 0:
		above *= skeleton.get_bone_global_pose(parent).basis
	var origin := chain.goal[0]
	for i in chain.bones.size():
		var wanted := frame.inverse() * (chain.joints[i + 1] - chain.goal[i + 1])
		chain.pushed[i + 1] = wanted
		chain.shift[i + 1] = chain.shift[i + 1].lerp(wanted, blend)
		var line := chain.goal[i + 1] - chain.goal[i]
		var direction := origin.direction_to(chain.goal[i + 1] + frame * chain.shift[i + 1])
		var basis := Basis(Quaternion(line.normalized(), direction)) * chain.bases[i]
		skeleton.set_bone_pose_rotation(chain.bones[i],
				(above.inverse() * basis).orthonormalized().get_rotation_quaternion())
		above = basis
		origin += direction * line.length()


func _measure(skel: Skeleton3D, surface: BodySurface3D) -> Body:
	var body := Body.new()
	body.skeleton = skel
	for side: String in ["Left", "Right"]:
		if skel.find_bone(side + "Hand") >= 0:
			body.limbs.append(IKLimb3D.arm_of(skel, side))
			body.ends.append(skel.find_bone(side + "MiddleDistal"))
		if skel.find_bone(side + "Foot") >= 0:
			body.limbs.append(IKLimb3D.leg_of(skel, side))
			body.ends.append(skel.find_bone(side + "Toes"))
	BodySurface3D.measure_limbs(body.limbs)
	var chest := skel.find_bone("Chest")
	var spine := skel.find_bone("Spine")
	body.halves = [skel.find_bone("Hips"), chest if chest >= 0 else spine]
	body.waist = skel.get_bone_global_rest(spine).origin.y if spine >= 0 else 0.0
	if body.halves[0] >= 0 and body.halves[1] >= 0:
		if surface == null:
			surface = BodySurface3D.create(skel)
		if not surface.points.is_empty():
			_trace(body, surface)
	# The head, without hair that has its own bones.
	body.head = skel.find_bone("Head")
	if body.head >= 0:
		var skull := BodySurface3D.create(skel, ["Head"])
		if not skull.points.is_empty():
			var box := AABB(skull.points[0], Vector3.ZERO)
			for point in skull.points:
				box = box.expand(point)
			body.head_center = skel.get_bone_global_rest(body.head).affine_inverse() * box.get_center()
			body.head_radius = (box.size.x + box.size.z) * 0.25
	return body


## Stores the torso as an outline, so each test is a lookup instead of a ray.
func _trace(body: Body, surface: BodySurface3D) -> void:
	body.low = INF
	body.high = -INF
	for point in surface.points:
		body.low = minf(body.low, point.y)
		body.high = maxf(body.high, point.y)
	for band in 16:
		var y := lerpf(body.low, body.high, (band + 0.5) / 16.0)
		var axis := Vector3(0.0, y, _axis_z(body, y))
		for k in _TURN:
			var outward := Vector3(sin(k * TAU / _TURN), 0.0, cos(k * TAU / _TURN))
			var hit := surface.project(axis + outward * 2.0, -outward)
			body.outline.append(0.0 if hit.is_empty() else maxf((hit.position - axis).dot(outward), 0.0))
		_fill_holes(body.outline, band * _TURN)


## Rays miss at sleeves and open hems. Bridge those directions from their neighbours.
func _fill_holes(outline: PackedFloat32Array, start: int) -> void:
	var row := outline.slice(start)
	if row.count(0.0) > _TURN * 0.7:
		return
	for k in _TURN:
		if row[k] > 0.0:
			continue
		var before := 1
		var after := 1
		while row[(k - before + _TURN) % _TURN] <= 0.0:
			before += 1
		while row[(k + after) % _TURN] <= 0.0:
			after += 1
		outline[start + k] = lerpf(row[(k - before + _TURN) % _TURN], row[(k + after) % _TURN],
				float(before) / (before + after))


func _axis_z(body: Body, height: float) -> float:
	if body.halves[0] < 0 or body.halves[1] < 0:
		return 0.0 # No humanoid torso. The chains still swing and avoid others.
	return body.skeleton.get_bone_global_rest(body.halves[0 if height < body.waist else 1]).origin.z


## The same tubes as _read_pose() for the character itself, in rest space.
func _rest_tubes(body: Body) -> Array[Array]:
	var skel := body.skeleton
	var tubes: Array[Array] = []
	for i in body.limbs.size():
		var limb := body.limbs[i]
		var root := skel.get_bone_global_rest(limb.root_bone).origin
		var middle := skel.get_bone_global_rest(limb.middle_bone).origin
		var end := skel.get_bone_global_rest(limb.end_bone).origin
		tubes.append([root.lerp(middle, 0.25), middle, limb.radii[0], limb.radii[1]])
		tubes.append([middle, end, limb.radii[2], limb.radii[3]])
		if body.ends[i] >= 0:
			tubes.append([end, skel.get_bone_global_rest(body.ends[i]).origin, limb.radii[3] * 0.7, limb.radii[3] * 0.4])
	return tubes


func _read_pose(body: Body) -> void:
	var skel := body.skeleton
	var to_world := skel.global_transform
	body.scale = to_world.basis.get_scale().x
	body.to_rest.clear()
	for bone in body.halves:
		body.to_rest.append((to_world * skel.get_bone_global_pose(bone)
				* skel.get_bone_global_rest(bone).affine_inverse()).affine_inverse() if bone >= 0 else Transform3D())
	body.tubes.clear()
	for i in body.limbs.size():
		var limb := body.limbs[i]
		var root := to_world * skel.get_bone_global_pose(limb.root_bone).origin
		var middle := to_world * skel.get_bone_global_pose(limb.middle_bone).origin
		var end := to_world * skel.get_bone_global_pose(limb.end_bone).origin
		var arm := limb.palm != Transform3D.IDENTITY
		# The first quarter belongs to the shoulder or the hips. A round end there is too big.
		body.tubes.append([root.lerp(middle, 0.25), middle, limb.radius_at(0.25), limb.radius_at(0.9), arm])
		body.tubes.append([middle, end, limb.radius_at(1.1), limb.radius_at(2.0), arm])
		if body.ends[i] >= 0:
			var tip := to_world * skel.get_bone_global_pose(body.ends[i]).origin
			body.tubes.append([end, tip, limb.radius_at(2.0) * 0.7, limb.radius_at(2.0) * 0.4, arm])
	if body == _own:
		for i in body.tubes.size():
			body.tubes[i].append(i)
	if body.head_radius > 0.0:
		var center := to_world * (skel.get_bone_global_pose(body.head) * body.head_center)
		if body != _own:
			body.tubes.append([center, center + Vector3.UP * 0.001, body.head_radius * body.scale,
					body.head_radius * body.scale, false])


## Point in the rest space of the half of the torso it is level with.
func _in_rest(body: Body, point: Vector3) -> Vector3:
	var rest := body.to_rest[1] * point
	return rest if rest.y >= body.waist else body.to_rest[0] * point


## Distance in metres to the torso, negative inside. INF above and below it, or with
## [param neck] measured from a rough neck and head above it.
func _clearance(body: Body, point: Vector3, neck := false) -> float:
	if body.outline.is_empty() or body.to_rest.is_empty():
		return INF
	var rest := _in_rest(body, point)
	if neck and rest.y > body.high - 0.03:
		return (Vector2(rest.x, rest.z - _axis_z(body, rest.y)).length() - body.head_radius * 0.7) * body.scale
	return _rest_gap(body, rest) * body.scale


func _rest_gap(body: Body, rest: Vector3) -> float:
	if body.outline.is_empty() or rest.y < body.low or rest.y > body.high:
		return INF
	var flat := Vector2(rest.x, rest.z - _axis_z(body, rest.y))
	var band := clampf((rest.y - body.low) / (body.high - body.low) * 16.0 - 0.5, 0.0, 14.999)
	var turn := fposmod(atan2(flat.x, flat.y) / TAU * _TURN, _TURN)
	var k := int(turn) % _TURN
	var edges: PackedFloat32Array = []
	for row in 2:
		var line := (int(band) + row) * _TURN
		edges.append(lerpf(body.outline[line + k], body.outline[line + (k + 1) % _TURN], turn - int(turn)))
	if edges[0] <= 0.0 or edges[1] <= 0.0: # Nothing was measured above or below.
		edges.fill(maxf(edges[0], edges[1]))
	var edge := lerpf(edges[0], edges[1], fmod(band, 1.0))
	return flat.length() - edge if edge > 0.0 else INF


## Level direction out of the torso, in world space. Zero above and below it.
func _outward(body: Body, point: Vector3, neck := false) -> Vector3:
	if body.outline.is_empty() or body.to_rest.is_empty():
		return Vector3.ZERO
	var rest := _in_rest(body, point)
	if rest.y < body.low or (rest.y > body.high and not neck):
		return Vector3.ZERO
	var half := 1 if (body.to_rest[1] * point).y >= body.waist else 0
	var flat := Vector3(rest.x, 0.0, rest.z - _axis_z(body, rest.y))
	return (body.to_rest[half].basis.inverse() * flat).normalized()


## Out of the character's own torso, toward the side where this joint was modelled. The nearest
## way out would let back hair slide off to either shoulder, and change its mind.
func _own_torso_push(point: Vector3, chain: Chain, joint: int) -> Vector3:
	# The modelled distance leaves room for the thickness of the hair.
	var room := minf(chain.radius * 3.0, chain.gaps[joint])
	var gap := _clearance(_own, point)
	if gap >= room:
		return Vector3.ZERO
	var half := 1 if (_own.to_rest[1] * point).y >= _own.waist else 0
	var side := (_own.to_rest[half].basis.inverse() * chain.sides[joint]).normalized()
	var moved := point
	for step in 4:
		moved += side * (room - gap + 0.002)
		gap = _clearance(_own, moved)
		if gap >= room:
			break
	return moved + _outward(_own, moved) * maxf(room - gap, 0.0) - point


## How far a bone has turned from its rest pose, in world space.
func _turn(bone: int) -> Quaternion:
	var skeleton := get_skeleton()
	if bone < 0:
		return skeleton.global_basis.get_rotation_quaternion()
	return (skeleton.global_basis * skeleton.get_bone_global_pose(bone).basis
			* skeleton.get_bone_global_rest(bone).basis.inverse()).get_rotation_quaternion()


static func _matches(skel: Skeleton3D, bone: int, words: PackedStringArray) -> bool:
	var bone_name := skel.get_bone_name(bone).to_lower()
	for word in words:
		if bone_name.contains(word):
			return true
	return false
