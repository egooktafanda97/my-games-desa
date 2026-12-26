@tool
extends Node3D
## Menyebar vegetasi kecil di sekitar desa memakai MultiMesh (ribuan instance, ringan):
## rumpun rumput, bunga liar, alang-alang di tepi air, dan semak.
## Menghindari air, jalan tanah, ladang (group "fields"), dan halaman rumah.
## Tinggi tiap instance mengikuti Terrain (group "terrain").

@export var seed_value := 3:
	set(value):
		seed_value = value
		_queue_rebuild()
## Radius area sebaran dari pusat desa (meter).
@export var radius := 70.0:
	set(value):
		radius = value
		_queue_rebuild()
@export_group("Jumlah")
@export var grass_count := 40000:
	set(value):
		grass_count = value
		_queue_rebuild()
@export var flower_count := 2500:
	set(value):
		flower_count = value
		_queue_rebuild()
@export var reed_count := 2200:
	set(value):
		reed_count = value
		_queue_rebuild()
@export var bush_count := 180:
	set(value):
		bush_count = value
		_queue_rebuild()
@export var rock_count := 260:
	set(value):
		rock_count = value
		_queue_rebuild()
@export var lily_count := 170:
	set(value):
		lily_count = value
		_queue_rebuild()
@export var fern_count := 2000:
	set(value):
		fern_count = value
		_queue_rebuild()
@export var weed_count := 3000:
	set(value):
		weed_count = value
		_queue_rebuild()
@export var log_count := 45:
	set(value):
		log_count = value
		_queue_rebuild()
@export var stump_count := 60:
	set(value):
		stump_count = value
		_queue_rebuild()
@export_group("Material")
## foliage_wind.gdshader dengan warna vertex (rumput, bunga).
@export var grass_material: Material:
	set(value):
		grass_material = value
		_queue_rebuild()
@export var reed_material: Material:
	set(value):
		reed_material = value
		_queue_rebuild()
## Material daun ber-alpha untuk semak.
@export var bush_material: Material:
	set(value):
		bush_material = value
		_queue_rebuild()
@export var rock_material: Material:
	set(value):
		rock_material = value
		_queue_rebuild()
@export var lily_material: Material:
	set(value):
		lily_material = value
		_queue_rebuild()
## Kulit kayu untuk batang tumbang & tunggul.
@export var log_material: Material:
	set(value):
		log_material = value
		_queue_rebuild()
@export_group("Jarak Tampil")
## Rumput & bunga memudar setelah jarak ini (hemat GPU).
@export var small_plant_view_distance := 70.0:
	set(value):
		small_plant_view_distance = value
		_queue_rebuild()
## Pengali jumlah semua tanaman (diatur preset grafis; 1 = penuh).
@export_range(0.05, 1.0) var density_scale := 1.0:
	set(value):
		density_scale = value
		_queue_rebuild()
## Bayangan untuk tanaman kecil-sedang (pakis, alang-alang, semak). Mahal di GPU lemah.
@export var plant_shadows := true:
	set(value):
		plant_shadows = value
		_queue_rebuild()

const LEAF_CLUSTER_UV := Rect2(0.0, 0.0, 0.54, 1.0)

var _terrain: Node
var _rebuild_queued := false
var _patch_noise := FastNoiseLite.new()


func _ready() -> void:
	_terrain = get_tree().get_first_node_in_group(&"terrain")
	if _terrain and not _terrain.rebuilt.is_connected(_queue_rebuild):
		_terrain.rebuilt.connect(_queue_rebuild)
	_queue_rebuild()


