shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float half_angle = 0.96;
uniform vec3 ink : source_color = vec3(0.09, 0.26, 0.26);
uniform vec3 dry_paint : source_color = vec3(0.64, 0.84, 0.78);
varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;
}

void fragment() {
	float reach = length(ground);
	float angle = atan(ground.x, max(ground.y, 0.001));
	float side = ground.y * sin(half_angle) - abs(ground.x) * cos(half_angle);
	float arc = 1.0 - reach;
	float feather = smoothstep(0.0, 0.032, min(arc, side));
	float root_fade = smoothstep(0.08, 0.32, reach);

	// Dark pigment remains visible over sunlit grass. The ground grain shows through.
	float grain = sin(angle * 38.0 + reach * 25.0) * 0.58
		+ sin(angle * 91.0 - reach * 38.0) * 0.28;
	float wash = (0.29 + grain * 0.085) * smoothstep(0.08, 0.80, reach);

	// A wide sweep tapers into the two radial edges. The dry hairs lean with the cut.
	float sweep = smoothstep(-half_angle, half_angle, angle);
	float arc_width = mix(0.09, 0.22, sweep);
	float rim = 1.0 - smoothstep(0.026, arc_width + grain * 0.032, arc);
	float flank = (1.0 - smoothstep(0.016, 0.090 + grain * 0.022, side)) * 0.70;
	float bristle = abs(arc - (0.057 + 0.066 * sweep + 0.009 * grain));
	float hairs = (1.0 - smoothstep(0.008, 0.048, bristle))
		* (0.37 + 0.63 * smoothstep(-0.6, 0.7, grain)) * smoothstep(0.03, 0.42, sweep);

	ALBEDO = mix(ink, dry_paint, hairs * 0.78);
	ALPHA = feather * root_fade * max(wash, max(rim * 0.91, flank));
}
