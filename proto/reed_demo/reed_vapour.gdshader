shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

#include "res://reed_demo/reed_grain.gdshaderinc"

uniform float opacity = 0.4;
uniform vec4 vapour : source_color = vec4(0.56, 0.72, 0.75, 1.0);
varying vec2 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 drift = TIME * vec2(0.064, -0.022);
	float large = grain_at(at * vec2(0.35, 0.78) - drift);
	float detail = grain_at(at * vec2(0.75, 1.71) + large * 1.2 - drift);
	vec2 uv = (UV - 0.5) * 2.0;
	float veil = 1.0 - smoothstep(0.18, 0.98, length(uv) + 0.16 * (detail - 0.5));
	ALBEDO = vapour.rgb + (large - 0.5) * 0.06;
	ALPHA = opacity * veil * smoothstep(0.18, 0.77, 0.7 * large + 0.3 * detail);
}