func _queue_rebuild() -> void:
	if not is_inside_tree() or _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	for child in get_children():
		if child.owner == null:
			remove_child(child)
			child.queue_free()
	if _terrain == null:
		return
	_patch_noise.seed = seed_value
	_patch_noise.frequency = 0.04

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	_scatter("Grass", _build_grass_mesh(), grass_material, grass_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > 1.0 and _patch(p) > 0.22,
			Vector2(0.9, 1.7), Color(0.85, 0.9, 0.8), Color(1.1, 1.05, 0.85), false, small_plant_view_distance)
	_scatter("Flowers", _build_flower_mesh(), grass_material, flower_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > 2.0 and _patch(p + Vector2(91, 37)) > 0.62,
			Vector2(0.8, 1.2), Color(1, 1, 1), Color(1, 1, 1), false, small_plant_view_distance, true)
	_scatter("Reeds", _build_reed_mesh(), reed_material, reed_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > -0.5 and wd < 4.5 and _patch(p * 2.5 + Vector2(13, 71)) > 0.5,
			Vector2(0.8, 1.3), Color(0.9, 0.9, 0.85), Color(1.1, 1.05, 0.9), true, 140.0, false, true)
	_scatter("Bushes", _build_bush_mesh(), bush_material, bush_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > 3.0 and p.length() > 14.0,
			Vector2(0.7, 1.4), Color(0.8, 0.85, 0.8), Color(1.05, 1.05, 1.0), true, 220.0)
	# Batu: sebagian besar di tepi sungai/danau, sisanya tersebar di padang.
	_scatter("RocksShore", _build_rock_mesh(), rock_material, int(rock_count * 0.7), rng,
			func(p: Vector2, wd: float) -> bool: return wd > -1.5 and wd < 3.5,
			Vector2(0.25, 1.1), Color(0.75, 0.75, 0.72), Color(1.0, 0.98, 0.95), true, 200.0, false, true)
	_scatter("RocksField", _build_rock_mesh(), rock_material, int(rock_count * 0.3), rng,
			func(p: Vector2, wd: float) -> bool: return wd > 4.0 and p.length() > 12.0,
			Vector2(0.3, 1.3), Color(0.75, 0.75, 0.72), Color(1.0, 0.98, 0.95), true, 200.0)
	# Pakis bergerombol di tempat agak jauh dari rumah (pinggir hutan).
	_scatter("Ferns", _build_fern_mesh(), grass_material, fern_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > 2.0 and p.length() > 13.0 and _patch(p * 0.7 + Vector2(-40, 5)) > 0.48,
			Vector2(0.7, 1.4), Color(0.8, 0.9, 0.75), Color(1.05, 1.1, 0.9), true, 90.0)
	# Rumput liar tinggi berbiji.
	_scatter("Weeds", _build_weed_mesh(), grass_material, weed_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > 1.5 and p.length() > 9.0 and _patch(p * 1.3 + Vector2(17, -60)) > 0.45,
			Vector2(0.8, 1.3), Color(0.9, 0.9, 0.85), Color(1.1, 1.05, 0.9), false, small_plant_view_distance)
	_scatter("Logs", _build_log_mesh(), log_material, log_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > 3.0 and p.length() > 16.0,
			Vector2(0.7, 1.3), Color(0.85, 0.85, 0.85), Color(1, 1, 1), true, 220.0)
	_scatter("Stumps", _build_stump_mesh(), log_material, stump_count, rng,
			func(p: Vector2, wd: float) -> bool: return wd > 3.0 and p.length() > 14.0,
			Vector2(0.7, 1.4), Color(0.85, 0.85, 0.85), Color(1, 1, 1), true, 220.0)
	# Menutup area kosong: semak, pakis & batu di bawah pohon dan di ujung jembatan.
	var tree_points: Array[Vector2] = []
	for node in get_tree().get_nodes_in_group(&"movable"):
		if node is Node3D and node.get("kind") != null:
			tree_points.append(Vector2(node.global_position.x, node.global_position.z))
	var bridge_points: Array[Vector2] = []
	for bridge in get_tree().get_nodes_in_group(&"bridge"):
		var b3 := bridge as Node3D
		for end in [-1.0, 1.0]:
			for side in [-1.0, 1.0]:
				var local := Vector3(side * rng.randf_range(2.0, 3.5), 0, end * rng.randf_range(8.0, 10.0))
				var w := b3.global_transform * local
				bridge_points.append(Vector2(w.x, w.z))
	_scatter_around("BushesUnderTrees", _build_bush_mesh(), bush_material, tree_points, 0.6, 1.5, 3.5, rng,
			Vector2(0.6, 1.2), true, 160.0)
	_scatter_around("FernsUnderTrees", _build_fern_mesh(), grass_material, tree_points, 1.6, 0.8, 3.0, rng,
			Vector2(0.8, 1.3), true, 90.0)
	_scatter_around("RocksUnderTrees", _build_rock_mesh(), rock_material, tree_points, 0.3, 1.0, 3.0, rng,
			Vector2(0.3, 0.8), true, 160.0)
	_scatter_around("BushesBridge", _build_bush_mesh(), bush_material, bridge_points, 2.5, 0.0, 1.8, rng,
			Vector2(0.7, 1.2), true, 200.0)
	_scatter_around("RocksBridge", _build_rock_mesh(), rock_material, bridge_points, 2.0, 0.0, 2.2, rng,
			Vector2(0.35, 0.9), true, 200.0)
	_scatter("LilyPads", _build_lily_mesh(), lily_material, lily_count, rng,
			func(p: Vector2, wd: float) -> bool: return true,
			Vector2(0.6, 1.3), Color(0.85, 0.95, 0.8), Color(1.1, 1.05, 0.85), false, 160.0, false, false, true)


