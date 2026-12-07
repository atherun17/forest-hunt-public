shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D painted : source_color, filter_linear_mipmap, repeat_disable;
uniform float reach = 1.0;

void fragment() {
	vec4 split = texture(painted,UV);
	float distance_from_hit = length((UV-vec2(.458,.455))*vec2(1.18,.89));
	float front = 1.0 - smoothstep(reach-.034,reach,distance_from_hit);
	ALBEDO = split.rgb;
	ALPHA = split.a * front;
}
