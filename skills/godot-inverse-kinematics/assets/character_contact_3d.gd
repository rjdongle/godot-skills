class_name CharacterContact3D
extends Node
## Drives physical contact between two characters: palms meeting, a palm on a body, a hand
## gripping a limb, a forearm blocking a limb, and one character moving with the other.
## Requires ik_limb_3d.gd. Godot 4.8.
##
## Every add_*() call returns a [CharacterContact3D.Part]. Tween its amount between 0 and 1
## to add or drop that part while the rest holds. Two parts on one limb cross-fade, so a
## hand can move from one hold to the next.
##
## Why this is a separate node: each Skeleton3D solves on its own, so if A's hand
## targets B's solved hand while B's targets A's, both chase last frame's pose.
## This node runs after all animation but before any modifier (modifiers are
## deferred), reads both ANIMATED poses, and gives both characters goals computed
## from the same data. No feedback loop, no one-frame lag, any tree order.

signal reached ## Blend-in finished: play the sound, start the dialogue.
signal broken ## Someone moved out of range. The release has already started.
signal finished ## Blend-out finished and the limbs are back to pure animation.

enum Meet { HANDSHAKE, HIGH_FIVE }

@export var approach_distance := 0.08 ## Palms close this gap during the blend-in.
@export var max_stretch := 1.02 ## Release when an arm would need more than this.
@export var break_grace := 0.2 ## Seconds out of range before releasing.
@export var shake_height := 0.03 ## Metres. HANDSHAKE only.
@export var shake_speed := 2.2 ## Shakes per second.
## Set false before end() to leave riders where they are, for example lying on the mat.
@export var return_riders := true

## One ingredient of a contact.
class Part extends RefCounted:
	var amount := 1.0 ## 0 is off, 1 is fully on. Multiplied by the contact's weight.
	var limbs: Array[IKLimb3D] = []
	var solve: Callable ## Returns [[limb, world palm frame, world pole position or null], ...]
	var watch: Array = [] ## The contact aborts when one of these objects is freed.
	## Optional elbow or knee pole, relative to the shoulder or hip, in the limb's skeleton space.
	var pole := Vector3.ZERO
	## Places on the body or limb that fit() may choose from, best first, and the chosen one.
	var spots: Array = []
	var spot := 0
	var body: Skeleton3D ## What a touch rests on.
	var held: IKLimb3D ## What a grip or block meets.
	# Postures and rides.
	var skeleton: Skeleton3D
	var bone := -1
	var rotation := Quaternion.IDENTITY
	var offset := Vector3.ZERO
	var rider: Node3D
	var place := Transform3D.IDENTITY ## Rides: where the rider goes. Can be changed any time.
	var _to_bone := Transform3D.IDENTITY
	var _side := 0.0


var weight := 0.0
var _goals: Array[Part] = []
var _postures: Array[Part] = []
var _rides: Array[Part] = []
var _limbs: Array[IKLimb3D] = []
var _poles := {} # Limb: pole position before this contact, in skeleton space.
var _written := {} # [skeleton, bone]: what the last frame wrote, and the pose under it.
var _homes := {} # Rider: where it came from, relative to the carrier if there is one.
var _tween: Tween
var _time := 0.0
var _out_of_range := 0.0
var _active := false


func _init() -> void:
	process_priority = 1000 # After AnimationPlayer/AnimationTree and gameplay code.


## Two palms meet at one shared point that neither character owns.
func add_palm_meet(limb_a: IKLimb3D, limb_b: IKLimb3D, style: Meet) -> Part:
	return _add_goal_part([limb_a, limb_b], _solve_meet.bind(limb_a, limb_b, style))


## Two palms meet in a frame you compute. [param frame] takes no arguments and returns limb_a's
## palm in world space: origin at the shared point, +Y along the fingers, +Z out of the palm.
## limb_b gets the same point facing back, with its fingers turned by [param twist] around the
## palm axis (0: fingers side by side, PI: pointing opposite ways).
func add_meet(limb_a: IKLimb3D, limb_b: IKLimb3D, frame: Callable, twist := 0.0) -> Part:
	return _add_goal_part([limb_a, limb_b], func() -> Array:
		var a: Transform3D = frame.call()
		var b := Basis(a.basis.z, twist) * Basis(-a.basis.x, a.basis.y, -a.basis.z)
		return [[limb_a, a, null], [limb_b, Transform3D(b, a.origin), null]])


