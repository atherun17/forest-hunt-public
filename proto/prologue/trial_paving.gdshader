shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D paving : source_color, repeat_enable, filter_linear_mipmap;
varying vec3 world;
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 p = world.xz;
	vec3 stone = texture(paving, p * 0.42).rgb;
	vec3 base = mix(vec3(0.22, 0.28, 0.28), vec3(0.57, 0.55, 0.46), stone);
	// Worn stone border and two thin brass/stone inlays define the bay.
	float edge = abs(abs(p.y + 0.05) - 2.68);
	float border = 1.0 - smoothstep(0.18, 0.22, edge);
	float trim = 1.0 - smoothstep(0.018, 0.040, abs(edge - 0.16));
	float medallion = 1.0 - smoothstep(0.018, 0.045, abs(length((p-vec2(18.4,-0.55))*vec2(1.0,1.0))-2.12));
	float grain = dot(stone, vec3(0.30,0.59,0.11));
	base = mix(base, vec3(0.21,0.26,0.25)*(0.68+grain*0.62), border*0.88);
	ALBEDO = mix(base, vec3(0.50,0.40,0.26)*(0.65+grain*0.60), max(trim,medallion)*0.66);
	ROUGHNESS = 0.87;
}
