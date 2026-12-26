extends CharacterBody3D
## Karakter manusia utama untuk Mode Jalan.
##
## Gerak : WASD jalan (relatif kamera), Shift lari, C jongkok, Spasi lompat, V berguling.
## Aksi  : E interaksi (dorong tong/peti/ember, ketuk pintu rumah, perbaiki pagar,
##         rawat kebun), X duduk di peti/tong, F pukul (kiri-kanan bergantian),
##         R tendang, T lambaikan tangan, G dansa.
## Di air yang dalam karakter otomatis berenang. Kepala menoleh ke benda di dekatnya
## atau ke arah pandangan kamera.
##
## Animasi diambil dari model (anak node "Model"); animasi tambahan (lompat, duduk,
## renang, dorong, jongkok, dansa) dipinjam dari extra_animations lewat retarget
## humanoid (lihat tools/setup_character_retarget.gd).

enum State { MOVE, AIR, LAND, ACTION, ROLL, SIT, DANCE, PUSH, SWIM }

## Nama animasi logis -> kandidat nama di AnimationPlayer (yang pertama ada dipakai).
const ANIMS := {
	"idle": ["CharacterArmature|Idle", "ual/Rig|Idle"],
	"walk": ["CharacterArmature|Walk", "ual/Rig|Walk"],
	"run": ["CharacterArmature|Run", "ual/Rig|Jog_Fwd"],
	"crouch_idle": ["ual/Rig|Crouch_Idle"],
	"crouch_walk": ["ual/Rig|Crouch_Fwd"],
	"jump_start": ["ual/Rig|Jump_Start"],
	"jump_air": ["ual/Rig|Jump"],
	"jump_land": ["ual/Rig|Jump_Land"],
	"roll": ["CharacterArmature|Roll", "ual/Rig|Roll"],
	"interact": ["CharacterArmature|Interact", "ual/Rig|Interact"],
	"fix": ["ual/Rig|Fixing_Kneeling", "CharacterArmature|Interact"],
	"wave": ["CharacterArmature|Wave", "ual/Rig|Idle_Talking"],
	"punch_l": ["CharacterArmature|Punch_Left", "ual/Rig|Punch_Jab"],
	"punch_r": ["CharacterArmature|Punch_Right", "ual/Rig|Punch_Cross"],
	"kick": ["CharacterArmature|Kick_Right"],
	"sit": ["ual/Rig|Sitting_Idle"],
	"sit_enter": ["ual/Rig|Sitting_Enter"],
	"dance": ["ual/Rig|Dance"],
	"push": ["ual/Rig|Push"],
	"swim": ["ual/Rig|Swim_Fwd"],
	"swim_idle": ["ual/Rig|Swim_Idle"],
}
const LOOPING := ["idle", "walk", "run", "crouch_idle", "crouch_walk", "jump_air", "sit", "dance", "push", "swim", "swim_idle"]
## Benda yang bisa didorong / diduduki, dikenali dari nama file scene-nya.
const PUSHABLE := ["barrel", "crate", "bucket"]
const SEATS := ["barrel", "crate"]

@export var walk_speed := 1.6
@export var run_speed := 4.8
@export var crouch_speed := 1.1
@export var push_speed := 1.2
@export var swim_speed := 1.8
@export var roll_speed := 4.5
@export var jump_velocity := 4.6
## Kecepatan berbalik menghadap arah jalan.
@export var turn_speed := 10.0
## Kamera yang dipakai sebagai acuan arah "maju".
@export var camera: Camera3D
## Hanya menerima input saat Mode Jalan aktif (diatur game_mode.gd).
@export var controls_enabled := false:
	set(value):
		controls_enabled = value
		if _hint_layer:
			_hint_layer.visible = value
## Scene dengan AnimationPlayer berkerangka humanoid yang animasinya ikut dipakai.
@export var extra_animations: PackedScene = preload("res://assets/models/characters/base_character.glb")

var state := State.MOVE
var crouching := false

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _anim: AnimationPlayer
var _anim_names := {}
var _current := ""
var _model: Node3D
var _terrain: Node
var _head_look: SkeletonModifier3D
var _head_weight := 1.0

