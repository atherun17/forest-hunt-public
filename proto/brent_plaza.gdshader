shader_type spatial;
render_mode unshaded, cull_back;

#include "res://toon_light.gdshaderinc"

uniform sampler2D stone_paint : source_color, filter_linear_mipmap;
uniform sampler2D soil_paint : source_color, filter_linear_mipmap, repeat_enable;
varying vec2 soil_uv;

void vertex() {
	toon_normal = MODEL_NORMAL_MATRIX * NORMAL;
	soil_uv = VERTEX.xz / 1.15;
}

void fragment() {
	vec3 stone = texture(stone_paint, UV).rgb * vec3(1.31, 1.39, 1.58);
	vec3 dirt = texture(soil_paint, soil_uv).rgb;
	float grain = dot(dirt, vec3(0.299, 0.587, 0.114));
	float cover = clamp((1.0 - COLOR.a) * (0.64 + grain), 0.0, 1.0);
	// Keep the soil texture's brush marks and take the earth and moss hues from the shared vertices.
	vec3 joint = vec3(0.66 + grain * 0.32);
	ALBEDO = mix(stone, joint, cover) * COLOR.rgb * toon_tone();
}
