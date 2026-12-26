@tool
extends Node3D
## Hutan rimba di sekeliling desa, digambar dengan MultiMesh supaya ribuan pohon tetap ringan.
## - Cincin dekat: pohon lebih detail dan berbayangan.
## - Cincin jauh: pohon versi ringan (kartu daun lebih sedikit) tanpa bayangan.
## - Lapangan desa, jalan, dan air dibiarkan terbuka; ada celah-celah kecil alami.
## Pohon hutan tidak bisa digeser (pohon di MovableProps tetap bisa).

const TreeGen := preload("res://scripts/procedural_tree.gd")
const Vegetation := preload("res://scripts/vegetation_scatter.gd")

@export var seed_value := 9:
	set(value):
		seed_value = value
		_queue_rebuild()
## Radius lapangan terbuka di sekitar rumah (meter).
@export var clearing_radius := 24.0:
	set(value):
		clearing_radius = value
		_queue_rebuild()
## Radius luar hutan (meter).
@export var outer_radius := 150.0:
	set(value):
		outer_radius = value
		_queue_rebuild()
## Batas cincin dekat (detail + bayangan) dan cincin jauh.
@export var near_radius := 75.0:
	set(value):
		near_radius = value
		_queue_rebuild()
## Jarak rata-rata antar pohon di cincin dekat (meter). Makin kecil = makin rapat.
@export var spacing := 4.2:
	set(value):
		spacing = value
		_queue_rebuild()
## Pengali kepadatan (diatur preset grafis; 1 = penuh).
@export_range(0.1, 1.5) var density_scale := 1.0:
	set(value):
		density_scale = value
		_queue_rebuild()
## Detail kartu daun pohon dekat & jauh (1 = sama dengan pohon desa).
@export_range(0.1, 1.0) var near_detail := 0.5:
	set(value):
		near_detail = value
		_queue_rebuild()
@export_range(0.1, 1.0) var far_detail := 0.25:
	set(value):
		far_detail = value
		_queue_rebuild()
## Pohon hutan dekat membuat bayangan (mahal untuk GPU lemah; diatur preset grafis).
@export var cast_shadows := true:
	set(value):
		cast_shadows = value
		_queue_rebuild()
@export_group("Material")
@export var pine_bark: Material
@export var pine_foliage: Material
@export var broadleaf_bark: Material
@export var broadleaf_foliage: Material
@export var bush_material: Material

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

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var region := FastNoiseLite.new()     # petak pinus vs pohon berdaun
	region.seed = seed_value
	region.frequency = 0.02
	var gaps := FastNoiseLite.new()       # celah-celah terbuka kecil
	gaps.seed = seed_value + 5
	gaps.frequency = 0.035

	# Hindari menumpuk dengan pohon desa yang bisa digeser.
	var existing: Array[Vector2] = []
	for node in get_tree().get_nodes_in_group(&"movable"):
		if node is Node3D and node.get("kind") != null:
			existing.append(Vector2(node.global_position.x, node.global_position.z))
	var bridges: Array[Vector2] = []
	for b in get_tree().get_nodes_in_group(&"bridge"):
		bridges.append(Vector2(b.global_position.x, b.global_position.z))

	# Kunci: [jenis, varian, dekat?] -> daftar transform.
	var buckets := {}
	var bush_points: Array[Transform3D] = []
	var center := Vector2(global_position.x, global_position.z)
	var terrain_origin := Vector2(_terrain.global_position.x, _terrain.global_position.z)
	var near_cell := spacing / sqrt(density_scale)
	var far_cell := near_cell * 1.35
	var y0 := -outer_radius
	while y0 < outer_radius:
		var x0 := -outer_radius
		var row_dist := absf(y0)
		var cell := near_cell if row_dist < near_radius else far_cell
		while x0 < outer_radius:
			var local := Vector2(x0, y0)
			var d := local.length()
			cell = near_cell if d < near_radius else far_cell
			var p := center + local + Vector2(rng.randf_range(0, cell), rng.randf_range(0, cell))
			x0 += cell
			d = (p - center).length()
			if d < clearing_radius or d > outer_radius:
				continue
			# Tepi lapangan dibuat tidak bulat sempurna.
			if d < clearing_radius + 8.0 and rng.randf() < 0.6:
				continue
			if gaps.get_noise_2dv(p) > 0.45:
				continue
			var wd: float = _terrain.water_distance(p.x, p.y)
			if wd < 2.5:
				continue
			if _terrain._path_distance(p - terrain_origin) < 5.0:
				continue
			if _too_close(p, existing, 3.0) or _too_close(p, bridges, 11.0):
				continue
			var near := d < near_radius
			var pine := region.get_noise_2dv(p) + rng.randf_range(-0.25, 0.25) > -0.1
			# Pohon berdaun lebih sering di dekat air.
			if wd < 14.0 and rng.randf() < 0.55:
				pine = false
			var kind := TreeGen.Kind.PINE if pine else TreeGen.Kind.BROADLEAF
			var variant := rng.randi() % TreeGen.VARIANTS
			var tree_scale := rng.randf_range(0.75, 1.25)
			if rng.randf() < 0.15:
				tree_scale = rng.randf_range(0.4, 0.6)   # pohon muda
			var h: float = _terrain.height_at(p.x, p.y)
			var xform := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * tree_scale),
					Vector3(p.x - global_position.x, h - global_position.y, p.y - global_position.z))
			var key := [kind, variant, near]
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(xform)
			if near and rng.randf() < 0.35:
				var off := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.2, 2.8)
				var bh: float = _terrain.height_at(p.x + off.x, p.y + off.y)
				bush_points.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(
						Vector3.ONE * rng.randf_range(0.7, 1.3)),
						Vector3(p.x + off.x - global_position.x, bh - global_position.y, p.y + off.y - global_position.z)))
		y0 += near_cell if row_dist < near_radius else far_cell

	var total := 0
	for key in buckets:
		var transforms: Array = buckets[key]
		total += transforms.size()
		var kind: int = key[0]
		var near: bool = key[2]
		var mesh := TreeGen.get_mesh(kind, key[1], near_detail if near else far_detail)
		# MultiMesh tidak punya override per-surface, jadi material dipasang di mesh.
		# Aman: pohon desa memakai override sendiri dan tingkat detail yang berbeda.
		mesh.surface_set_material(0, pine_bark if kind == TreeGen.Kind.PINE else broadleaf_bark)
		mesh.surface_set_material(1, pine_foliage if kind == TreeGen.Kind.PINE else broadleaf_foliage)
		var instance := _multimesh(mesh, transforms)
		instance.name = "Forest_%s_%d_%s" % ["pine" if kind == TreeGen.Kind.PINE else "broadleaf", key[1], "near" if near else "far"]
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near and cast_shadows \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)

	if not bush_points.is_empty():
		var bushes := _multimesh(Vegetation._build_bush_mesh(), bush_points)
		bushes.name = "ForestBushes"
		bushes.material_override = bush_material
		bushes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bushes.visibility_range_end = near_radius
		add_child(bushes)
	if not Engine.is_editor_hint():
		print("Hutan: %d pohon, %d semak" % [total, bush_points.size()])


func _multimesh(mesh: Mesh, transforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = mm
	return instance


static func _too_close(p: Vector2, points: Array[Vector2], radius: float) -> bool:
	for q in points:
		if p.distance_squared_to(q) < radius * radius:
			return true
	return false
