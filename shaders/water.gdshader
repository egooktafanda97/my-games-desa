// Shader air (opaque) untuk sungai & danau. Opaque supaya mendapat pantulan
// screen-space (SSR) dari pohon, rumah, dan langit.
// - Kedalaman air diambil dari warna vertex merah (diisi water_body.gd dari tinggi terrain):
//   0 = tepi, 1 = sedalam depth_distance atau lebih.
// - Riak dari dua normal map yang bergerak; sungai mengalir mengikuti UV.y.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// --- Warna ---
uniform vec3 shallow_color : source_color = vec3(0.3, 0.33, 0.25);
uniform vec3 deep_color : source_color = vec3(0.04, 0.08, 0.09);
uniform float roughness : hint_range(0.0, 1.0) = 0.05;
uniform float metallic : hint_range(0.0, 1.0) = 0.3;

// --- Riak ---
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
// Ukuran satu ulangan riak (meter).
uniform float ripple_size = 6.0;
uniform float normal_strength = 0.35;
// Sungai: riak mengalir sepanjang UV.y (mesh sungai). Danau: riak bergerak pelan di XZ.
uniform bool flow_along_uv = false;
uniform float flow_speed = 0.35;
uniform vec2 drift = vec2(0.02, 0.012);

// --- Buih tepi ---
uniform vec3 foam_color : source_color = vec3(0.8, 0.8, 0.76);
uniform float foam_width : hint_range(0.0, 1.0) = 0.12;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv_a;
	vec2 uv_b;
	if (flow_along_uv) {
		// UV.x melintang 0..1, UV.y = jarak sepanjang sungai (meter).
		vec2 base = vec2(UV.x * 10.0, UV.y) / ripple_size;
		uv_a = base + vec2(0.0, -TIME * flow_speed / ripple_size * 2.0);
		uv_b = base * 1.7 + vec2(0.31, -TIME * flow_speed / ripple_size * 3.1);
	} else {
		vec2 base = world_pos.xz / ripple_size;
		uv_a = base + TIME * drift;
		uv_b = base * 1.7 + vec2(0.31, 0.17) - TIME * drift.yx * 1.3;
	}
	vec3 n = mix(texture(normal_a, uv_a).rgb, texture(normal_b, uv_b).rgb, 0.5);

	float depth_t = clamp(COLOR.r, 0.0, 1.0);
	vec3 col = mix(shallow_color, deep_color, smoothstep(0.0, 1.0, depth_t));
	// Buih tipis putus-putus di dekat tepi.
	float foam = (1.0 - smoothstep(0.0, foam_width, depth_t)) * smoothstep(0.5, 0.65, n.x);
	col = mix(col, foam_color, foam * 0.5);

	ALBEDO = col;
	ROUGHNESS = mix(roughness, 0.5, foam);
	METALLIC = metallic * (1.0 - foam);
	SPECULAR = 0.5;
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = normal_strength;
}
