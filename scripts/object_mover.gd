extends Node
## Sistem klik-dan-geser objek saat runtime.
##
## - Klik kiri objek yang ada di group "movable" untuk memilih dan menggesernya.
## - Selama ditahan, objek mengikuti kursor di permukaan tanah dan menempel ke tanah.
## - R memutar 15° (Shift+R ke arah sebaliknya). Scroll memutar 5° hanya selama
##   objek sedang digeser; di luar itu scroll dipakai kamera untuk zoom.
## - Esc atau klik tempat kosong untuk batal memilih.
##
## Tidak bentrok dengan kamera: kamera memakai klik kanan/tengah (atau Alt + klik kiri),
## dan selama kamera sedang berputar skrip ini mengabaikan input mouse.
##
## Syarat objek: node root di group "movable", dan punya CollisionShape3D
## (lewat StaticBody3D anak) di layer fisika "movable" (layer 2).

signal selection_changed(node: Node3D)

const MOVABLE_GROUP := &"movable"

@export var camera: Camera3D
## Layer tanah/terrain (layer 1).
@export_flags_3d_physics var ground_mask := 1
## Layer objek yang bisa dipindah (layer 2).
@export_flags_3d_physics var movable_mask := 2
@export var rotate_step_degrees := 15.0
@export var scroll_step_degrees := 5.0
@export var ray_length := 2000.0
## Warna gizmo seleksi: kotak & tepi atas (biru muda), tepi bawah (jingga).
@export var gizmo_color := Color(0.35, 0.88, 1.0)
@export var gizmo_accent_color := Color(1.0, 0.66, 0.25)
## Label opsional untuk menampilkan objek yang sedang dipilih.
@export var status_label: Label

var _selected: Node3D
var _dragging := false
var _drag_offset := Vector3.ZERO
var _gizmo: Node3D
var _tint_material: StandardMaterial3D
var _box_material: StandardMaterial3D
var _edge_material: StandardMaterial3D
var _accent_material: StandardMaterial3D


func _ready() -> void:
	_build_highlight_resources()
	_update_status()
	_snap_all_to_ground.call_deferred()


func _process(_delta: float) -> void:
	# Gizmo ikut posisi, rotasi, dan skala objek terpilih.
	if _selected and _gizmo.visible:
		_gizmo.global_transform = _selected.global_transform


func _unhandled_input(event: InputEvent) -> void:
	# Lepas klik kiri selalu mengakhiri drag, walau kamera sedang meng-capture mouse.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and not event.pressed and _dragging:
		_dragging = false
		get_viewport().set_input_as_handled()
		return

	# Kamera sedang diputar (klik kanan/tengah, atau Alt + klik kiri).
	if _camera_busy() or (event is InputEventWithModifiers and event.alt_pressed):
		return

	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_pick(event.position)
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				# Scroll hanya memutar objek saat sedang digeser; selain itu untuk zoom kamera.
				if _dragging:
					var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
					_rotate_selected(scroll_step_degrees * direction)
					get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		_drag_to(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R:
				if _selected:
					_rotate_selected(rotate_step_degrees * (-1.0 if event.shift_pressed else 1.0))
					get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				if _selected:
					_select(null)
					get_viewport().set_input_as_handled()


func _camera_busy() -> bool:
	if camera.has_method(&"is_orbiting"):
		return camera.is_orbiting()
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


# --- Pilih & geser ---------------------------------------------------------

func _pick(screen_pos: Vector2) -> void:
	# Ray mengenai tanah juga, supaya objek di balik bukit tidak ikut terpilih.
	var hit := _raycast(screen_pos, ground_mask | movable_mask)
	var target := _find_movable(hit.get("collider"))
	_select(target)
	if target == null:
		return
	# Simpan jarak antara titik klik di tanah dan pusat objek, supaya objek
	# tidak "melompat" ke kursor saat mulai digeser.
	var ground_hit := _raycast(screen_pos, ground_mask)
	var anchor: Vector3 = ground_hit.get("position", hit.position)
	_drag_offset = target.global_position - anchor
	_drag_offset.y = 0.0
	_dragging = true


func _drag_to(screen_pos: Vector2) -> void:
	var hit := _raycast(screen_pos, ground_mask)
	if hit.is_empty():
		return
	var target_pos: Vector3 = hit.position + _drag_offset
	target_pos.y = _ground_height(target_pos)
	_selected.global_position = target_pos


func _rotate_selected(degrees: float) -> void:
	_selected.rotate_y(deg_to_rad(degrees))
	_selected.global_position.y = _ground_height(_selected.global_position)


func _select(node: Node3D) -> void:
	if node == _selected:
		return
	if _selected:
		_set_highlight(_selected, false)
	_selected = node
	_dragging = false
	if _selected:
		_set_highlight(_selected, true)
	_update_status()
	selection_changed.emit(_selected)


# --- Tanah -----------------------------------------------------------------

## Tinggi tanah tepat di bawah posisi p, lewat raycast vertikal ke layer tanah.
func _ground_height(p: Vector3) -> float:
	var space := camera.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
			p + Vector3.UP * 500.0, p + Vector3.DOWN * 500.0, ground_mask)
	var hit := space.intersect_ray(query)
	return hit.position.y if hit else p.y