## Any goal you can compute. [param frame] takes no arguments and returns the palm in world
## space. It runs after all animation: read bones with IKLimb3D.animated_bone(), and other
## IK limbs of this contact with joints(), if they were added earlier.
func add_goal(limb: IKLimb3D, frame: Callable) -> Part:
	return _add_goal_part([limb], func() -> Array: return [[limb, frame.call(), null]])


## Rotates and moves a bone while the contact lasts, for example the spine into a hug.
## [param rotation] and [param offset] are in skeleton space. This edits the pose before the
## goals are computed, so both characters reach for where the bodies really are. A modifier
## would be too late for that.
func add_posture(skeleton: Skeleton3D, bone_name: String, rotation: Quaternion,
		offset := Vector3.ZERO) -> Part:
	var bone := _bone(skeleton, bone_name)
	if bone < 0:
		return null
	var part := Part.new()
	part.skeleton = skeleton
	part.bone = bone
	part.rotation = rotation
	part.offset = offset
	_postures.append(part)
	return part


## A palm rests on the other character's body. [param point], [param normal] and
## [param fingers] are in the touched skeleton's space, measured at its rest pose:
## the skin point, the outward surface direction, and where the fingers lie.
## [param pole] optionally moves the elbow's pole, relative to the shoulder, in the
## reaching skeleton's space.
func add_touch(limb: IKLimb3D, body: Skeleton3D, bone_name: String,
		point: Vector3, normal: Vector3, fingers: Vector3, pole := Vector3.ZERO) -> Part:
	var bone := _bone(body, bone_name)
	if bone < 0:
		return null
	var local := body.get_bone_global_rest(bone).affine_inverse() \
			* Transform3D(palm_basis(fingers, -normal), point)
	var part := _add_goal_part([limb], Callable())
	part.spots = [local]
	part.body = body
	part.pole = pole
	var weak: WeakRef = weakref(part) # A Part must not keep itself alive.
	part.solve = func() -> Array:
		var self_part: Part = weak.get_ref()
		var goal: Transform3D = IKLimb3D.animated_bone(body, bone) * self_part.spots[self_part.spot]
		return [[limb, goal.orthonormalized(), null]]
	part.watch.append(body)
	return part


## Like add_touch(), with the spot found on the real mesh: a ray from [param from] along
## [param direction], in rest space. [param surface] is a BodySurface3D of the touched body.
## fit() may move the hand when the first spot is out of reach: up to [param slide] away, and
## up to [param wrap] radians round the body, for hands that come from behind the back.
func add_skin_touch(limb: IKLimb3D, surface: RefCounted, bone_name: String, from: Vector3,
		direction: Vector3, fingers: Vector3, slide := Vector3.ZERO, wrap := 0.0) -> Part:
	var part: Part = null
	var body: Skeleton3D = surface.skeleton
	var steps := 1 if slide == Vector3.ZERO and wrap == 0.0 else 8
	for i in steps:
		var share := i / 7.0
		var turn := Quaternion(Vector3.UP, wrap * share)
		var hit: Dictionary = surface.project_palm(turn * (from + slide * share), turn * direction)
		if hit.is_empty():
			continue
		if part == null:
			part = add_touch(limb, body, bone_name, hit.position, hit.normal, turn * fingers)
			if part == null:
				return null
		else:
			part.spots.append(body.get_bone_global_rest(body.find_bone(bone_name)).affine_inverse() \
					* Transform3D(palm_basis(turn * fingers, -hit.normal), hit.position))
	if part == null:
		push_error("CharacterContact3D: no skin found near %s of %s" % [bone_name, body.name])
	return part