## Sebar satu jenis tanaman. `accept(p, water_dist)` memutuskan posisi diterima.
func _scatter(node_name: String, mesh: Mesh, mat: Material, count: int, rng: RandomNumberGenerator,
		accept: Callable, scale_range: Vector2, tint_a: Color, tint_b: Color, shadows: bool,
		view_distance: float, flower_colors := false, near_water := false, on_water := false) -> void:
	count = int(count * density_scale)
	shadows = shadows and plant_shadows
	if count <= 0 or mesh == null:
		return
	var origin := Vector2(global_position.x, global_position.z)
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts := 0
	var river: PackedVector2Array = _terrain.get_river_points()
	while transforms.size() < count and attempts < count * 12:
		attempts += 1
		var p: Vector2
		if on_water:
			# Di permukaan danau, dekat tepi.
			var a := rng.randf() * TAU
			p = _terrain.lake_center + Vector2.from_angle(a) \
					* (_terrain.lake_shore_radius(a) - rng.randf_range(1.5, 7.0))
			p += Vector2(_terrain.global_position.x, _terrain.global_position.z)
		elif near_water:
			# Ambil titik di sekitar sungai/danau supaya alang-alang cepat terkumpul.
			if rng.randf() < 0.45:
				p = _terrain.lake_center + Vector2.from_angle(rng.randf() * TAU) \
						* (_terrain.lake_radius + rng.randf_range(-2.0, 8.0))
			else:
				var i := rng.randi() % maxi(river.size() - 1, 1)
				p = river[i].lerp(river[i + 1], rng.randf()) \
						+ Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(2.0, 9.0)
			p += Vector2(_terrain.global_position.x, _terrain.global_position.z)
		else:
			# Lebih rapat dekat desa, menipis ke luar.
			p = origin + Vector2.from_angle(rng.randf() * TAU) * pow(rng.randf(), 0.7) * radius
		var wd: float = _terrain.water_distance(p.x, p.y)
		if not accept.call(p, wd) or _is_blocked(p):
			continue
		var water_y: float = _terrain.global_position.y + _terrain.water_level
		var h: float = _terrain.height_at(p.x, p.y)
		if near_water and h < water_y - 0.3:
			continue
		if on_water:
			if h > water_y - 0.4:
				continue
			h = water_y + 0.015
		var basis := Basis(Vector3.UP, rng.randf() * TAU) \
				* Basis(Vector3.RIGHT, 0.0 if on_water else rng.randf_range(-0.12, 0.12))
		basis = basis.scaled(Vector3.ONE * rng.randf_range(scale_range.x, scale_range.y))
		transforms.append(Transform3D(basis, Vector3(p.x - global_position.x, h - global_position.y,
				p.y - global_position.z)))
		if flower_colors:
			colors.append([Color(1, 0.95, 0.4), Color(1, 1, 1), Color(0.75, 0.6, 1), Color(1, 0.6, 0.7)][rng.randi() % 4])
		else:
			colors.append(tint_a.lerp(tint_b, rng.randf()))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = mm
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = view_distance
	instance.visibility_range_end_margin = view_distance * 0.2
	instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(instance)


