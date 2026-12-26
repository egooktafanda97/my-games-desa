// Shader tanaman (gandum, daun pohon) dengan tiupan angin di vertex.
// - Bagian bawah (di bawah sway_base) diam, makin ke atas makin bergoyang.
// - Bisa pakai tekstur daun ber-alpha (.glb) atau mask daun prosedural.
// - Mendukung warna per-instance MultiMesh (COLOR) dan highlight seleksi.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// --- Warna & tekstur ---
uniform vec3 base_color : source_color = vec3(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
// Peta alpha terpisah (kanal merah), seperti atlas daun Poly Haven.
uniform sampler2D alpha_texture : filter_linear_mipmap_anisotropic, hint_default_white;
uniform bool use_normal_map = false;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;
uniform float normal_depth = 0.6;
uniform bool use_vertex_color = true;
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
// Cahaya tembus daun saat membelakangi matahari (bagus untuk sore hari).
uniform vec3 backlight_color : source_color = vec3(0.45, 0.42, 0.18);

// --- Alpha / bentuk daun ---
uniform bool procedural_leaf_mask = false;
uniform float leaf_mask_scale = 7.0;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.5;

// --- Angin ---
uniform vec2 wind_direction = vec2(1.0, 0.35);
uniform float wind_strength = 0.15;
uniform float wind_speed = 1.2;
// Panjang gelombang hembusan di dunia (makin kecil = gelombang makin lebar).
uniform float wind_scale = 0.06;
uniform float flutter_strength = 0.02;
// Tinggi (ruang model) tempat goyangan mulai, dan rentang sampai goyang penuh.
uniform float sway_base = 0.0;
uniform float sway_height = 1.0;

// --- Highlight seleksi (diatur object_mover.gd per objek) ---
uniform vec3 highlight_color : source_color = vec3(1.0, 0.72, 0.3);
instance uniform float highlight_amount = 0.0;

varying vec3 v_normal;

// Hash 2D -> 1D (Dave Hoskins), bebas pola berulang.
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash2(vec2 p) {
	return vec2(hash(p), hash(p + 19.19));
}

// Pola daun: sel-sel acak berisi elips daun dengan arah acak.
// Mengembalikan >0 di dalam daun; leaf_id dipakai untuk variasi warna.
float leaf_pattern(vec2 uv, out float leaf_id) {
	vec2 p = uv * leaf_mask_scale;
	vec2 cell = floor(p);
	float best = -1.0;
	leaf_id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = cell + vec2(float(x), float(y));
			vec2 center = c + hash2(c);
			float angle = hash(c + 7.3) * 6.2831;
			vec2 d = p - center;
			d = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * d;
			float shape = 1.0 - length(d / vec2(0.6, 0.3));
			if (shape > best) {
				best = shape;
				leaf_id = hash(c + 3.1);
			}
		}
	}
	return best;
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp((VERTEX.y - sway_base) / max(sway_height, 0.001), 0.0, 1.0);
	float weight = h * h;

	vec2 dir = normalize(wind_direction);
	float phase = dot(world.xz, dir) * wind_scale * 6.2831;
	// Hembusan utama (gelombang yang berjalan searah angin) + riak kecil.
	float gust = sin(TIME * wind_speed - phase) * 0.6
			+ sin(TIME * wind_speed * 2.3 - phase * 1.7 + world.x * 0.3) * 0.25
			+ 0.4;
	float flutter = sin(TIME * 9.0 + world.x * 3.1 + world.z * 2.7 + VERTEX.y * 5.0);

	vec3 offset_world = vec3(dir.x, 0.0, dir.y) * gust * wind_strength * weight;
	offset_world += vec3(flutter, flutter * 0.5, -flutter) * flutter_strength * weight;
	offset_world.y -= length(offset_world.xz) * 0.3;

	// Ubah offset dunia ke ruang model (asumsi skala seragam).
	mat3 m = mat3(MODEL_MATRIX);
	VERTEX += transpose(m) * offset_world / dot(m[0], m[0]);

	v_normal = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	vec3 col = base_color * tex.rgb;
	if (use_vertex_color) {
		// Warna vertex disimpan dalam sRGB; ubah ke linear agar tidak pucat.
		col *= pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	}

	float alpha = tex.a * texture(alpha_texture, UV).r;
	if (procedural_leaf_mask) {
		float leaf_id;
		float leaf = leaf_pattern(UV, leaf_id);
		// Buang daun di tepi kartu supaya bentuk quad tidak terlihat.
		float edge = 1.0 - smoothstep(0.32, 0.48, length(UV - 0.5));
		alpha *= clamp(leaf * 5.0, 0.0, 1.0) * edge;
		col *= 0.75 + 0.5 * leaf_id;
	}

	ALBEDO = mix(col, highlight_color, highlight_amount);
	ROUGHNESS = roughness;
	SPECULAR = 0.35;
	BACKLIGHT = backlight_color * ALBEDO;
	// Pakai normal dari vertex di kedua sisi (normal "membulat" pada mahkota pohon).
	// Pengaman: normal nol menghasilkan NaN yang meledak jadi gumpalan putih oleh glow.
	NORMAL = length(v_normal) > 1e-5 ? normalize(v_normal) : VIEW;
	if (use_normal_map) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_cutoff;
	// Tepi daun lebih halus dengan MSAA (alpha to coverage).
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(alpha_texture, 0));
}