var _action_time := 0.0
var _action_length := 0.0
## Fungsi yang dipanggil sekali saat aksi mencapai "titik kena" (mis. pukulan).
var _action_hit := Callable()
var _action_hit_at := 0.0
var _cancel_on_move := false
var _next_punch_left := true
var _queued_punch := false
var _air_time := 0.0

var _focus: Node3D
var _focus_kind := ""
var _pushed: Node3D
var _pushed_offset := Vector3.ZERO
var _pushed_yaw := 0.0
var _seat: Node3D

var _hint_layer: CanvasLayer
var _hint: Label


func _ready() -> void:
	_terrain = get_tree().get_first_node_in_group(&"terrain")
	_model = get_node_or_null(^"Model")
	var found := find_children("*", "AnimationPlayer", true, false)
	if not found.is_empty():
		_anim = found[0]
		_add_extra_animations()
		for key in ANIMS:
			for candidate in ANIMS[key]:
				if _anim.has_animation(candidate):
					_anim_names[key] = candidate
					break
		for key in LOOPING:
			if _anim_names.has(key):
				_anim.get_animation(_anim_names[key]).loop_mode = Animation.LOOP_LINEAR
		_anim.animation_finished.connect(_on_animation_finished)
	_setup_head_look()
	_build_hint()
	_play("idle")


func _add_extra_animations() -> void:
	if extra_animations == null:
		return
	var source := extra_animations.instantiate()
	var players := source.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		var library: AnimationLibrary = players[0].get_animation_library(&"")
		if library and not _anim.has_animation_library(&"ual"):
			_anim.add_animation_library(&"ual", _turned_around(library))
	source.free()


## Animasi mannequin menghadap -Z, model ini +Z: putar tulang teratas (Root & Hips) 180°.
func _turned_around(library: AnimationLibrary) -> AnimationLibrary:
	var turn := Quaternion(Vector3.UP, PI)
	var result := AnimationLibrary.new()
	for anim_name in library.get_animation_list():
		var anim: Animation = library.get_animation(anim_name).duplicate(true)
		for t in anim.get_track_count():
			var bone := str(anim.track_get_path(t)).get_slice(":", 1)
			if bone != "Hips" and bone != "Root":
				continue
			var type := anim.track_get_type(t)
			for k in anim.track_get_key_count(t):
				if type == Animation.TYPE_POSITION_3D:
					anim.track_set_key_value(t, k, turn * (anim.track_get_key_value(t, k) as Vector3))
				elif type == Animation.TYPE_ROTATION_3D and bone == "Hips":
					anim.track_set_key_value(t, k, turn * (anim.track_get_key_value(t, k) as Quaternion))
		result.add_animation(anim_name, anim)
	return result


func _setup_head_look() -> void:
	var skeletons := find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return
	_head_look = preload("res://scripts/head_look_modifier.gd").new()
	_head_look.body = self
	skeletons[0].add_child(_head_look)


func _build_hint() -> void:
	_hint_layer = CanvasLayer.new()
	_hint_layer.layer = 5
	_hint_layer.visible = controls_enabled
	add_child(_hint_layer)
	_hint = Label.new()
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_top = -150.0
	_hint.offset_bottom = -120.0
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override(&"font_size", 20)
	_hint.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
	_hint.add_theme_constant_override(&"outline_size", 6)
	_hint_layer.add_child(_hint)


# ---------- Input sekali tekan ----------

func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var handled := true
	match event.physical_keycode:
		KEY_SPACE:
			_try_jump()
		KEY_E:
			_interact()
		KEY_X:
			_toggle_sit()
		KEY_C:
			if state == State.MOVE:
				crouching = not crouching
		KEY_V:
			_try_roll()
		KEY_F:
			_try_punch()
		KEY_R:
			if _can_act():
				_start_action("kick", 1.2, true, _hit_in_front.bind(0.6), 0.45)
		KEY_T:
			if _can_act():
				_start_action("wave", 1.0, true)
		KEY_G:
			if state == State.DANCE:
				state = State.MOVE
			elif _can_act():
				state = State.DANCE
				_play("dance")
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _can_act() -> bool:
	return state in [State.MOVE, State.DANCE] and is_on_floor()