## A hand closes around the other character's arm or leg. [param along] runs from 0 at the
## shoulder or hip, through 1 at the elbow or knee, to 2 at the wrist or ankle.
## [param radius] is the held limb's thickness in metres; 0 uses the limb's own [member IKLimb3D.radii].
## [param side] is the side of the limb the palm sits on, in the gripping skeleton's space;
## zero means the side nearest the gripping shoulder.
## [param slide] lets fit() move the grip along the limb by up to that much, and [param roll]
## radians around it either way. Use a roll of 0 when the side matters, such as under a knee.
## If this contact also moves the held limb, add that goal first.
func add_grip(limb: IKLimb3D, held: IKLimb3D, along := 1.8, radius := 0.0,
		side := Vector3.ZERO, slide := 0.0, roll := 0.7) -> Part:
	var part := _add_goal_part([limb], Callable())
	for step in (1 if slide == 0.0 else 7):
		for turn: float in ([0.0] if slide == 0.0 or roll == 0.0 else [0.0, -roll, roll]):
			part.spots.append(Vector2(along + slide * step / 6.0, turn))
	part.solve = _solve_grip.bind(weakref(part), limb, radius, side)
	part.held = held
	part.watch.append(held.skeleton)
	return part


## A forearm (or shin) stops the other character's arm or leg. [param at] is the place on the
## blocking limb and [param along] the place on the strike, both counted as in add_grip().
## [param guard] is where the blocking hand points, in the blocking skeleton's space; zero
## picks up and inward, crossing the strike. [param radius] is both thicknesses added.
func add_block(limb: IKLimb3D, strike: IKLimb3D, at := 1.7, along := 1.6,
		guard := Vector3.ZERO, radius := 0.0) -> Part:
	var part := _add_goal_part([limb], _solve_block.bind(limb, strike, at, along, guard, radius))
	part.held = strike
	part.watch.append(strike.skeleton)
	return part


## Keeps a foot (or hand) exactly where the animation has it when begin() is called, while
## the body leans, sinks or shifts above it.
func add_plant(limb: IKLimb3D) -> Part:
	var part := _add_goal_part([limb], Callable())
	var weak: WeakRef = weakref(part)
	part.solve = func() -> Array:
		return [[limb, (weak.get_ref() as Part).place * limb.palm, null]]
	part.rider = limb.target # Marks the part for begin().
	return part


## Moves a whole character with the other one: carried, led in a dance, thrown.
## [param place] is the rider's place in the carrier's skeleton space, at rest pose. With an
## empty [param bone_name] the rider follows the carrier's root and ignores its sway.
## Without a [param carrier], place is in world space.
## Turn off the rider's own movement code and collision first.
func add_ride(rider: Node3D, carrier: Skeleton3D, bone_name: String, place: Transform3D) -> Part:
	var part := Part.new()
	part.rider = rider
	part.skeleton = carrier
	part.place = place
	part.watch = [rider] if carrier == null else [rider, carrier]
	if carrier and bone_name != "":
		part.bone = _bone(carrier, bone_name)
		if part.bone < 0:
			return null
		part._to_bone = carrier.get_bone_global_rest(part.bone).affine_inverse()
	_rides.append(part)
	return part


## Fades one part in or out while the contact goes on.
func fade(part: Part, amount: float, duration := 0.3) -> Tween:
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(part, "amount", amount, maxf(duration, 0.001))
	return tween


## How far the worst limb must stretch once the contact holds: 1.0 is fully straight.
## Check it before begin(), and step the characters closer while it is above ~0.95.
func required_stretch() -> float:
	return _in_held_stance(_worst_stretch)


## Optional, after the parts are added: picks elbow directions, and hand spots where a slide
## is allowed, that keep the arms out of both torsos, both heads, each other and
## [param obstacles] (limbs that take no part, such as legs). It reduces overlap; it cannot
## remove it when there is no free path. [param surfaces] are BodySurface3D objects.
## Takes tens of milliseconds per arm, so do it once, when nothing moves fast.
func fit(surfaces: Array, obstacles: Array[IKLimb3D] = []) -> void:
	_in_held_stance(func() -> float:
		for pass_index in 2: # The first arms get to react to the last ones.
			for part in _goals:
				if part.limbs.size() == 1 and part.amount > 0.0 and not part.spots.is_empty():
					_fit_part(part, surfaces, obstacles)
		return 0.0)


