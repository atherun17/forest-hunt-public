shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
varying vec3 world_position;
void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 p = world_position.xz;
	float wisps = sin(dot(p, vec2(.73, .31)) + TIME * .32) * .13
	            + sin(dot(p, vec2(-.29, .86)) - TIME * .23) * .09;
	float height = world_position.y;
	float lower = smoothstep(-.45, .65, height);
	float upper = 1.0 - smoothstep(1.65 + wisps, 4.1 + 2.0 * wisps, height);
	ALBEDO = mix(vec3(.24,.36,.31), vec3(.71,.78,.67), clamp(height * .31 + wisps, 0.0, 1.0));
	ALPHA = (.84 + wisps * .55) * (.82 + .18 * lower) * upper * opacity;
}
