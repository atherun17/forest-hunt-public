shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

uniform bool dappled = true;
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float soft_edge = 1.0 - smoothstep(0.45, 0.99, length(p));
	if (dappled) {
		vec2 q = world_position.xz * 5.2;
		float leaves = sin(q.x + q.y * 0.81) * sin(q.y - q.x * 0.63);
		float gaps = sin(q.x * 0.51 + q.y * 1.76) * sin(q.y * 0.61);
		soft_edge *= mix(0.34, 1.0, smoothstep(-0.35, 0.55, leaves + gaps * 0.70));
	} else {
		soft_edge = 1.0 - smoothstep(0.63, 0.99, max(abs(p.x), abs(p.y)));
	}
	ALBEDO = vec3(0.115, 0.177, 0.165);
	ALPHA = soft_edge * (dappled ? 0.56 : 0.35);
}