## Moves a rider along [param direction] (world space, away from the other body) until the two
## torsos only just touch, and changes the ride's place to match. It starts 20 cm closer, so
## it closes gaps too. Returns the metres moved.
## [param limbs] are arms and legs of either character that must stay clear too.
func settle(ride: Part, direction: Vector3, rider_body: RefCounted, other_body: RefCounted,
		press := 0.01, limbs: Array[IKLimb3D] = []) -> float:
	return _in_held_stance(func() -> float:
		var points: PackedVector3Array = rider_body.posed_points(
				maxi(rider_body.bones.size() / 500, 1))
		var moved := -0.2
		for i in 40:
			var deepest := 0.0
			for point in points:
				var gap: float = other_body.clearance(point + direction * moved)
				for limb in limbs:
					if limb.skeleton != rider_body.skeleton:
						gap = minf(gap, _limb_gap(point + direction * moved, 0.0, limb))
				deepest = minf(deepest, gap)
			for limb in limbs:
				if limb.skeleton == rider_body.skeleton:
					var joints := limb.joints()
					for k in 8:
						var along := 0.2 + k * 0.25
						var on_limb := joints[int(along)].lerp(joints[int(along) + 1], along - int(along))
						deepest = minf(deepest, other_body.clearance(on_limb + direction * moved)
								- limb.radius_at(along))
						for other in limbs:
							if other.skeleton != limb.skeleton:
								deepest = minf(deepest, _limb_gap(on_limb + direction * moved,
										limb.radius_at(along), other))
			if deepest > -press - 0.001:
				break
			moved += maxf(-deepest - press, 0.004)
		var step := direction * moved
		if ride.skeleton:
			var frame := ride.skeleton.global_transform
			if ride.bone >= 0:
				frame = IKLimb3D.animated_bone(ride.skeleton, ride.bone) * ride._to_bone
			step = frame.basis.inverse() * step
		ride.place.origin += step
		return moved)


## Moves riders until every limb of the contact can reach. [param directions] maps each ride
## part to a world direction, usually toward the other character. Returns the metres moved.
## After fit(), call fit() again if this moved anything.
func close_in(directions: Dictionary, stretch := 0.92, farthest := 0.4) -> float:
	return _in_held_stance(func() -> float:
		var moved := 0.0
		while _worst_stretch() > stretch and moved < farthest:
			moved += 0.01
			for ride: Part in directions:
				var frame := _carrier_frame(ride)
				ride.place.origin += frame.basis.inverse() * (directions[ride] as Vector3) * 0.01
			_pose_bodies()
			_update_goals()
		return moved)


func _fit_part(part: Part, surfaces: Array, obstacles: Array[IKLimb3D]) -> void:
	var limb := part.limbs[0]
	var to_skeleton := limb.skeleton.global_transform.affine_inverse()
	var shoulder := limb.shoulder_position()
	var length := limb.length_at_rest()
	var others := obstacles.duplicate()
	for other in _limbs:
		if other != limb and not others.has(other) and other.influence > 0.0:
			others.append(other)
	var preferred := part.pole if part.pole != Vector3.ZERO \
			else (_poles[limb] as Vector3) - limb.skeleton.get_bone_global_rest(limb.root_bone).origin
	var best := -INF
	var best_spot := part.spot
	var best_pole := part.pole
	for candidate in part.spots.size():
		part.spot = candidate
		part._side = 0.0
		limb.set_palm_goal(part.solve.call()[0][1])
		var stretch := limb.stretch()
		var axis := shoulder.direction_to(limb.target.global_position)
		var wanted := (limb.skeleton.global_basis * preferred).normalized()
		var start := (wanted - axis * wanted.dot(axis)).normalized()
		for turn in 16:
			var out := start.rotated(axis, turn * TAU / 16.0)
			limb.pole.global_position = shoulder + out * length * limb.world_scale()
			var bend := absf(wrapf(turn, -8, 8)) / 8.0
			var score := -maxf(stretch - 0.95, 0.0) * 200.0 - candidate * 0.9 / part.spots.size() - bend * 3.0
			if score > best: # The checks below can only lower it.
				score += minf(_arm_clearance(part, limb, surfaces, others) + 0.01, 0.0) * 100.0
			if score > best:
				best = score
				best_spot = candidate
				best_pole = (to_skeleton.basis * out).normalized() * length
	part.spot = best_spot
	part._side = 0.0
	part.pole = best_pole
	_update_goals() # Later parts may hold this limb.


