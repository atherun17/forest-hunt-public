vec3 hearth_tint(vec2 uv, vec2 hearth_uv, vec2 ground_scale) {
	float metres = length((uv - hearth_uv) * ground_scale);
	float firelight = 1.0 - smoothstep(0.8, 6.0, metres);
	return mix(vec3(0.525, 0.588, 0.808), vec3(1.0, 0.862, 0.664), firelight);
}
