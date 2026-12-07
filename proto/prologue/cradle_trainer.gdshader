shader_type spatial;
render_mode cull_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform bool full_crystal = false;
uniform float charge = 1.0;

void fragment() {
	vec3 paint = texture(atlas, UV).rgb;
	ivec2 tile = ivec2(floor(UV * 8.0));
	// The gem, glint and painted veins share this row of the atlas.
	bool crystal = full_crystal || (tile.y == 2 && tile.x >= 1 && tile.x <= 4);
	ALBEDO = crystal ? paint * mix(0.24, 1.0, min(charge, 1.0)) : paint;
	EMISSION = crystal ? paint * 0.85 * charge : vec3(0.0);
	ROUGHNESS = crystal ? 0.51 : 0.75;
}