## Smallest gap between an arm and everything it should stay out of. The end of the forearm
## may touch what the hand is holding, and the upper arm its own body.
func _arm_clearance(part: Part, limb: IKLimb3D, surfaces: Array, others: Array[IKLimb3D]) -> float:
	var joints := limb.joints()
	var worst := INF
	for i in 10:
		var along := 0.2 + i * 0.2
		var point := joints[0].lerp(joints[1], along) if along < 1.0 \
				else joints[1].lerp(joints[2], along - 1.0)
		var radius := limb.radius_at(along)
		var near_hand := along > 1.65
		for surface: RefCounted in surfaces:
			var own: bool = surface.skeleton == limb.skeleton
			if own and along < 0.7:
				continue
			if not (near_hand and part.body == surface.skeleton):
				worst = minf(worst, surface.clearance(point) - radius)
			worst = minf(worst, _head_gap(point, surface.skeleton) - radius)
		for other in others:
			if near_hand and other == part.held or other.skeleton == limb.skeleton and along < 0.7:
				continue
			worst = minf(worst, _limb_gap(point, radius, other))
	return worst


## Distance to a head-sized ball, from the bone names Neck and Head. INF without them.
func _head_gap(point: Vector3, skeleton: Skeleton3D) -> float:
	var neck := skeleton.find_bone("Neck")
	var head := skeleton.find_bone("Head")
	if neck < 0 or head < 0:
		return INF
	var base := IKLimb3D.animated_bone(skeleton, neck).origin
	var top := IKLimb3D.animated_bone(skeleton, head).origin
	var size := skeleton.get_bone_global_rest(head).origin.y * skeleton.global_basis.get_scale().x
	return point.distance_to(top + base.direction_to(top) * size * 0.08) - size * 0.075


func _limb_gap(point: Vector3, radius: float, limb: IKLimb3D) -> float:
	var joints := limb.joints()
	var gap := INF
	for i in 2:
		var line := joints[i + 1] - joints[i]
		var along := clampf((point - joints[i]).dot(line) / line.length_squared(), 0.0, 1.0)
		gap = minf(gap, point.distance_to(joints[i] + line * along) - limb.radius_at(i + along) - radius)
	return gap


## Runs [param measure] with everything in place, then puts it all back.
func _in_held_stance(measure: Callable) -> float:
	var saved := weight
	var before := {}
	for part in _rides:
		before[part.rider] = part.rider.global_transform
	if not _active:
		_capture()
	weight = 1.0
	_pose_bodies()
	_update_goals()
	var result: float = measure.call()
	weight = saved
	_apply_postures()
	for rider: Node3D in before:
		rider.global_transform = before[rider]
	for limb in _limbs:
		limb.influence = weight
	return result


func begin(duration := 0.35) -> void:
	if not _active and weight <= 0.0:
		_capture()
	_active = true
	_time = 0.0
	_out_of_range = 0.0
	_blend(1.0, duration)
	_tween.tween_callback(reached.emit)


func end(duration := 0.3) -> void:
	if not _active:
		return
	_active = false
	if not return_riders:
		for part in _rides:
			_homes[part.rider] = _carrier_frame(part).affine_inverse() * part.rider.global_transform
	_blend(0.0, duration)
	_tween.tween_callback(_finish)