## Sebar tanaman di sekitar titik-titik (pangkal pohon, ujung jembatan).
## `per_point` boleh pecahan: 0.6 berarti rata-rata 0,6 instance per titik.
func _scatter_around(node_name: String, mesh: Mesh, mat: Material, centers: Array[Vector2], per_point: float,
		min_r: float, max_r: float, rng: RandomNumberGenerator, scale_range: Vector2, shadows: bool,
		view_distance: float) -> void:
	if centers.is_empty() or mesh == null:
		return
	per_point *= density_scale
	shadows = shadows and plant_shadows
	var transforms: Array[Transform3D] = []
	for c in centers:
		var n := int(per_point) + (1 if rng.randf() < per_point - int(per_point) else 0)
		for k in n:
			var p := c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(min_r, max_r)
			if _terrain.water_distance(p.x, p.y) < 1.0 or _is_blocked(p):
				continue
			var h: float = _terrain.height_at(p.x, p.y)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
					Vector3.ONE * rng.randf_range(scale_range.x, scale_range.y))
			transforms.append(Transform3D(basis, Vector3(p.x - global_position.x, h - global_position.y,
					p.y - global_position.z)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		var tint := rng.randf_range(0.8, 1.05)
		mm.set_instance_color(i, Color(tint, tint, tint * 0.95))
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = mm
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = view_distance
	instance.visibility_range_end_margin = view_distance * 0.2
	instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(instance)


## Nilai 0..1 berpola petak, supaya rumput & bunga tumbuh bergerombol.
func _patch(p: Vector2) -> float:
	return _patch_noise.get_noise_2dv(p) * 0.5 + 0.5


func _is_blocked(p: Vector2) -> bool:
	# Halaman rumah (pusat desa).
	if p.length() < 7.0:
		return true
	# Jalan tanah.
	var local: Vector2 = p - Vector2(_terrain.global_position.x, _terrain.global_position.z)
	if _terrain._path_distance(local) < _terrain.path_width:
		return true
	# Ladang gandum.
	for field in get_tree().get_nodes_in_group(&"fields"):
		var f := field as Node3D
		var fl := f.global_transform.affine_inverse() * Vector3(p.x, 0, p.y)
		var half: Vector2 = f.get("size") * 0.5 + Vector2(1.0, 1.0)
		if absf(fl.x) < half.x and absf(fl.z) < half.y:
			return true
	return false


# --- Mesh tanaman ------------------------------------------------------------

## Pita daun/batang dari pangkal ke ujung dengan lebar mengecil; warna vertex gradasi.
static func _add_blade(st: SurfaceTool, root: Vector3, lean: Vector3, height: float, width: float,
		yaw: float, base_col: Color, tip_col: Color, segments := 3, tip_width_factor := 0.0) -> void:
	var side := Vector3.RIGHT.rotated(Vector3.UP, yaw)
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_c := base_col
	for s in segments + 1:
		var t := float(s) / segments
		var c := root + Vector3.UP * height * t + lean * t * t
		var w := width * lerpf(1.0, tip_width_factor, t) * 0.5
		var l := c - side * w
		var r := c + side * w
		var col := base_col.lerp(tip_col, t)
		if s > 0:
			var quad := [[prev_l, prev_c, 0.0], [prev_r, prev_c, 0.0], [r, col, 1.0], [l, col, 1.0]]
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_color(quad[idx][1])
				st.set_normal((Vector3.UP + side.cross(Vector3.UP) * 0.3).normalized())
				st.set_uv(Vector2(0, 1.0 - quad[idx][2]))
				st.add_vertex(quad[idx][0])
		prev_l = l
		prev_r = r
		prev_c = col


static func _build_grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for b in 7:
		var yaw := rng.randf() * TAU
		var root := Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
		var lean := Vector3.FORWARD.rotated(Vector3.UP, yaw) * rng.randf_range(0.05, 0.2)
		_add_blade(st, root, lean, rng.randf_range(0.3, 0.65), rng.randf_range(0.035, 0.055), yaw + PI * 0.5,
				Color(0.2, 0.28, 0.09), Color(0.58, 0.64, 0.3), 2)
	return st.commit()


static func _build_flower_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	for b in 5:
		var yaw := rng.randf() * TAU
		var root := Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.1, 0.1))
		var height := rng.randf_range(0.25, 0.45)
		_add_blade(st, root, Vector3.ZERO, height, 0.012, yaw, Color(0.25, 0.35, 0.12), Color(0.35, 0.45, 0.18), 2, 1.0)
		# Kepala bunga: dua kartu kecil bersilang berwarna terang (diwarnai warna instance).
		for k in 2:
			_add_blade(st, root + Vector3.UP * (height - 0.02), Vector3.ZERO, 0.07, 0.08, yaw + k * PI * 0.5,
					Color(0.95, 0.95, 0.95), Color(0.95, 0.95, 0.95), 1, 1.0)
	return st.commit()


