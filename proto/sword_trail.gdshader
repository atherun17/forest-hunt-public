shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;

// Ribbon between sword base (UV.y = 0) and tip (UV.y = 1); UV.x = sample age 0 (new) .. 1 (old).
// White-hot at the tip edge, teal toward the base, alpha fades with age.
uniform vec3 core_color : source_color = vec3(1.0, 1.0, 0.96);
uniform vec3 edge_color : source_color = vec3(0.25, 0.85, 0.80);
uniform float strength = 1.0;

void fragment() {
	// Mixed, not added: on the bright meadow an additive ribbon washed out to nothing.
	float fade = pow(1.0 - UV.x, 1.6);
	float hot = smoothstep(0.42, 0.91, UV.y);
	float blade_edge = smoothstep(0.02, 0.64, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	float bristle = 0.86 + 0.14 * sin(UV.y * 61.0 + UV.x * 18.0);
	ALBEDO = mix(edge_color, core_color, hot);
	ALPHA = min(0.88, fade * blade_edge * bristle * strength);
}