func _finish() -> void:
	_pose_bodies()
	_release_limbs()
	finished.emit()


func _process(delta: float) -> void:
	for limb in _limbs:
		if not is_instance_valid(limb.skeleton) or not limb.skeleton.is_inside_tree():
			_abort()
			return
	if weight <= 0.0 and not _active:
		return
	_time += delta
	if not _pose_bodies() or not _update_goals():
		_abort()
		return
	_check_range(delta)


func _capture() -> void:
	for part in _rides:
		_homes[part.rider] = _carrier_frame(part).affine_inverse() * part.rider.global_transform
	for part in _goals:
		if part.rider: # Planted limbs.
			part.place = IKLimb3D.animated_bone(part.limbs[0].skeleton, part.limbs[0].end_bone) \
					.orthonormalized()


## Bodies first: goals are computed from where they end up.
func _pose_bodies() -> bool:
	_apply_postures()
	return _apply_rides()


func _apply_postures() -> void:
	var stacks := {}
	for part in _postures:
		if not is_instance_valid(part.skeleton):
			continue
		var skel := part.skeleton
		var key := [skel, part.bone]
		if not stacks.has(key):
			# If nothing animated the bone since our last write, start from the pose under it.
			# Otherwise the lean would add up every frame.
			var old: Dictionary = _written.get(key, {})
			var pose := [skel.get_bone_pose_rotation(part.bone), skel.get_bone_pose_position(part.bone)]
			if old.has("rotation") and pose[0].is_equal_approx(old.rotation):
				pose[0] = old.under[0]
			if old.has("position") and pose[1].is_equal_approx(old.position):
				pose[1] = old.under[1]
			stacks[key] = { "under": pose, "rotation": pose[0], "position": pose[1] }
		var parent := skel.get_bone_parent(part.bone)
		var to_parent := Quaternion.IDENTITY
		if parent >= 0:
			to_parent = skel.get_bone_global_rest(parent).basis.get_rotation_quaternion().inverse()
		var stack: Dictionary = stacks[key]
		var lean := Quaternion.IDENTITY.slerp(part.rotation, weight * part.amount)
		stack.rotation = to_parent * lean * to_parent.inverse() * stack.rotation
		stack.position += to_parent * part.offset * weight * part.amount
	for key: Array in stacks:
		key[0].set_bone_pose_rotation(key[1], stacks[key].rotation)
		if not key[0].get_bone_pose_position(key[1]).is_equal_approx(stacks[key].position):
			key[0].set_bone_pose_position(key[1], stacks[key].position)
	_written = stacks


func _apply_rides() -> bool:
	var places := {}
	for part in _rides:
		for object: Variant in part.watch:
			if not is_instance_valid(object):
				return false
		var goal := part.place
		if part.skeleton:
			goal = part.skeleton.global_transform * part.place
			if part.bone >= 0:
				goal = IKLimb3D.animated_bone(part.skeleton, part.bone) * part._to_bone * part.place
			goal = goal.orthonormalized()
		var size := part.rider.global_basis.get_scale()
		if not places.has(part.rider):
			places[part.rider] = [goal, part.amount, size, _carrier_frame(part)]
		elif part.amount > 0.0:
			var entry: Array = places[part.rider]
			entry[1] += part.amount
			entry[0] = entry[0].interpolate_with(goal, part.amount / entry[1])
	for rider: Node3D in places:
		var entry: Array = places[rider]
		var home: Transform3D = (entry[3] * _homes.get(rider, Transform3D.IDENTITY)).orthonormalized()
		var now := home.interpolate_with(entry[0], weight * minf(entry[1], 1.0))
		rider.global_transform = Transform3D(now.basis.scaled_local(entry[2]), now.origin)
	return true


func _carrier_frame(part: Part) -> Transform3D:
	return part.skeleton.global_transform.orthonormalized() if part.skeleton else Transform3D.IDENTITY


