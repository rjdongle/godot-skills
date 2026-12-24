class_name ProceduralLegs3D
extends Node
## Walks any number of legs without animation: spiders, crabs, robots, dragons.
## Moves only the IK target nodes, so it works with any solver. Godot 4.8.
##
## Feet stay planted in the world while the body moves. When a foot is too far from its
## home spot it steps there, but only while no leg of another group is in the air.

signal stepped(foot_position: Vector3) ## A foot landed. Use it for sounds and dust.

@export var body: Node3D ## Move this however you like.
@export var step_distance := 0.35 ## Metres from home before a foot steps.
@export var step_height := 0.15
@export var step_time := 0.15
@export var ray_up := 1.0
@export var ray_down := 1.5
@export_flags_3d_physics var ground_mask := 1

var exclude: Array[RID] = []
var _legs: Array[Dictionary] = []
var _last_origin := Vector3.INF
var _velocity := Vector3.ZERO


func _init() -> void:
	process_priority = 1000 # After the code that moves the body.


## [param target] is the IK target, currently at the foot's resting place. Give legs that
## should lift together the same [param group], for example alternating tripods: 0, 1, 0...
func add_leg(target: Node3D, group: int) -> void:
	var home := body.global_transform.affine_inverse() * target.global_position
	target.top_level = true # Otherwise the feet would be dragged along with the body.
	var spot := _ground(body.global_transform * home)
	target.global_position = spot
	_legs.append({ "target": target, "home": home, "group": group, "from": spot, "to": spot, "t": 1.0 })


func _process(delta: float) -> void:
	if body == null or delta <= 0.0:
		return
	if _last_origin.is_finite():
		_velocity = (body.global_position - _last_origin) / delta
	_last_origin = body.global_position

	var lifted := -1
	for leg in _legs:
		if leg.t < 1.0:
			lifted = leg.group
	if lifted < 0:
		lifted = _most_stretched_group()
	for leg in _legs:
		var target: Node3D = leg.target
		var home: Vector3 = body.global_transform * (leg.home as Vector3)
		if leg.t >= 1.0:
			var gap: Vector3 = home - leg.to
			gap.y = 0.0
			# A leg joins its group's step early, so the group stays in rhythm.
			if leg.group != lifted or gap.length() < step_distance * 0.4:
				target.global_position = leg.to
				continue
			leg.from = leg.to
			leg.t = 0.0
		# Aim ahead of home, so the foot lands where the body is going.
		leg.to = _ground(home + _velocity * step_time * 0.5 * (2.0 - leg.t))
		leg.t = minf(leg.t + delta / step_time, 1.0)
		var position: Vector3 = (leg.from as Vector3).lerp(leg.to, smoothstep(0.0, 1.0, leg.t))
		position.y += sin(leg.t * PI) * step_height
		target.global_position = position
		if leg.t >= 1.0:
			stepped.emit(leg.to)


## Average foot height. Use it to raise and lower the body over terrain.
func average_foot_height() -> float:
	var sum := 0.0
	for leg in _legs:
		sum += (leg.to as Vector3).y
	return sum / maxi(_legs.size(), 1)


func _most_stretched_group() -> int:
	var worst := step_distance
	var group := -1
	for leg in _legs:
		var gap: Vector3 = body.global_transform * (leg.home as Vector3) - leg.to
		gap.y = 0.0
		if gap.length() > worst:
			worst = gap.length()
			group = leg.group
	return group


func _ground(point: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(
			point + Vector3.UP * ray_up, point + Vector3.DOWN * ray_down, ground_mask, exclude)
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if not hit.is_empty() else point
