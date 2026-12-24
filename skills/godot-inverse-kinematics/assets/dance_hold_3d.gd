class_name DanceHold3D
extends CharacterContact3D
## Closed partner-dance hold with an underarm turn. The leader is moved by the game or by
## root motion, and the follower rides along. Requires ik_limb_3d.gd, character_contact_3d.gd
## and body_surface_3d.gd. Humanoid bone names. Godot 4.8.
##
## var dance := DanceHold3D.new()
## add_child(dance)
## dance.setup(leader_skeleton, follower_skeleton, follower_root)
## dance.begin(0.6)
## await dance.turn()

signal turned ## An underarm turn is complete and the hold is closed again.

@export var gap := 0.1 ## Metres between the two bodies.
@export var sidestep := 0.04 ## The follower stands a little to the leader's right, so feet interleave.
@export var frame_width := 0.6 ## How far out the joined hands are held. 1.0 is a straight arm.
@export var turn_room := 0.12 ## Extra metres between the bodies during a turn.

var leader: Skeleton3D
var follower: Skeleton3D
var turning := false
var _hold: Array[Part] = []
var _ride: Part
var _raise := 0.0
var _angle := 0.0
var _distance := 0.0


## [param surfaces] can pass the BodySurface3D of [leader, follower] when you already have them.
func setup(leader_skeleton: Skeleton3D, follower_skeleton: Skeleton3D, follower_root: Node3D,
		surfaces: Array[BodySurface3D] = []) -> void:
	leader = leader_skeleton
	follower = follower_skeleton
	if surfaces.is_empty():
		surfaces = [BodySurface3D.create(leader), BodySurface3D.create(follower)]
	var size := leader.global_basis.get_scale().x
	var follower_size := follower.global_basis.get_scale().x
	_distance = surfaces[0].extent(0.0, INF, Vector3.BACK) * size \
			+ surfaces[1].extent(0.0, INF, Vector3.BACK) * follower_size + gap
	_ride = add_ride(follower_root, leader, "", Transform3D.IDENTITY)
	_place_follower()

	var lead_left := IKLimb3D.arm_of(leader, "Left")
	var lead_right := IKLimb3D.arm_of(leader, "Right")
	var follow_left := IKLimb3D.arm_of(follower, "Left")
	var follow_right := IKLimb3D.arm_of(follower, "Right")
	BodySurface3D.measure_limbs([lead_left, lead_right])
	BodySurface3D.measure_limbs([follow_left, follow_right])
	_add_goal_part([lead_left, follow_right], _joined_hands.bind(lead_left, follow_right))

	# Leader's right hand on the follower's left shoulder blade, coming round the side.
	var blade := _rest(follower, "UpperChest").lerp(_rest(follower, "Chest"), 0.3)
	var shoulder := _rest(follower, "LeftUpperArm").x
	blade.x = shoulder * 0.5
	_hold.append(add_skin_touch(lead_right, surfaces[1], "UpperChest", blade + Vector3.FORWARD,
			Vector3.BACK, Vector3(-1.0, 0.25, 0.0), Vector3.ZERO, -1.3))
	_hold[0].pole = Vector3(-1.0, -0.3, 0.5) * lead_right.length_at_rest()
	# Follower's left hand on the leader's right upper arm, which IK moves: a grip follows it.
	var on_arm := add_grip(follow_left, lead_right, 0.4, 0.0, Vector3(0.7, 0.8, 0.0), 0.5)
	on_arm.pole = Vector3(1.0, -0.4, 0.3) * follow_left.length_at_rest()
	_hold.append(on_arm)
	fit(surfaces)


## False when the leader is too short to lift the joined hands over the follower's head.
func can_turn() -> bool:
	var up := leader.global_basis.y.normalized()
	var arm := IKLimb3D.arm_of(leader, "Left")
	var head := IKLimb3D.animated_bone(follower, follower.find_bone("Head")).origin
	var crown := _rest(follower, "Head").y * follower.global_basis.get_scale().x * 0.19
	return up.dot(head - arm.shoulder_position()) + crown \
			<= arm.length_at_rest() * arm.world_scale() * 0.95


