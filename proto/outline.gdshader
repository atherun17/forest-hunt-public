shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;

#include "res://crowd_gait.gdshaderinc"
#include "res://bone_skin.gdshaderinc"

// Imported paletted meshes keep an averaged hull normal in UV2. The visible
// paint still uses its original flat normal so each plane reads as a cel.
uniform bool welded_hull = false;
uniform float outline_px : hint_range(0.0, 8.0) = 2.0;
uniform vec4 outline_color : source_color = vec4(0.094118, 0.101961, 0.125490, 1.0);

vec3 unpack_normal(vec2 uv) {
	vec2 f = uv * 2.0 - 1.0;
	vec3 n = vec3(f, 1.0 - abs(f.x) - abs(f.y));
	n.xy += mix(vec2(1.0), vec2(-1.0), step(vec2(0.0), n.xy)) * max(-n.z, 0.0);
	return normalize(n);
}

void vertex() {
	// Batched enemies: same gallop as toon.gdshader, before the hull is extruded.
	vec3 hull = welded_hull ? unpack_normal(UV2) : NORMAL;
	if (bone_skin) { skin_pose(VERTEX, hull, CUSTOM0, CUSTOM1); }
	if (gait_hip > 0.0) { gait_pose(VERTEX, hull, INSTANCE_CUSTOM, length(MODEL_MATRIX[2].xyz)); }
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * view;
	vec3 n = normalize(MODELVIEW_NORMAL_MATRIX * hull);
	vec2 screen_dir = (PROJECTION_MATRIX * vec4(n, 0.0)).xy * VIEWPORT_SIZE;
	if (length(screen_dir) > 0.00001) {
		clip.xy += normalize(screen_dir) * smoothstep(0.12, 0.72, length(n.xy))
			* (2.0 * outline_px / VIEWPORT_SIZE) * clip.w;
	}
	// Recede a few pixels in view depth, leaving the cloth folds and face
	// detail in the foreground while the outer contour keeps its full width.
	float pixel_world = 2.0 * clip.w / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	view.z -= outline_px * 4.0 * pixel_world;
	vec4 behind = PROJECTION_MATRIX * view;
	clip.z = (behind.z / behind.w) * clip.w;
	POSITION = clip;
}

void fragment() {
	// The Compatibility renderer approximates sRGB at the dark end. These
	// channel offsets recover the authored #181A20 in the captured framebuffer.
	vec3 compatibility_bias = vec3(3.0, 3.0, 2.0) / 255.0;
	ALBEDO = outline_color.rgb + (OUTPUT_IS_SRGB ? compatibility_bias : vec3(0.0));
}
