extends Camera3D
## Kamera orbit ala game strategi: berputar 360° mengelilingi titik fokus di tanah,
## bisa dimiringkan dari samping sampai tegak lurus dari atas.
##
## Kontrol:
## - Klik kanan / klik tengah + geser mouse : putar 360° (kiri/kanan) dan miringkan (atas/bawah)
## - Alt + klik kiri + geser                : sama, untuk touchpad
## - Q / E atau panah kiri / kanan          : putar kiri / kanan
## - Panah atas / bawah                     : miringkan ke arah atas / samping
## - T                                      : bolak-balik pandangan dari atas
## - Scroll, + / -, PageUp / PageDown       : zoom mendekat / menjauh
## - WASD atau Shift + klik tengah          : geser titik fokus
## - 1 / 2 / 3 (juga numpad)                : pandangan samping / serong / dari atas
## - Shift                                  : lebih cepat

## Titik di tanah yang dikelilingi kamera.
@export var focus := Vector3.ZERO
@export var distance := 40.0
## Arah putar horizontal (derajat). 0 = kamera di sisi +Z melihat ke -Z.
@export var yaw_degrees := 39.0
## Kemiringan (derajat). Kecil = dari samping, 89 = dari atas.
@export_range(1.0, 89.0) var pitch_degrees := 22.0

@export_group("Batas")
@export var min_distance := 4.0
@export var max_distance := 180.0
@export var min_pitch_degrees := 3.0
@export var max_pitch_degrees := 89.0
## Tinggi minimum kamera di atas tanah.
@export var min_height := 1.0

@export_group("Kecepatan")
## Derajat per pixel gerakan mouse.
@export var mouse_sensitivity := 0.25
## Derajat per detik saat menahan Q / E / panah.
@export var key_rotate_speed := 90.0
## Derajat per detik saat menahan panah atas / bawah.
@export var key_tilt_speed := 60.0
## Faktor zoom per detik saat menahan + / - / PageUp / PageDown.
@export var key_zoom_speed := 1.5
## Kecepatan geser, relatif terhadap jarak zoom.
@export var pan_speed := 0.9
@export var zoom_step := 0.12
@export var fast_multiplier := 3.0
## Kehalusan gerak; makin besar makin cepat mengejar target.
@export var smoothing := 10.0

# Nilai target (diubah input) dan nilai saat ini (mengejar target dengan halus).
var _target_focus: Vector3
var _target_yaw: float
var _target_pitch: float
var _target_distance: float
var _yaw: float
var _pitch: float
var _distance: float
var _panning := false
var _orbiting := false
var _pitch_before_top := 35.0
var _terrain: Node


func _ready() -> void:
	_terrain = get_tree().get_first_node_in_group(&"terrain")
	_target_focus = focus
	_target_yaw = yaw_degrees
	_target_pitch = pitch_degrees
	_target_distance = distance
	_yaw = _target_yaw
	_pitch = _target_pitch
	_distance = _target_distance
	_update_transform()


## True selama pemain sedang memutar kamera dengan mouse (dipakai object_mover.gd
## supaya klik kiri tidak menggeser objek pada saat yang sama).
func is_orbiting() -> bool:
	return _orbiting


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_set_orbiting(event.pressed)
			MOUSE_BUTTON_MIDDLE:
				# Shift + klik tengah = geser, klik tengah saja = putar.
				if event.pressed and event.shift_pressed:
					_panning = true
				elif event.pressed:
					_set_orbiting(true)
				else:
					_panning = false
					_set_orbiting(false)
			MOUSE_BUTTON_LEFT:
				# Alt + klik kiri = putar (untuk touchpad tanpa klik kanan/tengah).
				if event.pressed and event.alt_pressed:
					_set_orbiting(true)
					get_viewport().set_input_as_handled()
				elif not event.pressed and _orbiting:
					_set_orbiting(false)
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_zoom(1.0 - zoom_step)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_zoom(1.0 + zoom_step)
	elif event is InputEventMouseMotion:
		# event.relative tersedia walau mouse tidak berhasil di-capture
		# (mis. di Wayland atau saat game berjalan di dalam editor).
		if _orbiting:
			_target_yaw -= event.relative.x * mouse_sensitivity
			_target_pitch = clampf(_target_pitch + event.relative.y * mouse_sensitivity,
					min_pitch_degrees, max_pitch_degrees)
		elif _panning:
			# Geser sebanding dengan jarak, supaya terasa sama saat dekat maupun jauh.
			var pan_scale := _distance * 0.0015
			_target_focus -= _flat_right() * event.relative.x * pan_scale
			_target_focus -= _flat_forward() * event.relative.y * pan_scale
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1, KEY_KP_1:
				_target_pitch = 8.0
			KEY_2, KEY_KP_2:
				_target_pitch = 35.0
			KEY_3, KEY_KP_3:
				_go_top_view()
			KEY_T:
				if _target_pitch > max_pitch_degrees - 5.0:
					_target_pitch = _pitch_before_top
				else:
					_go_top_view()