static func _build_reed_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for b in 10:
		var yaw := rng.randf() * TAU
		var root := Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
		var lean := Vector3.FORWARD.rotated(Vector3.UP, yaw) * rng.randf_range(0.1, 0.35)
		_add_blade(st, root, lean, rng.randf_range(1.0, 1.7), rng.randf_range(0.04, 0.06), yaw + PI * 0.5,
				Color(0.28, 0.32, 0.14), Color(0.62, 0.6, 0.32), 4)
	# Dua batang dengan bonggol cokelat (cattail).
	for b in 2:
		var yaw := rng.randf() * TAU
		var root := Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.1, 0.1))
		var h := rng.randf_range(1.3, 1.8)
		_add_blade(st, root, Vector3.ZERO, h, 0.015, yaw, Color(0.3, 0.34, 0.15), Color(0.45, 0.45, 0.22), 3, 1.0)
		for k in 2:
			_add_blade(st, root + Vector3.UP * h, Vector3.ZERO, 0.22, 0.05, yaw + k * PI * 0.5,
					Color(0.3, 0.18, 0.1), Color(0.3, 0.18, 0.1), 1, 1.0)
	return st.commit()


static func _build_bush_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	var center := Vector3(0, 0.55, 0)
	for i in 46:
		var dir := Vector3(rng.randfn(), absf(rng.randfn()) * 0.7 + 0.1, rng.randfn()).normalized()
		var base := center + dir * Vector3(0.75, 0.5, 0.75) * rng.randf_range(0.2, 1.0) - Vector3(0, 0.4, 0)
		var up := (dir + Vector3.UP).normalized()
		var side := up.cross(Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)).normalized()
		var length := rng.randf_range(0.8, 1.2)
		var width := length * 0.6
		var shade := lerpf(0.55, 1.0, clampf(dir.y + 0.3, 0.0, 1.0))
		var col := Color(shade, shade, shade)
		for s in [side, up.cross(side).normalized()]:
			var half: Vector3 = s * width * 0.5
			var top := base + up * length
			var uv := LEAF_CLUSTER_UV
			var verts := [[base - half, Vector2(uv.position.x, uv.end.y)], [base + half, uv.end],
					[top + half, Vector2(uv.end.x, uv.position.y)], [top - half, uv.position]]
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_color(col)
				st.set_normal(((base - center).normalized() + Vector3.UP * 0.5).normalized())
				st.set_uv(verts[idx][1])
				st.add_vertex(verts[idx][0])
	st.generate_tangents()
	return st.commit()