## Saat mulai, tempelkan semua objek movable ke permukaan terrain.
## Memakai height_at() terrain karena collision belum tentu siap di frame pertama.
func _snap_all_to_ground() -> void:
	var terrain := get_tree().get_first_node_in_group(&"terrain")
	if terrain == null:
		return
	for node in get_tree().get_nodes_in_group(MOVABLE_GROUP):
		if node is Node3D:
			var p: Vector3 = node.global_position
			node.global_position.y = terrain.height_at(p.x, p.z)


func _raycast(screen_pos: Vector2, mask: int) -> Dictionary:
	var from := camera.project_ray_origin(screen_pos)
	var to := from + camera.project_ray_normal(screen_pos) * ray_length
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	return camera.get_world_3d().direct_space_state.intersect_ray(query)


## Naik dari node yang kena ray sampai menemukan root di group "movable".
func _find_movable(node: Object) -> Node3D:
	var current := node as Node
	while current:
		if current is Node3D and current.is_in_group(MOVABLE_GROUP):
			return current
		current = current.get_parent()
	return null


# --- Highlight & gizmo seleksi ---------------------------------------------

func _build_highlight_resources() -> void:
	# Warna tipis di permukaan objek terpilih.
	_tint_material = StandardMaterial3D.new()
	_tint_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tint_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tint_material.albedo_color = Color(gizmo_color, 0.07)

	# Kotak transparan yang membungkus objek.
	_box_material = _gizmo_material(Color(gizmo_color, 0.1))
	_box_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_edge_material = _gizmo_material(Color(gizmo_color * 1.6, 0.9))
	_accent_material = _gizmo_material(Color(gizmo_accent_color * 1.6, 0.9))

	_gizmo = Node3D.new()
	_gizmo.name = "SelectionGizmo"
	_gizmo.visible = false
	add_child(_gizmo)


func _gizmo_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	return mat


func _set_highlight(root: Node3D, on: bool) -> void:
	# owned=false supaya mesh hasil generate script (daun, dsb.) ikut terambil.
	for gi: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		if gi is GPUParticles3D:
			continue
		if _uses_alpha_or_shader(gi):
			# Overlay akan memperlihatkan bentuk kotak kartu daun, jadi pakai
			# parameter highlight milik foliage shader saja.
			gi.set_instance_shader_parameter(&"highlight_amount", 0.35 if on else 0.0)
		else:
			gi.material_overlay = _tint_material if on else null
	if on:
		_build_gizmo(root)
	else:
		_gizmo.visible = false


