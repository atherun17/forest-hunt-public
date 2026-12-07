shader_type spatial;
render_mode unshaded, cull_back;

uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D brushwork : repeat_enable, filter_linear_mipmap_anisotropic;
uniform float tile_size = 3.8;
uniform vec3 near_tint = vec3(1.0);
uniform vec3 mid_tint = vec3(0.79, 0.89, 0.78);
uniform vec3 deep_tint = vec3(0.5925, 0.7209, 0.5772);
uniform vec2 meadow_min;
uniform vec2 meadow_max;
uniform int open_regions = 1;
uniform float deep_radius = 120.0;
uniform bool brent_paint = false;
uniform sampler2D brent_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float brent_tile_size = 5.2;
uniform vec3 brent_pigment = vec3(1.0);
varying vec2 field_position;

void vertex() {
	field_position = VERTEX.xz;
}

void fragment() {
	vec2 ground_uv = field_position / tile_size;
	float value = texture(brushwork, ground_uv).r;
	float patch = texture(brushwork, ground_uv * 0.17 + vec2(0.28, 0.61)).r - 0.5;
	vec2 outside = max(meadow_min - field_position, field_position - meadow_max);
	float meadow_edge = max(outside.x, outside.y);
	float deep_edge = length(field_position) - deep_radius;
	vec3 tint = mix(near_tint, mid_tint, smoothstep(0.0, 5.0, meadow_edge));
	tint = mix(tint, deep_tint, smoothstep(0.0, 12.0, deep_edge));
	if (open_regions < 3) {
		float locked_edge = open_regions == 1 ? meadow_edge : deep_edge;
		tint *= mix(vec3(1.0), vec3(0.72, 0.81, 0.78), smoothstep(0.0, 3.0, locked_edge));
	}
	float edge_coverage = COLOR.r;
	if (edge_coverage < 0.999 && edge_coverage < 0.14 + value * 0.72) {
		discard;
	}
	vec3 warm_earth = vec3(1.035, 0.995, 0.93);
	vec3 original = base_color.rgb * tint * warm_earth * (1.0 + (value - 0.5) * 0.52 + patch * 0.27);
	if (brent_paint) {
		// Field-local metres, with a soft return to the original meadow outside town.
		vec2 town_uv = field_position / brent_tile_size;
		vec2 from_town = (field_position - vec2(0.0, 1.0)) / vec2(23.0, 21.0);
		float coverage = 1.0 - smoothstep(0.62, 1.0, length(from_town));
		vec3 painted = texture(brent_albedo, town_uv).rgb * brent_pigment;
		ALBEDO = mix(original, painted * tint, coverage);
	} else {
		ALBEDO = original;
	}
}
