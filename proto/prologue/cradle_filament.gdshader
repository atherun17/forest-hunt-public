shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

// NORMAL carries the centreline tangent. The two banks of the vein stay
// legible around a bend from the ceiling down onto the floor.
uniform vec4 ink : source_color = vec4(0.19, 0.61, 0.67, 1.0);
uniform vec4 pearl : source_color = vec4(0.78, 0.97, 0.96, 1.0);
uniform float width = 0.04;
uniform float gain = 0.8;
uniform float eaten = -0.2;
uniform float tip = 1.2;
uniform float current = -1.0;
uniform vec3 end_shift = vec3(0.0);
uniform sampler2D grain : filter_linear, repeat_disable;
uniform sampler2D bloom : filter_linear, repeat_disable;
uniform float length_m = 1.0;

void vertex() {
	float u = UV.x;
	vec3 tangent = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 across = vec2(-tangent.y, tangent.x) / max(0.08, length(tangent.xy));
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX + end_shift * smoothstep(0.0, 1.0, u), 1.0)).xyz;
	float edge_variation = 0.84 + 0.11 * sin(u * 51.0) + 0.05 * sin(u * 127.0);
	VERTEX.xy += across * (UV.y * 2.0 - 1.0) * width * edge_variation;
}

void fragment() {
	float x = UV.x * length_m;
	float y = UV.y * 2.0 - 1.0;
	float distance_to_head = (current - UV.x) * 8.0;
	float pulse = exp(-distance_to_head * distance_to_head);
	float lane = 0.17 * sin(x * 5.5) + 0.12 * sin(x * 9.1 - current * 6.0);
	vec4 brush = texture(grain, vec2(0.5 + 0.47 * sin(x * 2.8 - current * 8.0), UV.y));
	float fibres = brush.r * brush.a;
	float core = exp(-abs(y - lane) * 9.0);
	float second = 0.33 * exp(-abs(y + lane + 0.25) * 14.0);
	vec4 veil = texture(bloom, vec2(0.49, UV.y));
	float halo = veil.r * veil.a * (0.43 + fibres);
	ALBEDO = mix(ink.rgb, pearl.rgb, clamp(core * (0.59 + pulse), 0.0, 1.0)) * (1.2 + 0.8 * pulse);
	ALPHA = clamp((core + second + halo + fibres * 0.38) * gain * (0.68 + pulse), 0.0, 1.0)
		* (1.0 - smoothstep(0.68, 1.0, abs(y))) * smoothstep(eaten - 0.045, eaten, UV.x)
		* (1.0 - smoothstep(tip, tip + 0.035, UV.x)) * ink.a;
}
