@tool
extends Node3D
## Kebun sayur kecil: petak tanah dengan guludan (baris tanah), sayuran berdaun,
## dan pagar ranting rendah di sekelilingnya. Root ini masuk group "movable".

@export var size := Vector2(4.5, 7.0):
	set(value):
		size = value
		_queue_rebuild()
@export var rows := 5:
	set(value):
		rows = value
		_queue_rebuild()
@export var seed_value := 2:
	set(value):
		seed_value = value
		_queue_rebuild()
@export var soil_material: Material:
	set(value):
		soil_material = value
		_queue_rebuild()
## Material daun ber-alpha untuk sayuran (mis. bush_leaves.tres).
@export var crop_material: Material:
	set(value):
		crop_material = value
		_queue_rebuild()
@export var fence_material: Material:
	set(value):
		fence_material = value
		_queue_rebuild()

const LEAF_CLUSTER_UV := Rect2(0.0, 0.0, 0.54, 1.0)

var _rebuild_queued := false


func _ready() -> void:
	_rebuild()


func _queue_rebuild() -> void:
	if not is_inside_tree() or _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	var model := get_node_or_null("Model")
	if model == null:
		return
	for child in model.get_children():
		if child.owner == null:
			model.remove_child(child)
			child.queue_free()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	# Petak tanah + guludan.
	_add_box(model, Vector3(size.x, 0.08, size.y), Vector3(0, 0.02, 0), soil_material)
	var row_gap := size.x / rows
	for r in rows:
		var x := -size.x * 0.5 + (r + 0.5) * row_gap
		_add_box(model, Vector3(row_gap * 0.55, 0.12, size.y - 0.5), Vector3(x, 0.08, 0), soil_material)

	# Sayuran di atas guludan.
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_crop_mesh()
	var per_row := int((size.y - 0.8) / 0.55)
	mm.instance_count = rows * per_row
	var i := 0
	for r in rows:
		var x := -size.x * 0.5 + (r + 0.5) * row_gap
		for k in per_row:
			var z := -size.y * 0.5 + 0.55 + k * 0.55 + rng.randf_range(-0.05, 0.05)
			var s := rng.randf_range(0.7, 1.15)
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s),
					Vector3(x + rng.randf_range(-0.05, 0.05), 0.13, z)))
			var tint := rng.randf_range(0.85, 1.1)
			mm.set_instance_color(i, Color(tint * 1.05, tint * 1.15, tint * 0.8))
			i += 1
	var crops := MultiMeshInstance3D.new()
	crops.multimesh = mm
	crops.material_override = crop_material
	model.add_child(crops)

	# Pagar ranting rendah.
	var half := size * 0.5 + Vector2(0.35, 0.35)
	var corners := [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)]
	for c in 4:
		var a: Vector2 = corners[c]
		var b: Vector2 = corners[(c + 1) % 4]
		var steps := int(a.distance_to(b) / 0.9) + 1
		for k in steps + 1:
			var p := a.lerp(b, float(k) / steps)
			_add_box(model, Vector3(0.06, 0.75, 0.06), Vector3(p.x, 0.37, p.y), fence_material,
					rng.randf_range(-0.06, 0.06))
		for y in [0.3, 0.6]:
			var mid := (a + b) * 0.5
			var rail_len := a.distance_to(b)
			var rail := _add_box(model, Vector3(rail_len, 0.04, 0.04), Vector3(mid.x, y, mid.y), fence_material)
			rail.rotation.y = -atan2(b.y - a.y, b.x - a.x)


func _add_box(parent: Node, box_size: Vector3, pos: Vector3, mat: Material, tilt := 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh.material = mat
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.rotation.z = tilt
	parent.add_child(instance)
	return instance


## Satu tanaman sayur: kartu daun kecil membentuk roset.
static func _build_crop_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 29
	for i in 9:
		var yaw := TAU * i / 9.0 + rng.randf_range(-0.2, 0.2)
		var dir := Vector3(cos(yaw), rng.randf_range(0.6, 1.2), sin(yaw)).normalized()
		var side := dir.cross(Vector3.UP).normalized()
		var length := rng.randf_range(0.32, 0.45)
		var width := length * 0.65
		var uv := LEAF_CLUSTER_UV
		var base := Vector3.ZERO
		var top := base + dir * length
		var verts := [[base - side * width * 0.5, Vector2(uv.position.x, uv.end.y)], [base + side * width * 0.5, uv.end],
				[top + side * width * 0.5, Vector2(uv.end.x, uv.position.y)], [top - side * width * 0.5, uv.position]]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(1, 1, 1))
			st.set_normal((dir + Vector3.UP).normalized())
			st.set_uv(verts[idx][1])
			st.add_vertex(verts[idx][0])
	st.generate_tangents()
	return st.commit()
