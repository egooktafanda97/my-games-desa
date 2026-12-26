@tool
extends Node3D
## Pohon prosedural siap-game: batang & cabang (mesh tabung) + kartu ranting/daun
## bertekstur foto (atlas Poly Haven). Dua jenis: pinus dan pohon berdaun.
##
## Mesh dibuat saat runtime (dan di editor, karena @tool) lalu dipakai bersama:
## pohon dengan jenis + varian yang sama memakai mesh yang sama, jadi ringan.
## Node hasil generate tidak punya owner, jadi tidak ikut tersimpan ke .tscn.

enum Kind { PINE, BROADLEAF }

## Jumlah varian bentuk per jenis; seed_value dipetakan ke salah satunya.
const VARIANTS := 6

# Area atlas tekstur (x0, y0, x1, y1) yang berisi satu ranting/cabang daun.
# Pangkal ranting ada di bawah (y1), ujungnya di atas (y0).
const PINE_TWIG_UV := Rect2(0.035, 0.051, 0.176, 0.39)
const LEAF_CLUSTER_UV := Rect2(0.0, 0.0, 0.54, 1.0)

@export var kind := Kind.PINE:
	set(value):
		kind = value
		_queue_rebuild()
@export var seed_value := 0:
	set(value):
		seed_value = value
		_queue_rebuild()
@export var bark_material: Material:
	set(value):
		bark_material = value
		_queue_rebuild()
@export var foliage_material: Material:
	set(value):
		foliage_material = value
		_queue_rebuild()

## Jarak (meter) setelah pohon tidak lagi digambar; 0 = selalu. Diatur preset grafis.
static var view_distance := 0.0

static var _mesh_cache := {}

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


	var instance := MeshInstance3D.new()
	instance.name = "GeneratedTree"
	instance.mesh = get_mesh(kind, seed_value)
	instance.set_surface_override_material(0, bark_material)
	instance.set_surface_override_material(1, foliage_material)
	if view_distance > 0.0:
		instance.visibility_range_end = view_distance
		instance.visibility_range_end_margin = view_distance * 0.15
		instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	model.add_child(instance)


## Mesh pohon bersama (di-cache) untuk jenis, varian, dan tingkat detail tertentu.
## detail 1.0 = penuh; lebih kecil = lebih sedikit kartu daun (untuk hutan/LOD jauh),
## kartu dibuat lebih besar supaya tajuk tetap terlihat rimbun.
static func get_mesh(tree_kind: Kind, variant: int, detail := 1.0) -> ArrayMesh:
	var key := [tree_kind, posmod(variant, VARIANTS), snappedf(detail, 0.05)]
	if not _mesh_cache.has(key):
		_mesh_cache[key] = _build_mesh(tree_kind, posmod(variant, VARIANTS), detail)
	return _mesh_cache[key]


