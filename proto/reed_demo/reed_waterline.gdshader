shader_type spatial;
render_mode cull_disabled;

#include "res://reed_demo/reed_grain.gdshaderinc"

uniform sampler2D map_mask : filter_linear, repeat_disable;
uniform sampler2D piece_color_map : source_color, filter_linear_mipmap, repeat_disable;
uniform int layer = 0;
uniform vec2 map_origin;
uniform vec2 map_span;
uniform mat4 world_to_layout;
varying vec2 at;

void vertex() {
	at = (world_to_layout * MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec3 mask = texture(map_mask, (at - map_origin) / map_span).rgb;
	if ((layer == 0 && mask.r > 0.5) || (layer == 2 && mask.r <= 0.5)) {
		discard;
	}
	float drift = grain_at(at * 0.28);
	float fleck = grain_at(at * 2.9 + 2.0 * drift);
	float grit = grain_at(at * vec2(11.0, 16.0));
	float brush = texture(piece_color_map, UV).r;
	float soil = smoothstep(0.27, 0.72, drift * 0.72 + fleck * 0.28);
	vec3 silt = mix(vec3(0.32, 0.30, 0.265), vec3(0.44, 0.385, 0.325), soil);
	float moss = smoothstep(0.43, 0.75, grain_at(at * 0.56 + drift) * 0.72 + fleck * 0.28);
	moss *= (1.0 - mask.g * 0.94) * (1.0 - 0.5 * smoothstep(0.37, 0.5, mask.r));
	vec3 ground = mix(silt, vec3(0.34, 0.36, 0.265) + 0.058 * fleck, moss);
	ground *= 1.0 - 0.17 * smoothstep(0.33, 0.50, mask.r);
	ground += vec3((grit - 0.5) * 0.032 + (brush - 0.42) * 0.058);
	if (layer == 2) {
		ground = mix(vec3(0.25, 0.28, 0.26), vec3(0.43, 0.44, 0.36), fleck);
		ground += vec3((grit - 0.5) * 0.04);
	}
	ALBEDO = ground;
	ROUGHNESS = mix(0.94, 0.73, smoothstep(0.30, 0.50, mask.r));
	SPECULAR = 0.15;
}
