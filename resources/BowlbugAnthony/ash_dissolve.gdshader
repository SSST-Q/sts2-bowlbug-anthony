shader_type canvas_item;
render_mode blend_mix;

uniform float progress = -0.045;
uniform sampler2D head_mask : filter_linear, repeat_disable;
uniform bool split_head = false;
uniform bool head_pass = false;

float cell_hash(vec2 p) {
	return fract(0.025131 * p.x + 0.10983 * p.y + 0.381966 * p.x * p.y);
}

float grain(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(cell_hash(i), cell_hash(i + vec2(1, 0)), f.x),
	           mix(cell_hash(i + vec2(0, 1)), cell_hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 p = UV;
	float n = 0.65 * grain(p * 25.0) + 0.35 * grain(p * 62.0 + vec2(19.0, 11.0));
	float rank = 0.56 * p.y + 0.18 * (1.0 - p.x) + 0.26 * n;
	float remaining = smoothstep(progress - 0.025, progress + 0.018, rank);
	float char_edge = 1.0 - smoothstep(progress + 0.018, progress + 0.135, rank);
	char_edge *= smoothstep(-0.04, 0.09, progress);
	float luma = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	vec3 ash = vec3(0.055, 0.053, 0.05) + luma * vec3(0.59, 0.57, 0.55);
	COLOR.rgb = mix(COLOR.rgb, ash, char_edge);
	float original_alpha = COLOR.a * remaining;
	if (head_pass || split_head) {
		float front_alpha = original_alpha * texture(head_mask, p).r;
		// Partition the alpha so two passes reproduce the original coverage,
		// including the edge of the dissolve and the feathered contour.
		COLOR.a = head_pass ? front_alpha :
			(original_alpha - front_alpha) / max(1.0 - front_alpha, 0.0001);
	} else {
		COLOR.a = original_alpha;
	}
}