func _try_jump() -> void:
	match state:
		State.SIT:
			_toggle_sit()
		State.PUSH:
			_release_push()
		State.MOVE, State.DANCE:
			if is_on_floor():
				crouching = false
				velocity.y = jump_velocity
				state = State.AIR
				_air_time = 0.0
				_play("jump_start", 1.8, 0.1)


func _try_roll() -> void:
	if not _can_act():
		return
	crouching = false
	state = State.ROLL
	_action_time = 0.0
	_action_length = _anim_length("roll") / 1.2
	# Berguling ke arah input kalau ada, kalau tidak ke depan.
	var dir := _input_direction()
	if dir != Vector3.ZERO:
		rotation.y = atan2(dir.x, dir.z)
	_play("roll", 1.2, 0.1)


func _try_punch() -> void:
	if state == State.ACTION and _current in [_anim_names.get("punch_l"), _anim_names.get("punch_r")]:
		_queued_punch = true
		return
	if not _can_act():
		return
	var key := "punch_l" if _next_punch_left else "punch_r"
	_next_punch_left = not _next_punch_left
	_start_action(key, 1.3, true, _hit_in_front.bind(0.35), 0.4)


func _start_action(key: String, speed := 1.0, cancel_on_move := false, on_hit := Callable(), hit_at := 0.5) -> void:
	if not _anim_names.has(key):
		return
	state = State.ACTION
	_action_time = 0.0
	_action_length = _anim_length(key) / speed
	_action_hit = on_hit
	_action_hit_at = _action_length * hit_at
	_cancel_on_move = cancel_on_move
	_queued_punch = false
	_play(key, speed, 0.12)


# ---------- Interaksi dengan benda ----------

func _interact() -> void:
	if state == State.PUSH:
		_release_push()
		return
	if not _can_act() or _focus == null:
		return
	_face_towards(_focus.global_position)
	match _focus_kind:
		"push":
			_start_push(_focus)
		"house":
			_start_action("interact", 1.0, true)
		"fence", "garden":
			_start_action("fix", 1.4, true)


func _start_push(prop: Node3D) -> void:
	_pushed = prop
	# Melangkah sampai tangan menyentuh benda.
	var back := global_position - prop.global_position
	back.y = 0.0
	var grip := prop.global_position + back.normalized() * (0.42 + _radius_of(prop))
	grip.y = global_position.y
	global_position = grip
	_pushed_offset = global_transform.affine_inverse() * prop.global_position
	_pushed_offset.y = 0.0
	_pushed_yaw = prop.global_rotation.y - rotation.y
	for body in prop.find_children("*", "PhysicsBody3D", true, false):
		add_collision_exception_with(body)
	crouching = false
	state = State.PUSH
	_play("push", 1.0, 0.15)


func _release_push() -> void:
	if _pushed:
		for body in _pushed.find_children("*", "PhysicsBody3D", true, false):
			remove_collision_exception_with(body)
	_pushed = null
	state = State.MOVE


func _toggle_sit() -> void:
	if state == State.SIT:
		# Berdiri di depan tempat duduk.
		var front := global_position + global_basis.z * 0.75
		front.y = _ground_height(front) + 0.05
		global_position = front
		if _seat:
			for body in _seat.find_children("*", "PhysicsBody3D", true, false):
				remove_collision_exception_with(body)
		_seat = null
		state = State.MOVE
		_play("idle", 1.0, 0.25)
		return
	if not _can_act() or _focus == null or not _is_kind(_focus, SEATS):
		return
	_seat = _focus
	for body in _seat.find_children("*", "PhysicsBody3D", true, false):
		add_collision_exception_with(body)
	# Duduk di atas benda, menghadap menjauhi badan benda (ke arah datang).
	var away := global_position - _seat.global_position
	away.y = 0.0
	if away.length() > 0.01:
		rotation.y = atan2(away.x, away.z)
	var seat_pos := _seat.global_position
	seat_pos.y = _top_of(_seat) - 0.47
	global_position = seat_pos
	velocity = Vector3.ZERO
	crouching = false
	state = State.SIT
	_play("sit_enter" if _anim_names.has("sit_enter") else "sit", 1.3, 0.2)