## Batu tidak beraturan: bola yang dideformasi noise, bagian bawah dipipihkan.
static func _build_rock_mesh() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 14
	sphere.rings = 8
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = 23
	noise.frequency = 1.6
	for i in verts.size():
		var v := verts[i]
		var bump := 1.0 + noise.get_noise_3dv(v * 2.0) * 0.35
		v *= Vector3(1.25, 0.7, 1.0) * bump
		v.y = maxf(v.y, -0.12)
		verts[i] = v + Vector3(0, 0.12, 0)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = null
	arrays[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


## Daun teratai: cakram datar dengan satu celah, warna sedikit bervariasi.
static func _build_lily_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 14
	var notch := 1
	for i in segments:
		if i < notch:
			continue
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var r0 := 0.42 * (1.0 + 0.06 * sin(i * 2.3))
		var r1 := 0.42 * (1.0 + 0.06 * sin((i + 1) * 2.3))
		for v in [[Vector3.ZERO, 0.85], [Vector3(cos(a0) * r0, 0, sin(a0) * r0), 1.0],
				[Vector3(cos(a1) * r1, 0, sin(a1) * r1), 1.0]]:
			st.set_color(Color(0.36, 0.5, 0.22) * v[1])
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	return st.commit()


## Pakis: beberapa pelepah melengkung, tiap pelepah berisi anak daun yang mengecil ke ujung.
static func _build_fern_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for f in 6:
		var yaw := TAU * f / 6.0 + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(yaw), 0, sin(yaw))
		var side := out.cross(Vector3.UP)
		var length := rng.randf_range(0.7, 1.05)
		var steps := 7
		for k in steps:
			var t0 := float(k) / steps
			var t1 := float(k + 1) / steps
			# Lengkung: naik lalu merunduk.
			var c0 := out * length * t0 + Vector3.UP * (sin(t0 * PI * 0.8) * 0.45 * length)
			var c1 := out * length * t1 + Vector3.UP * (sin(t1 * PI * 0.8) * 0.45 * length)
			var leaflet := 0.2 * length * (1.0 - t0 * 0.85)
			var col := Color(0.2, 0.32, 0.1).lerp(Color(0.42, 0.56, 0.2), t0)
			for s_sign in [-1.0, 1.0]:
				var tip: Vector3 = (c0 + c1) * 0.5 + side * s_sign * leaflet + Vector3.DOWN * leaflet * 0.25
				var tri := [c0, c1, tip] if s_sign > 0.0 else [c0, tip, c1]
				for v in tri:
					st.set_color(col)
					st.set_normal(Vector3.UP)
					st.add_vertex(v)
	return st.commit()


## Rumput liar: batang tinggi kurus dengan bulir biji kecokelatan, plus daun di bawah.
static func _build_weed_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	for b in 6:
		var yaw := rng.randf() * TAU
		var root := Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
		var lean := Vector3.FORWARD.rotated(Vector3.UP, yaw) * rng.randf_range(0.05, 0.2)
		_add_blade(st, root, lean, rng.randf_range(0.35, 0.55), 0.04, yaw + PI * 0.5,
				Color(0.22, 0.3, 0.1), Color(0.5, 0.56, 0.25), 2)
	for b in 4:
		var yaw := rng.randf() * TAU
		var root := Vector3(rng.randf_range(-0.08, 0.08), 0, rng.randf_range(-0.08, 0.08))
		var h := rng.randf_range(0.8, 1.2)
		var lean := Vector3.FORWARD.rotated(Vector3.UP, yaw) * rng.randf_range(0.05, 0.15)
		_add_blade(st, root, lean, h, 0.012, yaw, Color(0.3, 0.35, 0.15), Color(0.55, 0.52, 0.3), 3, 1.0)
		for k in 2:
			_add_blade(st, root + lean + Vector3.UP * (h - 0.05), Vector3.ZERO, 0.18, 0.05, yaw + k * PI * 0.5,
					Color(0.62, 0.55, 0.35), Color(0.75, 0.68, 0.45), 1, 0.3)
	return st.commit()


## Batang kayu tumbang: silinder tidur di sumbu X, bertumpu di tanah.
static func _build_log_mesh() -> ArrayMesh:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22
	cyl.bottom_radius = 0.27
	cyl.height = 3.6
	cyl.radial_segments = 10
	cyl.rings = 1
	# Putar -90° di sumbu Z (y -> x) lalu angkat setinggi radius.
	return _baked(cyl, Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(0, 0.22, 0)))


static func _build_stump_mesh() -> ArrayMesh:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.28
	cyl.bottom_radius = 0.36
	cyl.height = 0.55
	cyl.radial_segments = 10
	cyl.rings = 1
	return _baked(cyl, Transform3D(Basis.IDENTITY, Vector3(0, 0.22, 0)))


## Salin mesh primitif dengan transform yang sudah "dipanggang" ke vertex-nya.
static func _baked(primitive: PrimitiveMesh, xform: Transform3D) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.create_from(primitive, 0)
	var mesh := st.commit()
	var tool := MeshDataTool.new()
	tool.create_from_surface(mesh, 0)
	for i in tool.get_vertex_count():
		tool.set_vertex(i, xform * tool.get_vertex(i))
		tool.set_vertex_normal(i, (xform.basis * tool.get_vertex_normal(i)).normalized())
	var result := ArrayMesh.new()
	tool.commit_to_surface(result)
	return result
