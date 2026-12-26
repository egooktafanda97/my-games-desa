extends SkeletonModifier3D
## Memutar tulang kepala (dan sedikit leher) ke arah target di dunia, setelah
## animasi diterapkan. Sudut dibatasi dan dihaluskan supaya tidak patah leher.
## Dipasang otomatis oleh player_character.gd sebagai anak Skeleton3D.

## Badan karakter; arah depannya +Z.
var body: Node3D
## Titik dunia yang dilihat. null = lihat lurus ke depan.
var target = null
## 0 = animasi murni, 1 = menoleh penuh (dihaluskan oleh player).
var weight := 1.0
var max_yaw := deg_to_rad(70.0)
var max_pitch := deg_to_rad(35.0)
var smoothing := 8.0

var _yaw := 0.0
var _pitch := 0.0
var _head := -1
var _neck := -1


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or body == null:
		return
	if _head < 0:
		_head = skeleton.find_bone("Head")
		_neck = skeleton.find_bone("Neck")
		if _head < 0:
			return

	var want_yaw := 0.0
	var want_pitch := 0.0
	if target != null:
		var head_pos := skeleton.global_transform * skeleton.get_bone_global_pose(_head).origin
		var local := body.global_transform.basis.inverse() * ((target as Vector3) - head_pos)
		if local.z > -0.2:
			want_yaw = clampf(atan2(local.x, local.z), -max_yaw, max_yaw)
			want_pitch = clampf(atan2(-local.y, Vector2(local.x, local.z).length()), -max_pitch, max_pitch)
	var t := 1.0 - exp(-smoothing * delta)
	_yaw = lerpf(_yaw, want_yaw * weight, t)
	_pitch = lerpf(_pitch, want_pitch * weight, t)
	if absf(_yaw) < 0.001 and absf(_pitch) < 0.001:
		return

	# Leher menanggung 35%, kepala sisanya.
	if _neck >= 0:
		_rotate_bone(skeleton, _neck, _yaw * 0.35, _pitch * 0.35)
	_rotate_bone(skeleton, _head, _yaw * 0.65, _pitch * 0.65)


func _rotate_bone(skeleton: Skeleton3D, bone: int, yaw: float, pitch: float) -> void:
	# Putaran ditentukan di ruang dunia (sumbu atas & kanan badan), lalu dibawa ke ruang tulang.
	var skel_basis := skeleton.global_transform.basis.orthonormalized()
	var body_basis := body.global_transform.basis.orthonormalized()
	var world_rot := Basis(body_basis.y, yaw) * Basis(body_basis.x, pitch)
	var skel_rot := skel_basis.inverse() * world_rot * skel_basis
	var global_pose := skeleton.get_bone_global_pose(bone)
	var new_global := Basis(skel_rot) * global_pose.basis
	var parent := skeleton.get_bone_parent(bone)
	var parent_basis := skeleton.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
	skeleton.set_bone_pose_rotation(bone, (parent_basis.inverse() * new_global).get_rotation_quaternion())