## Pukulan/tendangan: benda kecil di depan terdorong sedikit.
func _hit_in_front(push_distance: float) -> void:
	var hit := _find_interactable(1.1)
	if hit.is_empty() or hit.kind != "push":
		return
	var prop: Node3D = hit.node
	var dir := global_basis.z
	dir.y = 0.0
	var pos := prop.global_position + dir.normalized() * push_distance
	pos.y = _ground_height(pos)
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(prop, "global_position", pos, 0.25)


## Benda "movable" terdekat di depan karakter: {node, kind} atau {}.
func _find_interactable(reach := 1.4) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = reach * 0.6
	query.shape = sphere
	query.collision_mask = 2
	query.transform = Transform3D(Basis(), global_position + global_basis.z * reach * 0.55 + Vector3.UP * 0.6)
	var best := {}
	var best_dist := INF
	for result in space.intersect_shape(query, 8):
		var root := _movable_root(result.collider)
		if root == null:
			continue
		var kind := _kind_of(root)
		if kind == "":
			continue
		var d := global_position.distance_to(root.global_position)
		if d < best_dist:
			best_dist = d
			best = {"node": root, "kind": kind}
	return best


func _kind_of(root: Node3D) -> String:
	if _is_kind(root, PUSHABLE):
		return "push"
	var file := root.scene_file_path.get_file().get_basename()
	if file == "house":
		return "house"
	if file == "fence_segment":
		return "fence"
	var script: Script = root.get_script()
	if script and script.resource_path.get_file() == "garden_plot.gd":
		return "garden"
	return ""


func _is_kind(root: Node3D, names: Array) -> bool:
	return root.scene_file_path.get_file().get_basename() in names


func _movable_root(node: Object) -> Node3D:
	var n := node as Node
	while n:
		if n.is_in_group(&"movable"):
			return n as Node3D
		n = n.get_parent()
	return null


## Setengah lebar rata-rata shape tabrakan benda (bidang datar).
func _radius_of(root: Node3D) -> float:
	var r := 0.3
	for shape_node in root.find_children("*", "CollisionShape3D", true, false):
		if shape_node.shape:
			var size: Vector3 = shape_node.shape.get_debug_mesh().get_aabb().size
			r = (size.x + size.z) * 0.25
	return r


## Tinggi puncak shape tabrakan benda (dunia).
func _top_of(root: Node3D) -> float:
	var top := root.global_position.y
	for shape_node in root.find_children("*", "CollisionShape3D", true, false):
		if shape_node.shape:
			var aabb: AABB = shape_node.global_transform * shape_node.shape.get_debug_mesh().get_aabb()
			top = maxf(top, aabb.end.y)
	return top


func _update_focus() -> void:
	_focus = null
	_focus_kind = ""
	if state in [State.MOVE, State.DANCE]:
		var hit := _find_interactable()
		if not hit.is_empty():
			_focus = hit.node
			_focus_kind = hit.kind
	if not _hint:
		return
	var lines := []
	match state:
		State.PUSH:
			lines.append("W/S: dorong / tarik   A/D: belok   E: lepaskan")
		State.SIT:
			lines.append("X / Spasi: berdiri")
		State.SWIM:
			lines.append("Berenang  —  Shift: lebih cepat")
		_:
			if _focus:
				var label: String = {"push": "Dorong", "house": "Ketuk pintu", "fence": "Perbaiki pagar", "garden": "Rawat kebun"}[_focus_kind]
				lines.append("E: %s %s" % [label, _display_name(_focus)] if _focus_kind == "push" else "E: " + label)
				if _is_kind(_focus, SEATS):
					lines.append("X: Duduk")
	_hint.text = "   |   ".join(lines)