func _update_goals() -> bool:
	var sums := {}
	for part in _goals:
		for object: Variant in part.watch:
			if not is_instance_valid(object):
				return false
		if part.amount <= 0.0:
			continue
		for goal: Array in part.solve.call():
			var limb: IKLimb3D = goal[0]
			var frame: Transform3D = goal[1]
			var hint: Vector3 = _poles[limb]
			if part.pole != Vector3.ZERO:
				hint = limb.skeleton.get_bone_global_rest(limb.root_bone).origin + part.pole
			var pole: Vector3 = goal[2] if goal[2] != null else limb.skeleton.global_transform * hint
			if not part.rider: # Planted feet do not approach.
				frame.origin -= frame.basis.z * approach_distance * (1.0 - weight * minf(part.amount, 1.0))
			var total: float = part.amount
			if sums.has(limb):
				total += sums[limb][2]
				frame = sums[limb][0].interpolate_with(frame, part.amount / total)
				pole = sums[limb][1].lerp(pole, part.amount / total)
			sums[limb] = [frame, pole, total]
			# Apply at once: later parts may hold this limb and read its joints().
			limb.set_palm_goal(frame)
			limb.pole.global_position = pole
			limb.influence = weight * minf(total, 1.0)
	for limb in _limbs:
		if not sums.has(limb):
			limb.influence = 0.0
	return true


func _worst_stretch() -> float:
	var worst := 0.0
	for limb in _limbs:
		if limb.influence >= 0.999: # A fading limb is not expected to arrive.
			worst = maxf(worst, limb.stretch())
	return worst


func _solve_meet(a: IKLimb3D, b: IKLimb3D, style: Meet) -> Array:
	var from := a.shoulder_position()
	var to := b.shoulder_position()
	# Use the body axis, not shoulder to shoulder, which is diagonal for right-to-right.
	var forward := b.skeleton.global_position - a.skeleton.global_position
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.0001 else a.skeleton.global_basis.z
	var arm := minf(a.length_at_rest() * a.world_scale(), b.length_at_rest() * b.world_scale())
	var anchor := from.lerp(to, 0.5)
	var fingers_a := forward
	var fingers_b := -forward
	var normal_a := forward
	if style == Meet.HANDSHAKE:
		anchor.y -= 0.45 * arm
		anchor.y += sin(_time * TAU * shake_speed) * shake_height * weight
		# Right palm faces the character's left. Left palms are mirrored.
		normal_a = Vector3.UP.cross(forward) * (-1.0 if a.is_left() else 1.0)
	else:
		anchor.y += 0.3 * arm
		fingers_a = Vector3.UP
		fingers_b = Vector3.UP
	return [[a, Transform3D(palm_basis(fingers_a, normal_a), anchor), null],
			[b, Transform3D(palm_basis(fingers_b, -normal_a), anchor), null]]


func _solve_grip(weak: WeakRef, limb: IKLimb3D, radius: float, side: Vector3) -> Array:
	var part: Part = weak.get_ref()
	var held := part.held
	var spot: Vector2 = part.spots[part.spot]
	var line := _segment(held, spot.x)
	var axis := line[1]
	var normal := limb.shoulder_position() - line[0]
	if side != Vector3.ZERO:
		normal = limb.skeleton.global_basis * side
	normal = (normal - axis * normal.dot(axis)).normalized().rotated(axis, spot.y)
	var fingers := axis.cross(normal)
	# Fingers can wrap either way round. Prefer inward and up, which is easy on the wrist, and
	# do not flip later unless the pose has clearly changed.
	var liking := fingers.dot(_easy_fingers(limb))
	if part._side == 0.0 or liking * part._side < -0.35:
		part._side = 1.0 if liking >= 0.0 else -1.0
	var thickness := radius if radius > 0.0 else held.radius_at(spot.x)
	return [[limb, Transform3D(palm_basis(fingers * part._side, -normal), line[0] + normal * thickness), null]]


