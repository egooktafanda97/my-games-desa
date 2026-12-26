@tool
class_name Terrain
extends StaticBody3D
## Terrain prosedural: area desa datar di tengah, perbukitan di pinggir.
## Membuat mesh + HeightMapShape3D saat dijalankan (dan di editor, karena @tool).
## Node hasil generate tidak punya owner, jadi tidak ikut tersimpan ke .tscn.
## Objek lain bisa memanggil height_at(x, z) untuk tahu tinggi tanah.

## Dipancarkan setelah mesh & collision terrain dibangun ulang (air & vegetasi ikut menyesuaikan).
signal rebuilt

const MAX_PATH_POINTS := 16

## Ukuran sisi terrain (meter).
@export var size := 320.0:
	set(value):
		size = value
		_queue_rebuild()
## Jarak antar vertex (meter). Lebih kecil = lebih halus tapi lebih berat.
@export var cell_size := 2.0:
	set(value):
		cell_size = maxf(value, 0.25)
		_queue_rebuild()
## Radius area datar di tengah; bukit mulai naik setelah ini.
@export var flat_radius := 60.0:
	set(value):
		flat_radius = value
		_queue_rebuild()
## Tinggi maksimum bukit di tepi terrain.
@export var hill_height := 30.0:
	set(value):
		hill_height = value
		_queue_rebuild()
## Gelombang tanah kecil di area desa agar tidak rata sempurna.
@export var micro_height := 0.6:
	set(value):
		micro_height = value
		_queue_rebuild()
## Radius sekitar rumah yang dibuat benar-benar datar.
@export var village_flat_radius := 14.0:
	set(value):
		village_flat_radius = value
		_queue_rebuild()
@export var noise_seed := 3:
	set(value):
		noise_seed = value
		_noise_ready = false
		_queue_rebuild()

@export_group("Jalur Tanah")
## Titik-titik jalur (x, z), maksimal 16. Dipakai shader dan untuk meratakan tanah.
@export var path_points := PackedVector2Array([
	Vector2(-4, 70), Vector2(-3, 52), Vector2(1, 40), Vector2(2.5, 28), Vector2(0, 16),
	Vector2(0, 9), Vector2(-6, 8.5), Vector2(-12.5, 5), Vector2(-13, -8), Vector2(-9, -15),
	Vector2(-8, -22), Vector2(-7, -30), Vector2(-12, -42), Vector2(-18, -62),
]):
	set(value):
		path_points = value
		_queue_rebuild()
@export var path_width := 2.4:
	set(value):
		path_width = value
		_queue_rebuild()

@export_group("Air")
## Tinggi permukaan air (sungai & danau).
@export var water_level := -0.35:
	set(value):
		water_level = value
		_water_shape_dirty = true
		_queue_rebuild()
## Titik-titik sungai (x, z); dihaluskan dengan kurva Catmull-Rom.
@export var river_points := PackedVector2Array([
	Vector2(-175, -35), Vector2(-120, -30), Vector2(-75, -38), Vector2(-40, -26),
	Vector2(-8, -22), Vector2(14, -28), Vector2(27, -38), Vector2(38, -42),
	Vector2(52, -48), Vector2(75, -58), Vector2(110, -50), Vector2(175, -62),
]):
	set(value):
		river_points = value
		_water_shape_dirty = true
		_queue_rebuild()
## Lebar sungai nominal (meter).
@export var river_width := 8.0:
	set(value):
		river_width = value
		_queue_rebuild()
@export var lake_center := Vector2(39, -42):
	set(value):
		lake_center = value
		_queue_rebuild()
## Radius rata-rata danau; tepinya dibuat tidak bulat sempurna dengan noise.
@export var lake_radius := 13.0:
	set(value):
		lake_radius = value
		_queue_rebuild()

@export_group("Material")
## ShaderMaterial dengan shaders/terrain.gdshader.
@export var material: Material:
	set(value):
		material = value
		_queue_rebuild()

var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _noise_ready := false
var _rebuild_queued := false
var _river_smooth := PackedVector2Array()
var _water_shape_dirty := true


func _ready() -> void:
	_rebuild()


## Tinggi tanah di posisi dunia (x, z).
func height_at(x: float, z: float) -> float:
	_ensure_noise()
	var p := Vector2(x, z) - Vector2(global_position.x, global_position.z)
	var dist := p.length()
	# Jarak ke tepi air nominal (negatif = di dalam sungai/danau).
	var water_dist := water_distance(x, z)
	# Bukit melandai di sekitar air, membentuk lembah sungai.
	var hills := (_noise.get_noise_2dv(p) * 0.5 + 0.5) * hill_height \
			* smoothstep(flat_radius, size * 0.5, dist) * smoothstep(10.0, 45.0, water_dist)
	var micro := _detail.get_noise_2dv(p) * micro_height
	# Ratakan halaman rumah dan sepanjang jalur.
	var calm := minf(
			smoothstep(village_flat_radius, village_flat_radius * 2.0, dist),
			smoothstep(path_width, path_width * 3.0, _path_distance(p)))
	var h := hills + micro * calm
	# Gali dasar sungai/danau; tepi landai naik sampai sedikit di atas permukaan air.
	if water_dist < 5.0:
		var in_lake := _lake_distance(p) <= _river_distance(p) - river_width * 0.5
		var bed := water_level - (2.6 if in_lake else 1.5)
		var bank := smoothstep(-3.0, 5.0, water_dist)
		h = lerpf(bed, maxf(h, water_level + 0.5), bank)
	return global_position.y + h


## Jarak (meter) dari titik dunia ke tepi air nominal; negatif berarti di dalam air.
func water_distance(x: float, z: float) -> float:
	_ensure_noise()
	var p := Vector2(x, z) - Vector2(global_position.x, global_position.z)
	return minf(_river_distance(p) - river_width * 0.5, _lake_distance(p))


