shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

#include "res://reed_demo/reed_grain.gdshaderinc"

uniform sampler2D map_mask : filter_linear, repeat_disable;
uniform vec2 map_origin;
uniform vec2 map_span;
uniform mat4 world_to_layout;
varying vec2 at;

void vertex() {
	at = (world_to_layout * MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec3 mask = texture(map_mask, (at - map_origin) / map_span).rgb;
	if (mask.r <= 0.5) { discard; }
	float depth = smoothstep(0.5, 0.99, mask.r) * (1.0 - 0.83 * mask.b);
	vec2 current = vec2(0.047, 0.012) * TIME;
	float cloud = grain_at(at * 0.16 + current);
	float current_lines = grain_at(at * vec2(1.5, 5.2) + cloud * 3.8 - current);
	float glint = smoothstep(0.61, 0.86, current_lines) * smoothstep(0.32, 0.72, cloud);
	vec3 water = mix(vec3(0.35, 0.48, 0.47), vec3(0.235, 0.382, 0.427), depth);
	water += (cloud - 0.5) * vec3(0.048, 0.041, 0.035) + glint * vec3(0.051, 0.058, 0.060);
	// Disturb the receiving pool locally where the raised wooden channel ends.
	vec2 splash_at = (at - vec2(126.0, -67.45)) * vec2(0.93, 1.0);
	float radius = length(splash_at) + 0.07 * grain_at(at * 3.0);
	float crests = smoothstep(0.73, 1.0, sin(radius * 17.0 - TIME * 2.8));
	float splash = crests * (1.0 - smoothstep(0.3, 1.55, radius)) * smoothstep(-0.2, 0.35, splash_at.y);
	ALBEDO = water + splash * vec3(0.12, 0.15, 0.14);
	ALPHA = mix(0.43, 0.95, depth) + 0.04 * glint;
}
