shader_type canvas_item;
render_mode unshaded, blend_mul;

#include "res://hearth_light.gdshaderinc"

// Multiply only the rendered world. The HUD is drawn above this canvas item.
uniform vec2 hearth_uv;
uniform vec2 ground_scale;
uniform float night_strength = 1.0;

void fragment() {
	COLOR = vec4(mix(vec3(1.0), hearth_tint(UV, hearth_uv, ground_scale), night_strength), 1.0);
}
