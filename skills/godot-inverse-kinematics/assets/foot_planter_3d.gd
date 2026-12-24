class_name FootPlanter3D
extends SkeletonModifier3D
## Keeps feet on uneven ground while an animation plays. Works for any number of legs.
## Requires ik_limb_3d.gd. Godot 4.8.
##
## Must sit ABOVE the legs' IK nodes under the Skeleton3D: it reads the animated feet,
## finds the ground, lowers the hips, then the IK nodes below it bend the legs.
## The character's origin must be at sole level, as with a normal CharacterBody3D.

@export var hips_bone := "Hips"
@export_flags_3d_physics var ground_mask := 1
@export var step_up := 0.5 ## How far above the character's origin the ground may be.
@export var step_down := 0.5 ## How far below.
@export var max_hips_drop := 0.35
@export var smoothing := 12.0 ## Higher follows the ground faster.
@export_range(0.0, 90.0, 1.0, "radians_as_degrees") var max_slope := deg_to_rad(45.0)
@export var grounded := true ## Set false while jumping. Feet blend back to the animation.

var exclude: Array[RID] = [] ## Usually the character's own CharacterBody3D RID.
var _legs: Array[Dictionary] = []
var _hips_offset := 0.0
var _weight := 0.0


func add_leg(limb: IKLimb3D) -> void:
	_legs.append({ "limb": limb, "offset": 0.0, "normal": Vector3.UP })
	limb.influence = 1.0
	if limb.ik.get_index() < get_index():
		get_parent().move_child(self, limb.ik.get_index())


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	var hips := skeleton.find_bone(hips_bone)
	if hips < 0 or _legs.is_empty() or not is_inside_tree():
		return
	var follow := 1.0 - exp(-smoothing * delta)
	_weight = lerpf(_weight, 1.0 if grounded else 0.0, follow)
	var floor_height := skeleton.global_position.y
	var lowest := 0.0
	for leg in _legs:
		var limb: IKLimb3D = leg.limb
		var foot := skeleton.global_transform * skeleton.get_bone_global_pose(limb.end_bone)
		var hit := _ground_below(foot.origin, floor_height)
		var offset := 0.0
		var normal := Vector3.UP
		if not hit.is_empty() and hit.normal.angle_to(Vector3.UP) <= max_slope:
			offset = hit.position.y - floor_height
			normal = hit.normal
		leg.offset = lerpf(leg.offset, offset, follow)
		leg.normal = (leg.normal as Vector3).slerp(normal, follow).normalized()
		lowest = minf(lowest, leg.offset)
		# The animated height is kept, so a lifted foot stays lifted.
		var slope := Quaternion(Vector3.UP, leg.normal)
		var goal := Transform3D(Basis(slope) * foot.basis, foot.origin + Vector3.UP * leg.offset)
		limb.target.global_transform = foot.interpolate_with(goal, _weight)

	# Drop the hips so the lowest foot can reach. Never raise them: the other knee bends.
	_hips_offset = maxf(lowest, -max_hips_drop) * _weight
	var pose := skeleton.get_bone_global_pose(hips)
	pose.origin += skeleton.global_basis.inverse() * (Vector3.UP * _hips_offset)
	skeleton.set_bone_global_pose(hips, pose)


func _ground_below(foot: Vector3, floor_height: float) -> Dictionary:
	var from := Vector3(foot.x, floor_height + step_up, foot.z)
	var to := Vector3(foot.x, floor_height - step_down, foot.z)
	var query := PhysicsRayQueryParameters3D.create(from, to, ground_mask, exclude)
	return get_world_3d().direct_space_state.intersect_ray(query)