## Bangun ulang gizmo seukuran objek: kotak, tepi bercahaya, cincin, dan 4 panah.
## Semua dibuat di ruang lokal objek, lalu _gizmo mengikuti transform objek.
func _build_gizmo(root: Node3D) -> void:
	for child in _gizmo.get_children():
		child.queue_free()

	var box := _local_aabb(root)
	if box.size == Vector3.ZERO:
		_gizmo.visible = false
		return
	box = box.grow(0.25)
	# Dasar kotak di permukaan tanah.
	box.size.y += box.position.y - 0.03
	box.position.y = 0.03

	var faces := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = box.size
	box_mesh.material = _box_material
	faces.mesh = box_mesh
	faces.position = box.get_center()
	_add_gizmo_part(faces)

	# 12 tepi: 4 bawah jingga, sisanya biru muda.
	var lo := box.position
	var hi := box.end
	var corners_low := [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z),
			Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z)]
	for i in 4:
		var a: Vector3 = corners_low[i]
		var b: Vector3 = corners_low[(i + 1) % 4]
		var up := Vector3(0, box.size.y, 0)
		_add_bar(a, b, _accent_material)
		_add_bar(a + up, b + up, _edge_material)
		_add_bar(a, a + up, _edge_material)

	# Cincin di tanah + 4 panah diagonal (tanda bisa digeser & diputar).
	var center := Vector3(box.get_center().x, 0.06, box.get_center().z)
	var radius := Vector2(box.size.x, box.size.z).length() * 0.5 + 0.2
	var torus := TorusMesh.new()
	torus.inner_radius = radius
	torus.outer_radius = radius + 0.1
	torus.rings = 96
	torus.ring_segments = 6
	torus.material = _edge_material
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.position = center
	_add_gizmo_part(ring)
	for i in 4:
		var angle := PI * 0.25 + i * PI * 0.5
		var dir := Vector3(sin(angle), 0, cos(angle))
		_add_arrow(center + dir * (radius - 0.3), dir, radius * 0.35 + 0.6,
				_accent_material if i % 2 == 0 else _edge_material)

	_gizmo.global_transform = root.global_transform
	_gizmo.visible = true


func _add_bar(from: Vector3, to: Vector3, material: Material, thickness := 0.05) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(thickness, from.distance_to(to), thickness)
	mesh.material = material
	var bar := MeshInstance3D.new()
	bar.mesh = mesh
	bar.basis = Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	bar.position = (from + to) * 0.5
	_add_gizmo_part(bar)


func _add_arrow(start: Vector3, dir: Vector3, length: float, material: Material) -> void:
	var tip := start + dir * length
	_add_bar(start, tip - dir * 0.35, material, 0.12)
	var head_mesh := PrismMesh.new()
	head_mesh.size = Vector3(0.55, 0.45, 0.04)
	head_mesh.material = material
	var head := MeshInstance3D.new()
	head.mesh = head_mesh
	# Prism menunjuk ke +Y lokal; rebahkan dan arahkan ke dir.
	head.basis = Basis(Vector3.UP, atan2(dir.x, dir.z)) * Basis(Vector3.RIGHT, PI * 0.5)
	head.position = tip - dir * 0.2
	_add_gizmo_part(head)


func _add_gizmo_part(part: GeometryInstance3D) -> void:
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gizmo.add_child(part)


## AABB semua mesh yang terlihat, dalam ruang lokal root.
func _local_aabb(root: Node3D) -> AABB:
	var to_local := root.global_transform.affine_inverse()
	var result := AABB()
	var first := true
	for gi: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		if not gi.is_visible_in_tree() or gi is GPUParticles3D:
			continue
		var box := (to_local * gi.global_transform) * gi.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


func _uses_alpha_or_shader(gi: GeometryInstance3D) -> bool:
	var materials: Array[Material] = [gi.material_override]
	if gi is MeshInstance3D and gi.mesh:
		for i in gi.mesh.get_surface_count():
			materials.append(gi.get_active_material(i))
	for mat in materials:
		if mat is ShaderMaterial:
			return true
		if mat is BaseMaterial3D and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return true
	return false


func _update_status() -> void:
	if status_label == null:
		return
	status_label.text = "Dipilih: %s  —  tahan klik kiri untuk geser, R untuk putar, Esc untuk batal" \
			% _selected.name if _selected else "Klik kiri rumah, pagar, atau pohon untuk memilih"
