class_name FingerCurl3D
extends SkeletonModifier3D
## Closes the fingers toward the palm, for grips and handshakes. Humanoid bone names.
## Add as a child of the Skeleton3D. Animate [member curl], not influence.

@export_enum("Left", "Right") var side := "Right"
@export_range(0.0, 1.0) var curl := 0.0
@export_range(0.0, 100.0, 1.0, "radians_as_degrees") var max_angle := deg_to_rad(55.0)

var _bones: PackedInt32Array = []
var _axes: PackedVector3Array = []


func _skeleton_changed(_old: Skeleton3D, skeleton: Skeleton3D) -> void:
	_bones.clear()
	_axes.clear()
	if skeleton == null:
		return
	var hand := skeleton.find_bone(side + "Hand")
	var middle := skeleton.find_bone(side + "MiddleProximal")
	var index := skeleton.find_bone(side + "IndexProximal")
	var little := skeleton.find_bone(side + "LittleProximal")
	if hand < 0 or middle < 0 or index < 0 or little < 0:
		push_warning("FingerCurl3D: humanoid finger bones not found for " + side)
		return
	var fingers := (_rest(middle).origin - _rest(hand).origin).normalized()
	var across := _rest(index).origin - _rest(little).origin
	var palm := fingers.cross(across).normalized() * (1.0 if side == "Left" else -1.0)
	var axis := fingers.cross(palm).normalized()
	for finger: String in ["Index", "Middle", "Ring", "Little"]:
		for joint: String in ["Proximal", "Intermediate", "Distal"]:
			var bone := skeleton.find_bone(side + finger + joint)
			if bone >= 0:
				_bones.append(bone)
				_axes.append((_rest(bone).basis.inverse() * axis).normalized())


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton := get_skeleton()
	for i in _bones.size():
		var pose := skeleton.get_bone_pose_rotation(_bones[i])
		skeleton.set_bone_pose_rotation(_bones[i], pose * Quaternion(_axes[i], max_angle * curl))


func _rest(bone: int) -> Transform3D:
	return get_skeleton().get_bone_global_rest(bone)
