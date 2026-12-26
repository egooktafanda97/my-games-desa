extends Node
## Pengatur mode permainan:
## - Mode Edit: kamera orbit + klik-dan-geser objek (object_mover.gd).
## - Mode Jalan: kendalikan karakter manusia dengan kamera orang ketiga.
## Ganti mode dengan tombol di layar atau tombol Tab.

enum Mode { EDIT, WALK }

@export var orbit_camera: Camera3D
@export var object_mover: Node
@export var player: CharacterBody3D
@export var player_camera: Camera3D
@export var toggle_button: Button
@export var controls_label: Label
@export var status_label: Label

const EDIT_HELP := "MODE EDIT DESA  —  Klik & geser: pindahkan  |  R: putar objek  |  Klik kanan / Q E: putar kamera  |  T: atas  |  Scroll: zoom  |  WASD: geser  |  H: UI"
const WALK_HELP := "MODE JALAN  —  WASD: jalan  |  Shift: lari  |  C: jongkok  |  Spasi: lompat  |  V: berguling  |  Klik kanan + geser / Q E: kamera  |  Scroll: zoom  |  Tab: Mode Edit\nE: interaksi (dorong, ketuk, perbaiki)  |  X: duduk  |  F: pukul  |  R: tendang  |  T: lambai  |  G: dansa"

var mode := Mode.EDIT


func _ready() -> void:
	if toggle_button:
		toggle_button.pressed.connect(toggle)
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_TAB:
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	mode = Mode.WALK if mode == Mode.EDIT else Mode.EDIT
	_apply()


func _apply() -> void:
	var walking := mode == Mode.WALK
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Mode Edit: kamera orbit & penggeser objek aktif.
	orbit_camera.process_mode = Node.PROCESS_MODE_DISABLED if walking else Node.PROCESS_MODE_INHERIT
	object_mover.process_mode = Node.PROCESS_MODE_DISABLED if walking else Node.PROCESS_MODE_INHERIT
	if walking and object_mover.has_method("_select"):
		object_mover._select(null)
	# Mode Jalan: karakter & kamera pengikut aktif.
	player.controls_enabled = walking
	player_camera.controls_enabled = walking
	if walking:
		player_camera.snap_behind_target()
		player_camera.current = true
	else:
		orbit_camera.current = true

	if toggle_button:
		toggle_button.text = "Mode Edit  (Tab)" if walking else "Mode Jalan  (Tab)"
		toggle_button.release_focus()
	if controls_label:
		controls_label.text = WALK_HELP if walking else EDIT_HELP
	if status_label:
		status_label.visible = not walking
