shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform sampler2D ink : source_color, filter_linear, repeat_disable;
uniform float dryness : hint_range(0.0, 1.0);

void fragment() {
	vec4 pigment = texture(ink, UV);
	// Stagger the bristles so pale, thin ink breaks before the dark sweep.
	vec2 bristle = floor(UV * vec2(44.0, 76.0));
	float grain = fract(sin(dot(bristle, vec2(127.1, 311.7))) * 43758.5453);
	float hold = clamp(0.24 + 0.52 * (1.0 - pigment.g) + 0.20 * grain, 0.0, 1.0);
	float residue = 1.0 - smoothstep(hold - 0.22, hold + 0.15, dryness);
	ALBEDO = pigment.rgb * vec3(0.91, 1.0, 0.94);
	ALPHA = pigment.a * 0.96 * residue * (1.0 - 0.48 * dryness);
}