## The elbow position that puts the forearm, not the hand, on the strike.
func _solve_block(limb: IKLimb3D, strike: IKLimb3D, at: float, along: float, guard: Vector3,
		radius: float) -> Array:
	var line := _segment(strike, along)
	var axis := line[1]
	var shoulder := limb.shoulder_position()
	var lengths := limb.lengths() * limb.world_scale()
	var wanted := clampf(at - 1.0, 0.05, 1.0) * lengths.y
	var part_way := wanted
	var up := _easy_fingers(limb) if guard == Vector3.ZERO else limb.skeleton.global_basis * guard
	up = (up - axis * up.dot(axis)).normalized()
	var thickness := radius if radius > 0.0 else limb.radius_at(at) + strike.radius_at(along)
	var forearm := up
	var normal := shoulder - line[0]
	var crossing := line[0]
	var elbow := shoulder
	for i in 12: # The gap must be square to both limbs, and the forearm depends on the gap.
		var square := axis.cross(forearm).normalized()
		normal = square if square.dot(normal) >= 0.0 else -square
		crossing = line[0] + normal * thickness
		# Too close or too far for that spot on the forearm: slide along it.
		var gap := shoulder.distance_to(crossing)
		part_way = clampf(wanted, absf(lengths.x - gap) + 0.001, lengths.y)
		elbow = IKLimb3D.bend(shoulder, crossing, lengths.x, part_way, -up)
		forearm = (crossing - elbow).normalized()
	var wrist := crossing + forearm * (lengths.y - part_way)
	# The outside of the forearm takes the hit, so the palm faces its owner.
	var frame := palm_basis(forearm, normal)
	var hand := frame * limb.palm.basis.orthonormalized().inverse()
	var reach := (wrist - shoulder).normalized()
	var outward := elbow - shoulder
	outward = (outward - reach * outward.dot(reach)).normalized()
	return [[limb, Transform3D(frame, wrist + hand * limb.palm.origin * limb.world_scale()),
			elbow + outward * lengths.x]]


## A point on a limb and the direction of that segment, in world space.
func _segment(limb: IKLimb3D, along: float) -> PackedVector3Array:
	var joints := limb.joints()
	var first := 0 if along < 1.0 else 1
	var from := joints[first]
	var to := joints[first + 1]
	return [from.lerp(to, clampf(along - first, 0.0, 1.0)), (to - from).normalized()]


func _easy_fingers(limb: IKLimb3D) -> Vector3:
	return limb.skeleton.global_basis * Vector3(-0.6 if limb.is_left() else 0.6, 1.0, 0.1)


func _check_range(delta: float) -> void:
	if not _active or weight < 1.0:
		return # Bodies are still leaning in, so reach is not final yet.
	_out_of_range = _out_of_range + delta if _worst_stretch() > max_stretch else 0.0
	if _out_of_range > break_grace:
		end()
		broken.emit()


func _blend(to: float, duration: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, "weight", to, maxf(duration, 0.001))


func _abort() -> void:
	if _tween:
		_tween.kill()
	weight = 0.0
	_active = false
	_apply_postures()
	_release_limbs()
	_goals.clear()
	_postures.clear()
	_rides.clear()
	_limbs.clear()
	broken.emit()
	finished.emit()


func _release_limbs() -> void:
	for limb in _limbs:
		if is_instance_valid(limb.skeleton):
			limb.influence = 0.0
			limb.pole.position = _poles[limb]


func _add_goal_part(limbs: Array[IKLimb3D], solve: Callable) -> Part:
	var part := Part.new()
	part.limbs = limbs
	part.solve = solve
	for limb in limbs:
		if not _limbs.has(limb):
			_limbs.append(limb)
			_poles[limb] = limb.pole.position
	_goals.append(part)
	return part


func _bone(skeleton: Skeleton3D, bone_name: String) -> int:
	var bone := skeleton.find_bone(bone_name)
	if bone < 0:
		push_error("CharacterContact3D: no bone named " + bone_name)
	return bone


## +Y along the fingers, +Z out of the palm.
static func palm_basis(fingers: Vector3, palm_normal: Vector3) -> Basis:
	var z := palm_normal.normalized()
	var y := (fingers - z * fingers.dot(z)).normalized()
	return Basis(y.cross(z), y, z)
