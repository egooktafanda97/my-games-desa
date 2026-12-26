// Vignette tipis: menggelapkan tepi layar supaya mata fokus ke tengah (rasa sinematik).
shader_type canvas_item;

uniform float strength : hint_range(0.0, 1.0) = 0.28;
// Jarak dari tengah tempat vignette mulai terasa (0 = tengah, 1 = sudut).
uniform float inner : hint_range(0.0, 1.0) = 0.45;
uniform vec3 tint : source_color = vec3(0.05, 0.035, 0.02);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float d = length(p * vec2(1.0, 0.75));
	float v = smoothstep(inner, 1.25, d) * strength;
	COLOR = vec4(tint, v);
}
