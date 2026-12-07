// Sample continuous layout coordinates across the seams of the 4 m kit.
float grain_seed(vec2 cell) {
	uvec2 c = uvec2(ivec2(cell));
	uint h = c.x * 374761393u + c.y * 668265263u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	return float(h ^ (h >> 16u)) / 4294967296.0;
}

float grain_at(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	vec4 seeds = vec4(grain_seed(cell), grain_seed(cell + vec2(1.0, 0.0)),
		grain_seed(cell + vec2(0.0, 1.0)), grain_seed(cell + vec2(1.0)));
	return mix(mix(seeds.x, seeds.y, t.x), mix(seeds.z, seeds.w, t.x), t.y);
}
