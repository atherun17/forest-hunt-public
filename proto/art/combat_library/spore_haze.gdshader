shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;

uniform sampler2D brush : source_color, filter_linear, repeat_disable;
uniform vec3 warning_center;
uniform float warning_radius;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 paint = texture(brush, UV);
	// Project along the orthographic camera onto the warning's ground plane.
	vec3 ray = INV_VIEW_MATRIX[2].xyz;
	vec3 relative = world_position - warning_center;
	vec2 footprint = relative.xz - ray.xz * relative.y / ray.y;
	float room = warning_radius - length(footprint);
	float boundary = smoothstep(0.025, 0.34, room);
	float top_light = 1.0 - smoothstep(0.19, 0.78, UV.y);
	ALBEDO = mix(COLOR.rgb * 0.76, vec3(1.0, 0.92, 0.84), 0.52 * top_light + 0.16 * paint.r);
	ALPHA = paint.a * COLOR.a * boundary * (0.53 + 0.47 * top_light);
}
