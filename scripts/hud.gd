extends CanvasLayer
## Tekan H untuk menyembunyikan / menampilkan UI (misalnya saat merekam video).


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_H:
		visible = not visible
		get_viewport().set_input_as_handled()