static func _build_mesh(tree_kind: Kind, variant: int, detail := 1.0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 * (tree_kind + 1) + variant
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	var foliage := SurfaceTool.new()
	foliage.begin(Mesh.PRIMITIVE_TRIANGLES)

	if tree_kind == Kind.PINE:
		_build_pine(rng, bark, foliage, detail)
	else:
		_build_broadleaf(rng, bark, foliage, detail)

	bark.generate_tangents()
	foliage.generate_tangents()
	var mesh := bark.commit()
	foliage.commit(mesh)
	return mesh


# --- Pinus -------------------------------------------------------------------

static func _build_pine(rng: RandomNumberGenerator, bark: SurfaceTool, foliage: SurfaceTool, detail := 1.0) -> void:
	var card_boost := 1.0 + (1.0 - detail) * 0.3
	var trunk_sides := 8 if detail > 0.6 else 5
	var branch_sides := 4 if detail > 0.6 else 3
	var height := rng.randf_range(13.0, 18.0)
	var base_radius := 0.022 * height
	# Batang sedikit melengkung.
	var lean := Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
	var trunk: Array[Vector3] = []
	var radii: Array[float] = []
	for i in 9:
		var t := i / 8.0
		trunk.append(Vector3(0, height * t, 0) + lean * t * t)
		radii.append(lerpf(base_radius, 0.04, pow(t, 0.8)))
	_add_tube(bark, trunk, radii, trunk_sides, 2.0)

	# Cabang bertingkat (whorl) di 45%..95% tinggi; makin ke atas makin pendek.
	var crown_start := rng.randf_range(0.42, 0.55)
	var crown_radius := rng.randf_range(2.6, 3.6)
	var y := height * crown_start
	while y < height * 0.96:
		var t := inverse_lerp(height * crown_start, height, y)
		var axis := Vector3(0, y, 0) + lean * pow(y / height, 2.0)
		var count := rng.randi_range(4, 6)
		var offset := rng.randf() * TAU
		for b in count:
			var angle := offset + b * TAU / count + rng.randf_range(-0.3, 0.3)
			var length := crown_radius * pow(1.0 - t, 0.85) * rng.randf_range(0.8, 1.1) + 0.5
			var droop := lerpf(-0.3, 0.45, t) + rng.randf_range(-0.1, 0.1)
			var dir := Vector3(cos(angle), droop, sin(angle)).normalized()
			var tip := axis + dir * length + Vector3(0, -0.15 * length * (1.0 - t), 0)
			_add_tube(bark, [axis, axis.lerp(tip, 0.5) + Vector3(0, 0.05, 0), tip],
					[0.012 * length + 0.03, 0.02, 0.008], branch_sides, 1.0)
			# Kartu ranting jarum sepanjang cabang.
			var cards := maxi(1, int((length / 0.28 + 3.0) * detail))
			for k in cards:
				var s := (k + 0.7) / cards
				var pos := axis.lerp(tip, s)
				var card_dir := (dir + Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.0, 0.35),
						rng.randf_range(-0.4, 0.4))).normalized()
				var size := rng.randf_range(1.25, 1.75) * lerpf(1.0, 0.75, s) * card_boost
				_add_card_pair(foliage, rng, pos, card_dir, size, size * 0.5, PINE_TWIG_UV,
						axis, height, 0.6 + 0.4 * s)
		y += rng.randf_range(0.55, 0.85)

	# Pucuk pohon.
	var top := trunk[trunk.size() - 1]
	for k in 6:
		var dir := (Vector3.UP * 2.0 + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))).normalized()
		_add_card_pair(foliage, rng, top - Vector3(0, 0.6, 0), dir, 1.1, 0.5, PINE_TWIG_UV,
				top, height, 1.0)


# --- Pohon berdaun -----------------------------------------------------------

static func _build_broadleaf(rng: RandomNumberGenerator, bark: SurfaceTool, foliage: SurfaceTool, detail := 1.0) -> void:
	var card_boost := 1.0 + (1.0 - detail) * 0.25
	var trunk_height := rng.randf_range(2.4, 3.4)
	var height := rng.randf_range(9.0, 12.0)
	var crown_center := Vector3(0, trunk_height + (height - trunk_height) * 0.5, 0)
	var crown_radius := Vector3(rng.randf_range(3.2, 4.2), (height - trunk_height) * 0.5,
			rng.randf_range(3.2, 4.2))
	var trunk_radius := rng.randf_range(0.3, 0.4)

	var fork := Vector3(rng.randf_range(-0.2, 0.2), trunk_height, rng.randf_range(-0.2, 0.2))
	_add_tube(bark, [Vector3.ZERO, Vector3(0, trunk_height * 0.5, 0), fork],
			[trunk_radius * 1.15, trunk_radius, trunk_radius * 0.85], 10, 4.0)

	# Dahan utama dari percabangan menuju mahkota, lalu ranting kecil.
	var ends: Array[Vector3] = []
	var limbs := rng.randi_range(4, 6)
	var offset := rng.randf() * TAU
	for i in limbs:
		var angle := offset + i * TAU / limbs + rng.randf_range(-0.35, 0.35)
		var elevation := rng.randf_range(0.6, 1.1)
		var dir := Vector3(cos(angle) * cos(elevation), sin(elevation), sin(angle) * cos(elevation))
		var length := rng.randf_range(0.75, 1.05) * crown_radius.x
		var mid := fork + dir * length * 0.5 + Vector3(0, 0.4, 0)
		var tip := fork + dir * length + Vector3(0, length * 0.25, 0)
		_add_tube(bark, [fork, mid, tip], [trunk_radius * 0.55, trunk_radius * 0.35, 0.05], 6, 4.0)
		ends.append(tip)
		ends.append(mid)
		for j in 2:
			var start := fork.lerp(tip, rng.randf_range(0.5, 0.85))
			var twig_dir := (dir + Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(0.0, 0.6),
					rng.randf_range(-0.8, 0.8))).normalized()
			var twig_tip := start + twig_dir * rng.randf_range(1.2, 2.0)
			_add_tube(bark, [start, twig_tip], [0.05, 0.015], 4, 4.0)
			ends.append(twig_tip)

	# Kartu daun: dikumpulkan di sekitar ujung dahan, dibatasi elips mahkota.
	var cards := int(230 * detail)
	for i in cards:
		var anchor: Vector3 = ends[rng.randi() % ends.size()]
		var pos := anchor + Vector3(rng.randfn(), rng.randfn() * 0.7, rng.randfn()) * 1.1
		var local := (pos - crown_center) / crown_radius
		if local.length() > 1.0:
			pos = crown_center + local.normalized() * crown_radius * rng.randf_range(0.85, 1.0)
		var out := (pos - crown_center).normalized()
		var card_dir := (out + Vector3.UP * 0.6 + Vector3(rng.randf_range(-0.6, 0.6),
				rng.randf_range(-0.3, 0.3), rng.randf_range(-0.6, 0.6))).normalized()
		var size := rng.randf_range(1.5, 2.1) * card_boost
		var shade := clampf(((pos - crown_center) / crown_radius).length(), 0.0, 1.0)
		_add_card_pair(foliage, rng, pos - card_dir * size * 0.4, card_dir, size, size * 0.6,
				LEAF_CLUSTER_UV, crown_center, height, lerpf(0.55, 1.0, shade))


