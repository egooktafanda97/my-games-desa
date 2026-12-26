extends Node
# Sementara: taruh keempat binatang berjajar di depan kamera untuk dicek.
func _ready() -> void:
	var scenes := ["deer", "stag", "fox", "wolf"]
	for i in scenes.size():
		var a: Node3D = load("res://scenes/props/%s.tscn" % scenes[i]).instantiate()
		a.flee_distance = 0.0
		a.position = Vector3(-6 + i * 4.0, 0, 16)
		a.rotation.y = PI * 0.5
		get_parent().add_child.call_deferred(a)
	await get_tree().create_timer(1.5).timeout
	for a in get_tree().get_nodes_in_group(&"animals"):
		if a.position.z == 16:
			var ap: AnimationPlayer = a.find_children("*", "AnimationPlayer", true, false)[0]
			print(a.name, " anim=", ap.current_animation, " daftar=", a._anims)