func _display_name(root: Node3D) -> String:
	return {"barrel": "tong", "crate": "peti", "bucket": "ember"}.get(root.scene_file_path.get_file().get_basename(), "")


# ---------- Fisika & state ----------

func _physics_process(delta: float) -> void:
	_update_focus()
	var dir := _input_direction() if controls_enabled else Vector3.ZERO
	var running := controls_enabled and Input.is_physical_key_pressed(KEY_SHIFT)

	match state:
		State.SIT:
			velocity = Vector3.ZERO
			_update_head(delta)
			return
		State.SWIM:
			_swim(dir, running, delta)
		State.PUSH:
			_push(delta)
		State.ROLL:
			_action_time += delta
			var fade := clampf(1.0 - _action_time / (_action_length * 0.8), 0.0, 1.0)
			_apply_horizontal(global_basis.z * roll_speed * fade, delta)
			if _action_time >= _action_length:
				state = State.MOVE
		State.ACTION:
			_action_time += delta
			if _action_hit.is_valid() and _action_time >= _action_hit_at:
				_action_hit.call()
				_action_hit = Callable()
			_apply_horizontal(Vector3.ZERO, delta)
			if _cancel_on_move and dir != Vector3.ZERO and _action_time > 0.25:
				state = State.MOVE
			elif _action_time >= _action_length:
				state = State.MOVE
				if _queued_punch:
					_try_punch()
		State.DANCE:
			_apply_horizontal(Vector3.ZERO, delta)
			if dir != Vector3.ZERO:
				state = State.MOVE
		State.LAND:
			_action_time += delta
			_apply_horizontal(dir * walk_speed * 0.5, delta)
			if _action_time > 0.45 or (dir != Vector3.ZERO and _action_time > 0.15):
				state = State.MOVE
		State.AIR:
			_air_time += delta
			var air_speed := run_speed if running else walk_speed
			_apply_horizontal(dir * air_speed, delta, 3.0)
			if is_on_floor() and velocity.y <= 0.0 and _air_time > 0.1:
				state = State.LAND
				_action_time = 0.0
				_play("jump_land", 1.6, 0.08)
		State.MOVE:
			var speed := crouch_speed if crouching else (run_speed if running else walk_speed)
			_apply_horizontal(dir * speed, delta)
			if not is_on_floor():
				_air_time += delta
				if _air_time > 0.3:
					state = State.AIR
					_play("jump_air", 1.0, 0.2)
			else:
				_air_time = 0.0

	if state != State.SWIM:
		if not is_on_floor():
			velocity.y -= _gravity * delta
		move_and_slide()
		_check_water()

	if dir != Vector3.ZERO and state in [State.MOVE, State.AIR, State.SWIM]:
		var target_yaw := atan2(dir.x, dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))

	if state == State.MOVE:
		_update_locomotion_animation(running)
	_update_head(delta)


func _apply_horizontal(target: Vector3, delta: float, accel := 14.0) -> void:
	var t := 1.0 - exp(-accel * delta)
	velocity.x = lerpf(velocity.x, target.x, t)
	velocity.z = lerpf(velocity.z, target.z, t)


func _input_direction() -> Vector3:
	var input := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		input.y += 1.0
	if Input.is_physical_key_pressed(KEY_S):
		input.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		input.x += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		input.x -= 1.0
	if input == Vector2.ZERO or camera == null:
		return Vector3.ZERO
	var forward := -camera.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	return (forward * input.y + right * input.x).normalized()


func _update_locomotion_animation(running: bool) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if crouching:
		if speed > 0.15:
			_play("crouch_walk", speed / crouch_speed * 1.6, 0.2)
		else:
			_play("crouch_idle", 1.0, 0.2)
	elif speed < 0.15:
		_play("idle", 1.0, 0.25)
	elif running and speed > walk_speed * 1.3:
		_play("run", speed / run_speed, 0.2)
	else:
		_play("walk", speed / walk_speed, 0.2)


