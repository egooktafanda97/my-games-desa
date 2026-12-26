extends Node3D
## Menempatkan binatang di hutan & padang saat game dimulai.
## Isi `species` dengan scene binatang dan `counts` dengan jumlahnya (indeks sama).

@export var species: Array[PackedScene] = []
@export var counts: Array[int] = []
## Area sebaran (radius dari pusat desa) dan jarak minimum dari rumah.
@export var radius := 90.0
@export var min_distance := 18.0
@export var seed_value := 4


func _ready() -> void:
	_spawn.call_deferred()


func _spawn() -> void:
	var terrain := get_tree().get_first_node_in_group(&"terrain")
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i in species.size():
		var count := counts[i] if i < counts.size() else 3
		# Binatang sejenis muncul berkelompok di sekitar satu titik.
		var herd_center := _random_point(rng, terrain)
		for k in count:
			if rng.randf() < 0.3:
				herd_center = _random_point(rng, terrain)
			var animal: Node3D = species[i].instantiate()
			var p := herd_center + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5))
			animal.position = p
			animal.rotation.y = rng.randf() * TAU
			add_child(animal)


func _random_point(rng: RandomNumberGenerator, terrain: Node) -> Vector3:
	for attempt in 30:
		var p := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(min_distance, radius)
		if terrain == null or terrain.water_distance(p.x, p.y) > 3.0:
			return Vector3(p.x, 0, p.y)
	return Vector3(min_distance, 0, 0)
