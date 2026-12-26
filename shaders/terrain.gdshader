// Shader tanah/rumput: tekstur PBR rumput & lumpur, divariasikan dengan noise
// (tidak hijau rata, pengulangan tekstur disamarkan), batu di lereng curam,
// jalur tanah (dirt path) dan halaman tanah di sekitar rumah yang di-blend halus.
// Titik-titik jalur dikirim oleh terrain.gd lewat uniform path_points.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// --- Warna rumput ---
uniform vec3 grass_dark : source_color = vec3(0.24, 0.33, 0.1);
uniform vec3 grass_light : source_color = vec3(0.42, 0.5, 0.18);
uniform vec3 grass_dry : source_color = vec3(0.58, 0.52, 0.28);
// --- Warna tanah & batu ---
uniform vec3 dirt_color : source_color = vec3(0.46, 0.37, 0.27);
uniform vec3 dirt_dark : source_color = vec3(0.3, 0.23, 0.16);
uniform vec3 rock_color : source_color = vec3(0.38, 0.36, 0.33);

// --- Tekstur PBR (Poly Haven) ---
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// Satu ulangan tekstur menutupi sekian meter.
uniform float grass_tile_size = 3.0;
uniform float dirt_tile_size = 4.0;
// Seberapa kuat tekstur diwarnai ulang dengan palet di atas (0 = warna tekstur asli).
// Detail terang-gelap tekstur tetap dipakai; hanya warnanya yang diganti.
uniform float grass_recolor : hint_range(0.0, 1.0) = 0.85;
// Seberapa kuat detail terang-gelap tekstur rumput dipertahankan (1 = asli).
uniform float grass_detail_contrast : hint_range(0.0, 1.0) = 0.55;
uniform float dirt_recolor : hint_range(0.0, 1.0) = 0.7;
// Rata-rata luminance (linear) tekstur, untuk normalisasi saat diwarnai ulang.
uniform float grass_texture_luminance = 0.243;
uniform float dirt_texture_luminance = 0.039;

// Tinggi permukaan air (samakan dengan Terrain.water_level).
uniform float water_level = -0.35;

// --- Halaman tanah (x, z, radius) di sekitar rumah ---
uniform vec3 yard_patch = vec3(0.0, 1.5, 7.0);

// Skala noise: makin kecil angkanya, makin lebar petak warnanya.
uniform float large_scale = 0.025;
uniform float medium_scale = 0.12;
uniform float detail_scale = 1.6;
uniform float dry_amount : hint_range(0.0, 1.0) = 0.35;

// --- Jalur tanah ---
uniform vec2 path_points[16];
uniform int path_point_count = 0;
uniform float path_width = 2.2;
uniform float path_edge_softness = 0.9;
uniform float path_edge_noise = 0.8;

varying vec3 world_pos;
varying vec3 world_normal;

// Hash 2D -> 1D (Dave Hoskins), bebas pola berulang.
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += value_noise(p) * amp;
		p = p * 2.03 + vec2(17.1, 9.2);
		amp *= 0.5;
	}
	return sum;
}

