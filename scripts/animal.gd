extends Node3D
## Binatang sederhana yang berkeliaran: jalan ke titik acak di dalam wilayahnya,
## berhenti sejenak, lalu jalan lagi. Kaki selalu menempel ke terrain, menghindari
## air dan halaman rumah. Binatang penakut lari menjauh saat karakter pemain mendekat.
## Kalau model (anak node "Model") punya AnimationPlayer, animasi idle/walk/run
## dipilih otomatis dari namanya.

@export var walk_speed := 1.2
@export var run_speed := 5.0
## Jarak maksimum dari titik awal saat berkeliaran (meter).
@export var wander_radius := 18.0
@export var idle_time := Vector2(2.0, 7.0)
## Lari menjauh kalau pemain lebih dekat dari ini (0 = tidak takut).
@export var flee_distance := 9.0
@export var turn_speed := 5.0
## Arah depan model: beberapa model menghadap -Z, beberapa +Z.
@export var model_faces_positive_z := true

var _home := Vector3.ZERO
var _target := Vector3.ZERO
var _idle_left := 0.0
var _fleeing := false
var _terrain: Node
var _player: Node3D
var _anim: AnimationPlayer
var _anims := {}
var _rng := RandomNumberGenerator.new()
var _eating := false


func _ready() -> void:
	_rng.randomize()
	_terrain = get_tree().get_first_node_in_group(&"terrain")
	_player = get_tree().get_first_node_in_group(&"player")
	_home = global_position
	_target = global_position
	_idle_left = _rng.randf_range(0.0, idle_time.y)
	var found := find_children("*", "AnimationPlayer", true, false)
	if not found.is_empty():
		_anim = found[0]
		_anims = {
			"idle": _find_animation(["idle"]),
			"eat": _find_animation(["eating", "eat"]),
			"walk": _find_animation(["walk"]),
			"run": _find_animation(["gallop", "run"]),
		}
		# Animasi dari file glb belum tentu di-set berulang.
		for anim_name in _anims.values():
			if anim_name:
				_anim.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
	_snap_to_ground()


func _process(delta: float) -> void:
	var state := "idle"
	var to_player := Vector3.INF
	if _player and flee_distance > 0.0:
		to_player = global_position - _player.global_position
		to_player.y = 0.0

	if to_player.length() < flee_distance:
		# Lari menjauhi pemain.
		_fleeing = true
		_target = global_position + to_player.normalized() * 10.0
		_idle_left = 0.0
	elif _fleeing and global_position.distance_to(_target) < 1.0:
		_fleeing = false

	var offset := _target - global_position
	offset.y = 0.0
	if offset.length() > 0.4:
		var speed := run_speed if _fleeing else walk_speed
		var step := offset.normalized() * minf(speed * delta, offset.length())
		var next := global_position + step
		_eating = _eating and not _fleeing
		if _is_walkable(next):
			global_position = next
			_face(offset, delta)
			state = "run" if _fleeing else "walk"
		else:
			_pick_target()
	else:
		_idle_left -= delta
		if _eating and _anims.get("eat", ""):
			state = "eat"
		if _idle_left <= 0.0:
			_pick_target()
			_idle_left = _rng.randf_range(idle_time.x, idle_time.y)
			# Saat berhenti berikutnya, kadang makan rumput.
			_eating = _rng.randf() < 0.5
	_snap_to_ground()
	_play(state)


func _pick_target() -> void:
	for attempt in 10:
		var p := _home + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)) * wander_radius
		if _is_walkable(p):
			_target = p
			return
	_target = global_position


func _is_walkable(p: Vector3) -> bool:
	if _terrain == null:
		return true
	if _terrain.water_distance(p.x, p.z) < 1.0:
		return false
	# Jauhi halaman rumah.
	return Vector2(p.x, p.z).length() > 11.0


func _face(direction: Vector3, delta: float) -> void:
	var yaw := atan2(direction.x, direction.z)
	if not model_faces_positive_z:
		yaw += PI
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-turn_speed * delta))


func _snap_to_ground() -> void:
	if _terrain:
		global_position.y = _terrain.height_at(global_position.x, global_position.z)


func _play(state: String) -> void:
	if _anim == null:
		return
	var anim_name: String = _anims.get(state, "")
	if anim_name == "" and state == "run":
		anim_name = _anims.get("walk", "")
	if anim_name and _anim.current_animation != anim_name:
		_anim.play(anim_name, 0.25)
		# Animasi jalan diputar lebih cepat saat lari kalau tidak ada animasi lari.
		_anim.speed_scale = 1.8 if state == "run" and _anims.get("run", "") == "" else 1.0


func _find_animation(keywords: Array) -> String:
	var best := ""
	for k in keywords:
		for anim_name in _anim.get_animation_list():
			if not k in anim_name.to_lower():
				continue
			# Utamakan nama paling pendek (mis. "Idle" daripada "Idle_HitReact_Left").
			if best == "" or anim_name.length() < best.length():
				best = anim_name
		if best:
			return best
	return best
