shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 ward_color : source_color = vec4(0.42, 0.90, 0.82, 1.0);
uniform bool painted_surface = false;
uniform sampler2D ward_paint : filter_linear_mipmap, repeat_disable;

void vertex() {
	if (!painted_surface) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	}
}

void fragment() {
	float strength = max(max(ward_color.r, ward_color.g), ward_color.b);
	if (painted_surface) {
		float veins = smoothstep(0.825, 0.95, texture(ward_paint, UV).g);
		ALBEDO = mix(ward_color.rgb, vec3(0.89, 0.99, 0.9), 0.36);
		ALPHA = veins * strength * (0.65 + 0.08 * sin(TIME * 2.4));
	} else {
		float radius = length((UV - 0.5) * 2.0);
		float softness = pow(1.0 - smoothstep(0.08, 1.0, radius), 1.7);
		ALBEDO = mix(ward_color.rgb, vec3(0.85, 0.94, 0.88), softness * 0.30);
		ALPHA = softness * strength * (0.48 + 0.035 * sin(TIME * 2.4));
	}
}
