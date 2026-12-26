extends Node
## Preset kualitas grafis: Rendah / Sedang / Tinggi.
## - Dipilih otomatis dari jenis GPU (terintegrasi -> Rendah, diskrit -> Tinggi).
## - Tekan F2 saat bermain untuk berganti preset.
## - Bisa dipaksa dari baris perintah: godot -- --quality=low|medium|high
## Taruh node ini sebagai anak pertama Main supaya diterapkan sebelum vegetasi dibangun.

enum Quality { LOW, MEDIUM, HIGH }

const NAMES := ["Rendah", "Sedang", "Tinggi"]

@export var quality := Quality.MEDIUM
## Pilih preset otomatis berdasarkan GPU saat game dimulai.
@export var auto_detect := true
## Label opsional untuk menampilkan preset aktif.
@export var label: Label


func _ready() -> void:
	var forced := _quality_from_cmdline()
	if forced >= 0:
		quality = forced as Quality
	elif auto_detect:
		match RenderingServer.get_video_adapter_type():
			RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
				quality = Quality.HIGH
			RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, RenderingDevice.DEVICE_TYPE_CPU:
				quality = Quality.LOW
			_:
				quality = Quality.MEDIUM
	apply(quality)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_F2:
		apply(((quality + 1) % Quality.size()) as Quality)
		get_viewport().set_input_as_handled()


func apply(level: Quality) -> void:
	quality = level
	var vp := get_viewport()
	var env: Environment = get_node("../Environment").environment
	var sun: DirectionalLight3D = get_node("../Lighting/Sun")
	var camera: Camera3D = get_node("../Camera")
	var vegetation := get_node("../Vegetation")
	var forest := get_node_or_null("../Forest")
	var practical := camera.attributes as CameraAttributesPractical

	match level:
		Quality.LOW:
			# Render 3D di 62% resolusi lalu di-upscale (FSR 1), AA murah (FXAA).
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.62
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.use_taa = false
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			env.ssr_enabled = false
			env.ssao_enabled = true
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50.0, 300.0)
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 70.0
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			_set_vegetation(vegetation, 0.35, 40.0, false)
			_set_forest(forest, 0.55, 0.35, 0.2, 55.0, false)
			_set_tree_distance(140.0)
			if practical:
				practical.dof_blur_far_enabled = false
		Quality.MEDIUM:
			# FSR 2 (upscaling temporal, sekaligus anti-aliasing) di 77% resolusi.
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp.scaling_3d_scale = 0.77
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.use_taa = false
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			env.ssr_enabled = true
			env.ssr_max_steps = 48
			env.ssao_enabled = true
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0)
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 110.0
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
			_set_vegetation(vegetation, 0.65, 55.0, false)
			_set_forest(forest, 0.8, 0.45, 0.25, 70.0, false)
			_set_tree_distance(220.0)
			if practical:
				practical.dof_blur_far_enabled = true
		Quality.HIGH:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_4X
			vp.use_taa = true
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			env.ssr_enabled = true
			env.ssr_max_steps = 96
			env.ssao_enabled = true
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_ULTRA, false, 0.5, 3, 50.0, 300.0)
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 160.0
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
			_set_vegetation(vegetation, 1.0, 70.0, true)
			_set_forest(forest, 1.0, 0.6, 0.3, 85.0, true)
			_set_tree_distance(0.0)
			if practical:
				practical.dof_blur_far_enabled = true

	if label:
		label.text = "Grafis: %s (F2 untuk ganti)" % NAMES[level]
	print("Kualitas grafis: ", NAMES[level], " | GPU: ", RenderingServer.get_video_adapter_name())


func _set_vegetation(vegetation: Node, density: float, view_distance: float, shadows: bool) -> void:
	if vegetation == null:
		return
	vegetation.density_scale = density
	vegetation.small_plant_view_distance = view_distance
	vegetation.plant_shadows = shadows


func _set_forest(forest: Node, density: float, near_detail: float, far_detail: float, near_radius: float,
		shadows: bool) -> void:
	if forest == null:
		return
	forest.density_scale = density
	forest.near_detail = near_detail
	forest.far_detail = far_detail
	forest.near_radius = near_radius
	forest.cast_shadows = shadows


func _set_tree_distance(distance: float) -> void:
	var tree_script := preload("res://scripts/procedural_tree.gd")
	tree_script.view_distance = distance
	# Pohon yang sudah dibangun: atur langsung mesh hasil generate-nya.
	for tree in get_tree().get_nodes_in_group(&"movable"):
		if tree.get_script() != tree_script:
			continue
		for mesh in tree.find_children("GeneratedTree", "MeshInstance3D", true, false):
			mesh.visibility_range_end = distance
			mesh.visibility_range_end_margin = distance * 0.15
			mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if distance > 0.0 \
					else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


func _quality_from_cmdline() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			return ["low", "medium", "high"].find(arg.trim_prefix("--quality="))
	return -1
