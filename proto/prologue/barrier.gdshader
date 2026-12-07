shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, unshaded;

uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(0.27, 0.60, 0.59);
uniform vec3 glow : source_color = vec3(0.59, 0.89, 0.82);
uniform float bays = 4.0;

float filament(float distance_to_line, float width) {
	float aa = max(fwidth(distance_to_line), 0.001);
	return 1.0 - smoothstep(width, width + aa, distance_to_line);
}

void fragment() {
	vec2 uv = vec2(UV.x, 1.0 - UV.y);
	float nacre = texture(grain, uv * vec2(bays * 0.42, 0.72)).g;
	float column = uv.x * bays;
	float facet = abs(fract(column) - 0.5) * 1.8 + abs(uv.y - 0.51) * 1.77;
	float tracery = filament(abs(facet - 0.78), 0.009);
	float spine = filament(abs(fract(column) - 0.5), 0.008);
	tracery = max(tracery, spine * 0.75 * (1.0 - smoothstep(0.08, 0.30, min(uv.y, 1.0 - uv.y))));
	float hem = filament(min(uv.y, 1.0 - uv.y), 0.006);
	float base = (1.0 - smoothstep(0.08, 0.38, uv.y)) * 0.10;
	float current = 0.72 + 0.28 * sin(TIME * 2.0 - uv.y * 7.0 + column * 0.64);
	ALBEDO = mix(tint * (0.84 + 0.28 * nacre), glow, max(tracery, hem));
	ALPHA = 0.055 + 0.075 * nacre + base + tracery * 0.32 * current + hem * 0.37;
}
