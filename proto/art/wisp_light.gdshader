shader_type spatial;
render_mode unshaded, cull_back;

uniform vec4 edge_color : source_color = vec4(0.70, 0.91, 0.95, 1.0);
uniform vec4 core_color : source_color = vec4(0.96, 1.0, 0.95, 1.0);

void fragment() {
	float facing = max(dot(normalize(NORMAL), normalize(VIEW)), 0.0);
	vec3 glow = mix(edge_color.rgb, core_color.rgb, smoothstep(0.1, 0.98, facing));
	ALBEDO = glow;
	EMISSION = glow * 0.18;
}
