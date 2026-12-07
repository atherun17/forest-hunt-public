shader_type canvas_item;

uniform float opening : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 distance_from_focus = abs(UV - vec2(0.47, 0.53));
	float lid = distance_from_focus.y + distance_from_focus.x * distance_from_focus.x * 0.8;
	float shade = smoothstep(opening * 0.64 - 0.12, opening * 0.64 + 0.05, lid);
	COLOR = vec4(0.08, 0.055, 0.047, shade * 0.97);
}
