// Shared cel lighting for toon.gdshader and toon_glass.gdshader.
// One warm key light from the top-left of the fixed quarter-view frame, three bands.
// Everything is unshaded: no real lights, no shadow maps, so the cost per
// pixel for the base light is one dot product and two compares.
#include "res://hearth_light.gdshaderinc"

global uniform float night_actor_strength;
global uniform vec4 night_hearth_frame;
uniform bool actor_night_fill = false;

uniform vec3 key_dir = vec3(-0.55, 0.86, 0.38);
uniform vec3 key_tone = vec3(1.06, 1.02, 0.94);
uniform vec3 mid_tone = vec3(0.72, 0.77, 0.86);
uniform vec3 shadow_tone = vec3(0.36, 0.42, 0.58);
uniform float key_edge = 0.46;
uniform float shadow_edge = -0.10;
uniform float shade_strength : hint_range(0.0, 1.0) = 0.70;

varying vec3 toon_normal;

vec3 toon_tone() {
	float sun = dot(normalize(toon_normal), normalize(key_dir));
	vec3 tone = shadow_tone;
	if (sun > shadow_edge) { tone = mid_tone; }
	if (sun > key_edge) { tone = key_tone; }
	// sqrt keeps the bands readable on low-strength props (0.36 -> 0.6).
	return mix(vec3(1.0), tone, sqrt(clamp(shade_strength, 0.0, 1.0)));
}

vec3 actor_night_paint(vec3 paint, vec2 screen_uv) {
	if (!actor_night_fill || night_actor_strength <= 0.0) { return paint; }
	vec3 world_tint = mix(vec3(1.0), hearth_tint(screen_uv, night_hearth_frame.xy, night_hearth_frame.zw), night_actor_strength);
	// The canvas still multiplies the whole world. Restore part of the tint on actor surfaces first.
	vec3 actor_tint = mix(world_tint, vec3(1.0), 0.50);
	return paint * (actor_tint / world_tint);
}