## Leads the follower through whole turns under the joined hands. Does nothing when
## can_turn() is false, because the follower's arm would pass through their own head. Positive turns go to the
## follower's right (clockwise seen from above). Await it, or connect to [signal turned].
func turn(turns := 1, duration := 1.6) -> void:
	if turning or not _active or not can_turn():
		return
	turning = true
	var step := duration * 0.25
	var raise := create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	raise.tween_property(self, "_raise", 1.0, step)
	for part in _hold:
		raise.tween_property(part, "amount", 0.0, step)
	await raise.finished
	var spin := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	spin.tween_property(self, "_angle", -TAU * turns, duration * 0.5)
	await spin.finished
	_angle = 0.0
	var lower := create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	lower.tween_property(self, "_raise", 0.0, step)
	for part in _hold:
		lower.tween_property(part, "amount", 1.0, step)
	await lower.finished
	turning = false
	turned.emit()


func _process(delta: float) -> void:
	if _ride and is_instance_valid(leader):
		_place_follower()
	super(delta)


func _place_follower() -> void:
	var size := leader.global_basis.get_scale().x
	var away := _distance + turn_room * _raise
	_ride.place = Transform3D(Basis(Vector3.UP, PI + _angle), Vector3(-sidestep, 0.0, away) / size)


## Leader's left palm on the follower's right palm: out to the side, or above the
## follower's head during a turn.
func _joined_hands(lead: IKLimb3D, follow: IKLimb3D) -> Array:
	var stand := leader.global_basis.orthonormalized()
	var from := lead.shoulder_position()
	var to := follow.shoulder_position()
	var lead_reach := lead.length_at_rest() * lead.world_scale()
	var follow_reach := follow.length_at_rest() * follow.world_scale()
	var out := from.lerp(to, 0.5) + stand.x * minf(lead_reach, follow_reach) * frame_width
	out.y = minf(from.y, to.y) + 0.05 * follow_reach # Level with the shorter partner's shoulder.
	var side := Transform3D(palm_basis(stand.y + stand.x * 0.7, stand.z), out)

	# Palm on palm with a level contact plane, so the hands can pivot without separating.
	var head := IKLimb3D.animated_bone(follower, follower.find_bone("Head")).origin
	var over := head + stand.y * 0.6 * follow_reach - from
	var height := minf(stand.y.dot(over), lead_reach * 0.92) # A short leader reaches lower.
	var level := (over - stand.y * stand.y.dot(over)) \
			.limit_length(sqrt(lead_reach * lead_reach * 0.94 - height * height))
	var above := Transform3D(palm_basis(stand.z, -stand.y), from + level + stand.y * height)

	var frame := side.interpolate_with(above, _raise)
	# A straight blend would cut through the head. Go out and up instead.
	frame.origin += (stand.x * 0.25 + stand.y * 0.1) * lead_reach * sin(_raise * PI)
	for i in 4: # Stay where both arms can reach. A palm held up bends the wrist outward.
		frame.origin = to + (frame.origin - to).limit_length(follow_reach * lerpf(0.98, 0.86, _raise))
		frame.origin = from + (frame.origin - from).limit_length(lead_reach * 0.98)
	var facing := Basis(frame.basis.z, -_angle) \
			* Basis(-frame.basis.x, frame.basis.y, -frame.basis.z)
	# Elbows out to the side, which is what makes the frame look like dancing, and back,
	# so that the forearms part right behind the hands.
	var back := stand.z * 0.8 * (1.0 - _raise)
	var elbow := (stand.x - back) * lead_reach - stand.y * lead_reach * 0.4 * (1.0 - _raise)
	var turned_out := -follower.global_basis.orthonormalized().x + back
	var follow_elbow := turned_out * follow_reach - stand.y * follow_reach * 0.4 * (1.0 - _raise)
	return [[lead, frame, from + elbow],
			[follow, Transform3D(facing, frame.origin), to + follow_elbow]]


func _rest(skeleton: Skeleton3D, bone_name: String) -> Vector3:
	return skeleton.get_bone_global_rest(skeleton.find_bone(bone_name)).origin