# --- Primitif ----------------------------------------------------------------

## Tabung mengikuti titik-titik dengan radius per titik. UV: u keliling,
## v = panjang / v_tile (berulang).
static func _add_tube(st: SurfaceTool, points: Array, radii: Array, sides: int, v_tile: float) -> void:
	var rings: Array = []
	var v := 0.0
	for i in points.size():
		var p: Vector3 = points[i]
		var dir: Vector3
		if i == 0:
			dir = (points[1] - p).normalized()
		elif i == points.size() - 1:
			dir = (p - points[i - 1]).normalized()
		else:
			dir = (points[i + 1] - points[i - 1]).normalized()
		if i > 0:
			v += p.distance_to(points[i - 1]) / v_tile
		var side := dir.cross(Vector3.FORWARD if absf(dir.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
		var other := dir.cross(side)
		var ring: Array = []
		for j in sides + 1:
			var a := TAU * j / sides
			var n := side * cos(a) + other * sin(a)
			ring.append([p + n * float(radii[i]), n, Vector2(float(j) / sides, v)])
		rings.append(ring)
	for i in rings.size() - 1:
		for j in sides:
			var quad := [rings[i][j], rings[i][j + 1], rings[i + 1][j + 1], rings[i + 1][j]]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_normal(quad[idx][1])
				st.set_uv(quad[idx][2])
				st.add_vertex(quad[idx][0])


## Dua kartu bersilang (90°) dari pangkal `base` ke arah `dir`.
## Normal diarahkan keluar dari sumbu mahkota supaya bayangan pohon membulat.
static func _add_card_pair(st: SurfaceTool, rng: RandomNumberGenerator, base: Vector3, dir: Vector3,
		length: float, width: float, uv: Rect2, crown_axis: Vector3, height: float, shade: float) -> void:
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized().rotated(dir, rng.randf_range(-0.5, 0.5))
	var flip := rng.randf() < 0.5
	var out := Vector3(base.x - crown_axis.x, 0, base.z - crown_axis.z)
	var normal := (out.normalized() + Vector3.UP * 0.5).normalized() if out.length() > 0.01 else Vector3.UP
	var color := Color(shade, shade, shade) * rng.randf_range(0.9, 1.05)
	color.a = 1.0
	for s in [side, dir.cross(side).normalized()]:
		var half: Vector3 = s * width * 0.5
		var top := base + dir * length
		var u0 := uv.position.x if not flip else uv.end.x
		var u1 := uv.end.x if not flip else uv.position.x
		var verts := [
			[base - half, Vector2(u0, uv.end.y)],
			[base + half, Vector2(u1, uv.end.y)],
			[top + half, Vector2(u1, uv.position.y)],
			[top - half, Vector2(u0, uv.position.y)],
		]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_color(color)
			st.set_normal(normal)
			st.set_uv(verts[idx][1])
			st.add_vertex(verts[idx][0])