func _set_orbiting(on: bool) -> void:
	_orbiting = on
	# Coba kunci mouse supaya kursor tidak lari ke tepi layar. Kalau sistem
	# menolak, kamera tetap berputar karena memakai event.relative.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


func _go_top_view() -> void:
	if _target_pitch < max_pitch_degrees - 5.0:
		_pitch_before_top = _target_pitch
	_target_pitch = max_pitch_degrees


func _process(delta: float) -> void:
	var fast := fast_multiplier if Input.is_key_pressed(KEY_SHIFT) else 1.0

	if Input.is_physical_key_pressed(KEY_Q) or Input.is_physical_key_pressed(KEY_LEFT):
		_target_yaw += key_rotate_speed * fast * delta
	if Input.is_physical_key_pressed(KEY_E) or Input.is_physical_key_pressed(KEY_RIGHT):
		_target_yaw -= key_rotate_speed * fast * delta
	if Input.is_physical_key_pressed(KEY_UP):
		_target_pitch = minf(_target_pitch + key_tilt_speed * fast * delta, max_pitch_degrees)
	if Input.is_physical_key_pressed(KEY_DOWN):
		_target_pitch = maxf(_target_pitch - key_tilt_speed * fast * delta, min_pitch_degrees)
	if Input.is_physical_key_pressed(KEY_EQUAL) or Input.is_physical_key_pressed(KEY_KP_ADD) \
			or Input.is_physical_key_pressed(KEY_PAGEUP):
		_zoom(1.0 / (1.0 + key_zoom_speed * delta))
	if Input.is_physical_key_pressed(KEY_MINUS) or Input.is_physical_key_pressed(KEY_KP_SUBTRACT) \
			or Input.is_physical_key_pressed(KEY_PAGEDOWN):
		_zoom(1.0 + key_zoom_speed * delta)

	var move := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		move += _flat_forward()
	if Input.is_physical_key_pressed(KEY_S):
		move -= _flat_forward()
	if Input.is_physical_key_pressed(KEY_D):
		move += _flat_right()
	if Input.is_physical_key_pressed(KEY_A):
		move -= _flat_right()
	if move != Vector3.ZERO:
		_target_focus += move.normalized() * _target_distance * pan_speed * fast * delta

	# Titik fokus selalu menempel di permukaan tanah.
	if _terrain:
		_target_focus.y = _terrain.height_at(_target_focus.x, _target_focus.z)

	var t := 1.0 - exp(-smoothing * delta)
	focus = focus.lerp(_target_focus, t)
	_yaw = lerpf(_yaw, _target_yaw, t)
	_pitch = lerpf(_pitch, _target_pitch, t)
	_distance = lerpf(_distance, _target_distance, t)
	_update_transform()


func _update_transform() -> void:
	var yaw := deg_to_rad(_yaw)
	var pitch := deg_to_rad(_pitch)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * _distance
	var pos := focus + offset
	# Jangan sampai kamera masuk ke dalam bukit.
	if _terrain:
		pos.y = maxf(pos.y, _terrain.height_at(pos.x, pos.z) + min_height)
	global_position = pos
	look_at(focus)
	var practical := attributes as CameraAttributesPractical
	if practical and practical.dof_blur_far_enabled:
		practical.dof_blur_far_distance = _distance + 45.0
		practical.dof_blur_far_transition = _distance + 60.0


func _zoom(factor: float) -> void:
	_target_distance = clampf(_target_distance * factor, min_distance, max_distance)


## Arah "maju" di bidang tanah (dari kamera ke titik fokus).
func _flat_forward() -> Vector3:
	var yaw := deg_to_rad(_yaw)
	return Vector3(-sin(yaw), 0, -cos(yaw))


func _flat_right() -> Vector3:
	var yaw := deg_to_rad(_yaw)
	return Vector3(cos(yaw), 0, -sin(yaw))