// Jarak terdekat dari titik p ke polyline jalur.
float path_distance(vec2 p) {
	float d = 1e6;
	for (int i = 0; i < 15; i++) {
		if (i >= path_point_count - 1) {
			break;
		}
		vec2 a = path_points[i];
		vec2 ba = path_points[i + 1] - a;
		vec2 pa = p - a;
		float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
		d = min(d, length(pa - ba * h));
	}
	return d;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Ambil tekstur dua kali dengan skala & rotasi berbeda lalu campur dengan noise,
// supaya pola ulangan tekstur tidak terlihat dari jauh.
vec3 sample_two_scales(sampler2D tex, vec2 uv, float mask) {
	vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.37 + 0.31;
	return mix(texture(tex, uv).rgb, texture(tex, uv2).rgb, mask);
}

void fragment() {
	vec2 xz = world_pos.xz;

	float large = fbm(xz * large_scale);
	float medium = fbm(xz * medium_scale + 31.7);
	float detail = fbm(xz * detail_scale);
	float mix_mask = smoothstep(0.35, 0.65, fbm(xz * 0.06 + 11.0));

	// Rumput: tekstur asli, diwarnai noise (gelap/terang + petak rumput kering).
	vec2 grass_uv = xz / grass_tile_size;
	vec3 grass_tex = sample_two_scales(grass_albedo, grass_uv, mix_mask);
	vec3 tint = mix(grass_dark, grass_light, smoothstep(0.25, 0.75, large));
	tint = mix(tint, grass_dry, smoothstep(1.0 - dry_amount, 1.0, medium) * 0.8);
	float grass_lum = dot(grass_tex, vec3(0.3, 0.59, 0.11)) / grass_texture_luminance;
	// Redam kontras detail (bintik daun kering di tekstur), makin jauh makin halus.
	float view_dist = length(world_pos - CAMERA_POSITION_WORLD);
	float detail_keep = mix(grass_detail_contrast, grass_detail_contrast * 0.4, smoothstep(15.0, 80.0, view_dist));
	grass_lum = mix(1.0, grass_lum, detail_keep);
	vec3 grass = mix(grass_tex, tint * grass_lum, grass_recolor);

	// Batu di lereng curam.
	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	float rock_mask = smoothstep(0.22, 0.4, slope + (medium - 0.5) * 0.15);
	vec3 base = mix(grass, rock_color * (0.8 + 0.4 * detail), rock_mask);

	// Jalur & halaman tanah dengan tepi tidak rata.
	float edge_noise = (fbm(xz * 0.35) - 0.5) * path_edge_noise * 2.0;
	float d = path_distance(xz) + edge_noise;
	float half_width = path_width * 0.5;
	float path_mask = 1.0 - smoothstep(half_width, half_width + path_edge_softness, d);
	float yard_d = length(xz - yard_patch.xy) + edge_noise * 1.5;
	float yard_mask = (1.0 - smoothstep(yard_patch.z * 0.55, yard_patch.z, yard_d)) * 0.85;
	float dirt_mask = max(path_mask, yard_mask * smoothstep(0.3, 0.6, medium + 0.2));

	vec2 dirt_uv = xz / dirt_tile_size;
	vec3 dirt_tex = sample_two_scales(dirt_albedo, dirt_uv, mix_mask);
	float dirt_lum = dot(dirt_tex, vec3(0.3, 0.59, 0.11)) / dirt_texture_luminance;
	vec3 dirt_tint = mix(dirt_dark, dirt_color, smoothstep(0.3, 0.7, detail));
	vec3 dirt = mix(dirt_tex, dirt_tint * dirt_lum, dirt_recolor);
	// Sedikit rumput di tengah jalur (di antara bekas roda).
	float center_grass = (1.0 - smoothstep(0.0, 0.3, d)) * smoothstep(0.45, 0.7, medium) * 0.6 * path_mask;
	dirt = mix(dirt, grass, center_grass);

	// Tepi & dasar air: lumpur basah yang lebih gelap dan sedikit mengilap.
	float wet = 1.0 - smoothstep(water_level - 0.1, water_level + 0.45, world_pos.y);
	vec3 albedo = mix(base, dirt, max(dirt_mask, wet));
	albedo = mix(albedo, albedo * 0.55, wet);

	ALBEDO = albedo;
	ROUGHNESS = mix(mix(0.95, 0.85, dirt_mask), 0.45, wet);
	SPECULAR = 0.3;

	vec3 n_grass = sample_two_scales(grass_normal, grass_uv, mix_mask);
	vec3 n_dirt = sample_two_scales(dirt_normal, dirt_uv, mix_mask);
	NORMAL_MAP = mix(n_grass, n_dirt, max(dirt_mask, wet));
	NORMAL_MAP_DEPTH = 0.7;
}
