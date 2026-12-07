shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, depth_test_disabled, fog_disabled;

#include "res://bone_skin.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform int blocker_count;
uniform vec3 blocker_min[8];
uniform vec3 blocker_max[8];
uniform vec4 edge_ink : source_color;
uniform vec4 body_ink : source_color;
uniform bool wide_edge;

void vertex() {
	if (bone_skin) { skin_pose(VERTEX, NORMAL, CUSTOM0, CUSTOM1); }
}

void fragment() {
	// Reverse-Z. Reject visible or nearly coplanar faces in view-space metres.
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	if (depth <= FRAGCOORD.z) { discard; }
	float ndc_depth = CLIP_SPACE_FAR == -1.0 ? 2.0 * depth - 1.0 : depth;
	vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, ndc_depth, 1.0);
	vec4 view = at / at.w;
	if (view.z <= VERTEX.z + 0.035) { discard; }
	vec3 world = (INV_VIEW_MATRIX * view).xyz;
	bool covered = false;
	for (int i = 0; i < blocker_count; i++) {
		if (all(greaterThanEqual(world, blocker_min[i])) && all(lessThanEqual(world, blocker_max[i]))) {
			covered = true;
			break;
		}
	}
	if (!covered) { discard; }
	float facing = normalize(NORMAL).z;
	float edge = wide_edge ? 1.0 - smoothstep(0.50, 0.93, facing)
		: 1.0 - smoothstep(0.32, 0.77, facing);
	ALBEDO = mix(body_ink.rgb, edge_ink.rgb, 0.10 + 0.90 * edge);
	ALPHA = wide_edge ? mix(0.89, 0.99, edge) : mix(0.57, 0.80, edge);
}
