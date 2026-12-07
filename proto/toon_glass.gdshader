shader_type spatial;
render_mode unshaded, cull_back;

// Translucent variant of toon.gdshader (slime shell). Kept separate because
// writing ALPHA moves a material into the sorted transparent pass.
#include "res://toon_light.gdshaderinc"

uniform float glass_alpha : hint_range(0.0, 1.0) = 0.50;

void vertex() { toon_normal = MODEL_NORMAL_MATRIX * NORMAL; }

void fragment() {
	ALBEDO = actor_night_paint(COLOR.rgb * toon_tone(), SCREEN_UV);
	ALPHA = glass_alpha;
}