func _push(delta: float) -> void:
	if not is_instance_valid(_pushed):
		_release_push()
		return
	var forward := 0.0
	var turn := 0.0
	if controls_enabled:
		if Input.is_physical_key_pressed(KEY_W):
			forward += 1.0
		if Input.is_physical_key_pressed(KEY_S):
			forward -= 0.6
		if Input.is_physical_key_pressed(KEY_A):
			turn += 1.0
		if Input.is_physical_key_pressed(KEY_D):
			turn -= 1.0
	rotation.y += turn * 1.4 * delta
	_apply_horizontal(global_basis.z * forward * push_speed, delta)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	move_and_slide()
	# Benda ikut bergerak & berputar bersama karakter, menempel ke tanah.
	var pos := global_transform * _pushed_offset
	pos.y = _ground_height(pos)
	_pushed.global_position = pos
	_pushed.global_rotation.y = rotation.y + _pushed_yaw
	var moving := absf(forward) > 0.0 or absf(turn) > 0.0
	_play("push", (1.0 if forward >= 0.0 else -1.0) if moving else 0.0, 0.15)


func _check_water() -> void:
	if _terrain == null:
		return
	var water: float = _terrain.water_level
	var depth: float = water - _terrain.height_at(global_position.x, global_position.z)
	if global_position.y < water - 1.0 and depth > 1.2:
		crouching = false
		state = State.SWIM


func _swim(dir: Vector3, running: bool, delta: float) -> void:
	var water: float = _terrain.water_level
	var speed := swim_speed * (1.7 if running else 1.0)
	_apply_horizontal(dir * speed, delta, 4.0)
	velocity.y = ((water - 1.25) - global_position.y) * 4.0
	move_and_slide()
	var moving := Vector2(velocity.x, velocity.z).length() > 0.3
	_play("swim" if moving else "swim_idle", 1.0 if not moving else maxf(0.8, Vector2(velocity.x, velocity.z).length() / swim_speed), 0.3)
	# Saat berenang maju badan mendatar; angkat model supaya kepala di atas air.
	if _model:
		_model.position.y = lerpf(_model.position.y, 0.3 if moving else 0.0, 1.0 - exp(-4.0 * delta))
	# Keluar dari air saat dasar sudah dangkal.
	if _terrain.height_at(global_position.x, global_position.z) > water - 1.1:
		state = State.MOVE
		if _model:
			_model.position.y = 0.0


func _update_head(delta: float) -> void:
	if _head_look == null:
		return
	var look = null
	if _focus:
		look = _focus.global_position + Vector3.UP * 0.5
	elif camera and state in [State.MOVE, State.DANCE] and Vector2(velocity.x, velocity.z).length() < 0.5:
		look = camera.global_position + -camera.global_basis.z * 20.0
	var want := 0.0 if state in [State.ROLL, State.SWIM, State.PUSH, State.AIR, State.LAND] else 1.0
	_head_weight = lerpf(_head_weight, want, 1.0 - exp(-6.0 * delta))
	_head_look.target = look
	_head_look.weight = _head_weight


# ---------- Utilitas ----------

func _face_towards(point: Vector3) -> void:
	var to := point - global_position
	to.y = 0.0
	if to.length() > 0.01:
		rotation.y = atan2(to.x, to.z)


func _ground_height(p: Vector3) -> float:
	if _terrain:
		return _terrain.height_at(p.x, p.z)
	return p.y


func _anim_length(key: String) -> float:
	if _anim == null or not _anim_names.has(key):
		return 0.5
	return _anim.get_animation(_anim_names[key]).length


func _play(key: String, speed := 1.0, blend := 0.2) -> void:
	if _anim == null:
		return
	var anim_name: String = _anim_names.get(key, _anim_names.get("idle", ""))
	if anim_name == "":
		return
	if _anim.current_animation != anim_name:
		_anim.play(anim_name, blend)
		_current = anim_name
	_anim.speed_scale = speed


func _on_animation_finished(anim_name: StringName) -> void:
	if state == State.AIR and anim_name == _anim_names.get("jump_start"):
		_play("jump_air", 1.0, 0.15)
	elif state == State.SIT:
		_play("sit", 1.0, 0.2)
