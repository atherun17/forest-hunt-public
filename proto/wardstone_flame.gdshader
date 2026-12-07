shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

float tongue(vec2 p, float origin, float height, float width, float phase) {
	float y = clamp(p.y / height, 0.0, 1.0);
	float bend = y * (0.09 * sin(3.7 * y + phase) + 0.05 * sin(9.0 * y - phase));
	float taper = width * sin(3.14159 * pow(y, 0.72));
	float edge = taper - abs(p.x - origin * (1.0 - y * 0.52) - bend);
	return smoothstep(-0.019, 0.018, edge) *
		smoothstep(0.0, 0.073, p.y) * (1.0 - smoothstep(height - 0.07, height, p.y));
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.94 - UV.y);
	float t = TIME * 5.2;
	float left = tongue(p, -0.15, 0.51 + 0.09 * sin(t * 0.87), 0.16, t + 0.8);
	float center = tongue(p, 0.012, 0.74 + 0.09 * sin(t * 0.75 + 1.4), 0.18, t);
	float right = tongue(p, 0.14, 0.48 + 0.12 * sin(t + 2.2), 0.14, t - 1.6);
	float mantle = max(max(left, right), center);
	float core = tongue(p - vec2(0.0, 0.01), -0.01, 0.44 + 0.07 * sin(t + 0.7), 0.12, t + 0.9);
	float stroke = 0.5 + 0.5 * sin(21.0 * p.y + 7.0 * sin(p.x * 9.0 + t * 0.4));
	vec3 burnt = vec3(0.70, 0.18, 0.047);
	vec3 amber = vec3(0.98, 0.54, 0.16);
	vec3 honey = vec3(1.0, 0.83, 0.47);
	vec3 color = mix(burnt, amber, mantle * (0.64 + 0.27 * stroke));
	color = mix(color, honey, core * (0.89 - 0.22 * p.y));
	float ember = 0.0;
	for (int i = 0; i < 3; i++) {
		float n = float(i);
		float age = fract(TIME * (0.65 + 0.14 * n) + n * 0.37);
		vec2 drift = vec2(sin(4.1 * age + n * 2.4) * (0.13 + 0.16 * age), 0.33 + 0.60 * age);
		float fleck = 1.0 - smoothstep(0.006, 0.015, length((p - drift) * vec2(1.0, 0.77)));
		ember = max(ember, fleck * min(age * 7.0, 1.0 - age));
	}
	ALBEDO = mix(color, honey, ember);
	ALPHA = max(mantle * (0.81 + core * 0.17), ember);
}
