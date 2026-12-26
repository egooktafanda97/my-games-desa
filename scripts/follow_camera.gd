extends Camera3D
## Kamera orang ketiga yang mengikuti karakter di Mode Jalan.
## Klik kanan + geser mouse (atau Q / E) untuk memutar, scroll untuk zoom.

@export var target: Node3D
## Tinggi titik bidik di atas kaki karakter (kira-kira bahu).
@export var target_height := 1.5
@export var distance := 4.5
@export var min_distance := 1.8
@export var max_distance := 12.0
@export var yaw_degrees := 0.0
@export_range(-30.0, 75.0) var pitch_degrees := 15.0
@export var mouse_sensitivity := 0.25
@export var key_rotate_speed := 110.0
@export var smoothing := 12.0
## Hanya menerima input saat Mode Jalan aktif (diatur game_mode.gd).
@export var controls_enabled := false

var _orbiting := false
var _terrain: Node
var _focus := Vector3.ZERO


func _ready() -> void:
	_terrain = get_tree().get_first_node_in_group(&"terrain")
	if target:
		_focus = target.global_position + Vector3.UP * target_height


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_orbiting = event.pressed
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					distance = clampf(distance * 0.9, min_distance, max_distance)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					distance = clampf(distance * 1.1, min_distance, max_distance)
	elif event is InputEventMouseMotion and _orbiting:
		yaw_degrees -= event.relative.x * mouse_sensitivity
		pitch_degrees = clampf(pitch_degrees + event.relative.y * mouse_sensitivity, -30.0, 75.0)


func _process(delta: float) -> void:
	if target == null:
		return
	if controls_enabled:
		if Input.is_physical_key_pressed(KEY_Q):
			yaw_degrees += key_rotate_speed * delta
		if Input.is_physical_key_pressed(KEY_E):
			yaw_degrees -= key_rotate_speed * delta

	var t := 1.0 - exp(-smoothing * delta)
	_focus = _focus.lerp(target.global_position + Vector3.UP * target_height, t)
	var yaw := deg_to_rad(yaw_degrees)
	var pitch := deg_to_rad(pitch_degrees)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	var pos := _focus + offset
	# Jangan menembus dinding/benda: berhenti sedikit di depan yang menghalangi.
	var query := PhysicsRayQueryParameters3D.create(_focus, pos, 0b11)
	if target is CollisionObject3D:
		query.exclude = [target.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		pos = hit.position + (_focus - pos).normalized() * 0.25
	if _terrain:
		pos.y = maxf(pos.y, _terrain.height_at(pos.x, pos.z) + 0.4)
	global_position = pos
	look_at(_focus)


## Arahkan kamera tepat di belakang karakter (dipanggil saat masuk Mode Jalan).
func snap_behind_target() -> void:
	if target == null:
		return
	yaw_degrees = rad_to_deg(target.global_rotation.y) + 180.0
	_focus = target.global_position + Vector3.UP * target_height
