@tool
extends Node3D
## Permukaan air sungai atau danau, dibentuk dari data Terrain (group "terrain"):
## sungai = pita mengikuti titik sungai, danau = cakram mengikuti tepi danau.
## Permukaan dibuat sedikit lebih lebar dari tepi nominal; garis pantai sebenarnya
## terbentuk dari perpotongan air dengan tanah yang landai.

enum Kind { RIVER, LAKE }

@export var kind := Kind.RIVER:
	set(value):
		kind = value
		_queue_rebuild()
@export var material: Material:
	set(value):
		material = value
		_queue_rebuild()
## Tambahan lebar di luar tepi nominal (harus lebih kecil dari lebar tebing terrain).
@export var overlap := 4.0
## Kedalaman (meter) yang dianggap "dalam penuh" untuk warna air.
@export var depth_distance := 1.8

var _terrain: Node
var _rebuild_queued := false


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

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var origin := Vector2(_terrain.global_position.x, _terrain.global_position.z)
	var y: float = _terrain.global_position.y + _terrain.water_level - global_position.y
	if kind == Kind.LAKE:
		_build_lake(st, origin, y)
	else:
		_build_river(st, origin, y)

	st.generate_normals()
	st.generate_tangents()
	var instance := MeshInstance3D.new()
	instance.name = "GeneratedWater"
	instance.mesh = st.commit()
	var mat := material
	if kind == Kind.RIVER and material is ShaderMaterial:
		# Riak sungai mengalir searah arus (sepanjang UV.y).
		mat = material.duplicate()
		mat.set_shader_parameter("flow_along_uv", true)
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


func _to_local_3d(p: Vector2, origin: Vector2, y: float) -> Vector3:
	var world := p + origin
	return Vector3(world.x - global_position.x, y, world.y - global_position.z)


## Kedalaman air relatif (0 = tepi, 1 = dalam) di titik lokal-terrain p, dari tinggi terrain.
func _depth_color(p: Vector2, origin: Vector2) -> Color:
	var world := p + origin
	var water_y: float = _terrain.global_position.y + _terrain.water_level
	var depth: float = water_y - _terrain.height_at(world.x, world.y)
	return Color(clampf(depth / depth_distance, 0.0, 1.0), 0, 0)


func _add_vertex(st: SurfaceTool, p: Vector2, origin: Vector2, y: float, uv: Vector2) -> void:
	st.set_color(_depth_color(p, origin))
	st.set_uv(uv)
	st.add_vertex(_to_local_3d(p, origin, y))


func _build_lake(st: SurfaceTool, origin: Vector2, y: float) -> void:
	# Cincin konsentris supaya kedalaman bisa bervariasi dari tengah ke tepi.
	var center: Vector2 = _terrain.lake_center
	var segments := 72
	var rings := 8
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var r0: float = _terrain.lake_shore_radius(a0) + overlap
		var r1: float = _terrain.lake_shore_radius(a1) + overlap
		for k in rings:
			var t0 := float(k) / rings
			var t1 := float(k + 1) / rings
			var p00 := center + Vector2.from_angle(a0) * r0 * t0
			var p01 := center + Vector2.from_angle(a1) * r1 * t0
			var p10 := center + Vector2.from_angle(a0) * r0 * t1
			var p11 := center + Vector2.from_angle(a1) * r1 * t1
			for p in [p00, p10, p11, p00, p11, p01]:
				_add_vertex(st, p, origin, y, p)


func _build_river(st: SurfaceTool, origin: Vector2, y: float) -> void:
	var points: PackedVector2Array = _terrain.get_river_points()
	var half: float = _terrain.river_width * 0.5 + overlap
	var center: Vector2 = _terrain.lake_center
	var across := 6
	var along := 0.0
	var prev_row: Array = []
	var prev_v := 0.0
	var prev_in_lake := true
	for i in points.size():
		var p := points[i]
		var tangent := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		var side := Vector2(-tangent.y, tangent.x) * half
		if i > 0:
			along += p.distance_to(points[i - 1])
		var row: Array = []
		for k in across + 1:
			row.append(p - side + side * 2.0 * k / across)
		# Bagian di dalam danau dilewati supaya dua permukaan air tidak bertumpuk.
		var offset := p - center
		var in_lake: bool = offset.length() < _terrain.lake_shore_radius(offset.angle()) - 1.0
		if i > 0 and not (in_lake and prev_in_lake):
			for k in across:
				var u0 := float(k) / across
				var u1 := float(k + 1) / across
				var quad := [[prev_row[k], Vector2(u0, prev_v)], [prev_row[k + 1], Vector2(u1, prev_v)],
						[row[k + 1], Vector2(u1, along)], [row[k], Vector2(u0, along)]]
				for idx in [0, 2, 1, 0, 3, 2]:
					_add_vertex(st, quad[idx][0], origin, y, quad[idx][1])
		prev_row = row
		prev_v = along
		prev_in_lake = in_lake