## Radius tepi danau pada sudut tertentu (tidak bulat sempurna).
func lake_shore_radius(angle: float) -> float:
	_ensure_noise()
	return lake_radius * (1.0 + 0.22 * _detail.get_noise_2d(cos(angle) * 40.0, sin(angle) * 40.0))


## Titik-titik sungai yang sudah dihaluskan (koordinat lokal terrain).
func get_river_points() -> PackedVector2Array:
	_ensure_noise()
	return _river_smooth


func _lake_distance(p: Vector2) -> float:
	var offset := p - lake_center
	return offset.length() - lake_shore_radius(offset.angle())


func _river_distance(p: Vector2) -> float:
	var best := INF
	for i in _river_smooth.size() - 1:
		var a := _river_smooth[i]
		var b := _river_smooth[i + 1]
		# Lewati segmen yang jelas jauh (hemat waktu).
		if p.x < minf(a.x, b.x) - 60.0 or p.x > maxf(a.x, b.x) + 60.0:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(p, a, b)
		best = minf(best, p.distance_to(closest))
	return best


func _update_river_shape() -> void:
	_river_smooth = PackedVector2Array()
	var n := river_points.size()
	if n < 2:
		return
	for i in n - 1:
		var p0 := river_points[maxi(i - 1, 0)]
		var p1 := river_points[i]
		var p2 := river_points[i + 1]
		var p3 := river_points[mini(i + 2, n - 1)]
		for k in 5:
			var t := k / 5.0
			# Catmull-Rom
			var t2 := t * t
			var t3 := t2 * t
			_river_smooth.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t
					+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
					+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	_river_smooth.append(river_points[n - 1])
	_water_shape_dirty = false


func _ensure_noise() -> void:
	if _noise_ready:
		if _water_shape_dirty:
			_update_river_shape()
		return
	_noise.seed = noise_seed
	_noise.frequency = 0.012
	_noise.fractal_octaves = 4
	_detail.seed = noise_seed + 1
	_detail.frequency = 0.05
	_detail.fractal_octaves = 2
	_noise_ready = true
	if _water_shape_dirty:
		_update_river_shape()


func _path_distance(p: Vector2) -> float:
	var best := INF
	for i in mini(path_points.size(), MAX_PATH_POINTS) - 1:
		var closest := Geometry2D.get_closest_point_to_segment(p, path_points[i], path_points[i + 1])
		best = minf(best, p.distance_to(closest))
	return best


func _queue_rebuild() -> void:
	if not is_inside_tree() or _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	_ensure_noise()
	for child in get_children():
		if child.owner == null:
			remove_child(child)
			child.queue_free()

	var n := int(round(size / cell_size)) + 1
	var half := (n - 1) * cell_size * 0.5
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for z in n:
		for x in n:
			heights[z * n + x] = height_at(
					global_position.x - half + x * cell_size,
					global_position.z - half + z * cell_size) - global_position.y

	_build_mesh(n, half, heights)
	_build_collision(n, heights)
	_push_path_to_material()
	rebuilt.emit()


func _build_mesh(n: int, half: float, heights: PackedFloat32Array) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(n * n)
	normals.resize(n * n)
	for z in n:
		for x in n:
			var i := z * n + x
			verts[i] = Vector3(-half + x * cell_size, heights[i], -half + z * cell_size)
			var left := heights[z * n + maxi(x - 1, 0)]
			var right := heights[z * n + mini(x + 1, n - 1)]
			var back := heights[maxi(z - 1, 0) * n + x]
			var front := heights[mini(z + 1, n - 1) * n + x]
			normals[i] = Vector3(left - right, 2.0 * cell_size, back - front).normalized()

	var indices := PackedInt32Array()
	indices.resize((n - 1) * (n - 1) * 6)
	var k := 0
	for z in n - 1:
		for x in n - 1:
			var a := z * n + x
			var c := a + n
			# Urutan searah jarum jam (sisi depan Godot) dilihat dari atas.
			indices[k] = a
			indices[k + 1] = a + 1
			indices[k + 2] = c
			indices[k + 3] = a + 1
			indices[k + 4] = c + 1
			indices[k + 5] = c
			k += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "GeneratedMesh"
	mesh_instance.mesh = mesh
	add_child(mesh_instance)


func _build_collision(n: int, heights: PackedFloat32Array) -> void:
	# HeightMapShape3D berjarak 1 unit per sampel, jadi shape diskalakan seragam
	# sebesar cell_size dan tingginya dibagi cell_size.
	var scaled := PackedFloat32Array()
	scaled.resize(heights.size())
	for i in heights.size():
		scaled[i] = heights[i] / cell_size
	var shape := HeightMapShape3D.new()
	shape.map_width = n
	shape.map_depth = n
	shape.map_data = scaled

	var collision := CollisionShape3D.new()
	collision.name = "GeneratedCollision"
	collision.shape = shape
	collision.scale = Vector3.ONE * cell_size
	add_child(collision)


func _push_path_to_material() -> void:
	var shader_material := material as ShaderMaterial
	if shader_material == null:
		return
	var points := PackedVector2Array()
	points.resize(MAX_PATH_POINTS)
	var count := mini(path_points.size(), MAX_PATH_POINTS)
	for i in count:
		points[i] = path_points[i] + Vector2(global_position.x, global_position.z)
	shader_material.set_shader_parameter("path_points", points)
	shader_material.set_shader_parameter("path_point_count", count)
	shader_material.set_shader_parameter("path_width", path_width)
	shader_material.set_shader_parameter("water_level", global_position.y + water_level)
