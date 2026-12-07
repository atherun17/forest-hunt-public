shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

#include "res://reed_demo/reed_grain.gdshaderinc"

void fragment() {
	float run = UV.y * 4.5 - TIME * 1.8;
	float thread = grain_at(vec2(UV.x * 12.0, run));
	float fleck = grain_at(vec2(UV.x * 27.0 + 0.6 * thread, run * 1.6));
	float light = 0.28 * thread + 0.19 * fleck + 0.22 * UV.y;
	ALBEDO = mix(vec3(0.26, 0.43, 0.46), vec3(0.71, 0.81, 0.78), light);
	float margin = min(UV.x, 1.0 - UV.x);
	float edge = smoothstep(0.0, 0.08, margin - (thread - 0.4) * 0.10 * UV.y);
	ALPHA = edge * (0.64 + 0.31 * thread);
}
