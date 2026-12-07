shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform vec4 ink : source_color;
uniform vec4 pearl : source_color;
uniform float width = 0.22;
uniform float current = 0.0;
uniform float tip = 1.0;
uniform float length_m = 1.0;
uniform sampler2D grain : filter_linear, repeat_disable;
uniform sampler2D bloom : filter_linear, repeat_disable;

float packet_phase(float metres) {
	return fract(metres / 2.10 - current * 1.42);
}

float packet_envelope(float phase) {
	return smoothstep(0.31, 0.86, phase) * (1.0 - smoothstep(0.90, 1.0, phase));
}

void vertex() {
	float u = UV.x;
	vec3 tangent = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 crosswise = vec2(-tangent.y, tangent.x) / max(0.08, length(tangent.xy));
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float taper = mix(1.0, 0.28, smoothstep(0.33, 1.0, u));
	float edge = 0.89 + 0.08 * sin(u * 53.0) + 0.03 * sin(u * 157.0);
	float swell = 1.0 + 0.17 * packet_envelope(packet_phase(u * length_m));
	VERTEX.xy += crosswise * (UV.y * 2.0 - 1.0) * width * taper * edge * swell;
}

void fragment() {
	float x = UV.x * length_m;
	float y = UV.y * 2.0 - 1.0;
	// A narrow front and a longer tail travel in metres along the same grain.
	float phase = packet_phase(x);
	float packet = packet_envelope(phase);
	float weave = sin(x * 6.0) * 0.15 + sin(x * 11.8) * 0.065;
	float body = exp(-pow(abs(y - weave) * 2.85, 2.0));
	float rib = exp(-abs(y - weave) * 11.0);
	float thread = exp(-abs(y + weave * 0.6 + 0.30) * 15.0);
	vec4 flecks = texture(grain, vec2(0.12 + 0.77 * phase, UV.y));
	vec4 spill = texture(bloom, vec2(0.49, UV.y));
	float glint = packet * (body * 0.76 + rib * 0.32 + thread * 0.35 + flecks.r * flecks.a * 0.23);
	ALBEDO = mix(ink.rgb, pearl.rgb, clamp(0.10 * rib + glint, 0.0, 1.0));
	ALPHA = clamp(body * 0.78 + (rib + thread * 0.65) * (0.16 + packet * 0.28)
		+ spill.r * spill.a * 0.18, 0.0, 0.94) * (1.0 - smoothstep(0.70, 1.0, abs(y)))
		* smoothstep(0.0, 0.035, UV.x) * (1.0 - smoothstep(tip - 0.025, tip, UV.x));
}
