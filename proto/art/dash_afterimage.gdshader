shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never, fog_disabled;

#include "res://bone_skin.gdshaderinc"

uniform float opacity = 0.0;

void vertex() {
	if (bone_skin) {
		skin_pose(VERTEX, NORMAL, CUSTOM0, CUSTOM1);
	}
}

void fragment() {
	float rim = 1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	ALBEDO = mix(vec3(0.16, 0.57, 0.54), vec3(0.59, 0.91, 0.83), rim);
	ALPHA = opacity * mix(0.50, 1.0, rim);
}
