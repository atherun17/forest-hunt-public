shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D source_atlas : source_color, filter_nearest_mipmap, repeat_disable;
uniform vec4 base : source_color = vec4(0.42, 0.45, 0.37, 1.0);
uniform vec4 moss : source_color = vec4(0.34, 0.42, 0.30, 1.0);
uniform float atlas_weight = 0.0;
uniform float moss_amount = 0.0;
uniform float metal_amount = 0.0;
uniform bool masonry = false;
uniform bool earthen = false;
varying vec3 world;
varying vec3 world_normal;

float hash21(vec2 at) {
	return fract(sin(dot(at, vec2(127.1, 311.7))) * 43758.5453);
}

float grain(vec2 at) {
	vec2 cell = floor(at);
	vec2 fraction = fract(at);
	vec2 blend = fraction * fraction * (3.0 - 2.0 * fraction);
	return mix(mix(hash21(cell), hash21(cell + vec2(1, 0)), blend.x),
		mix(hash21(cell + vec2(0, 1)), hash21(cell + vec2(1, 1)), blend.x), blend.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 at = world.xz + vec2(world.y * 0.55, world.y * 0.8);
	float colour = grain(at * 0.64) * 0.72 + grain(at * 3.8) * 0.28;
	float flecks = grain(at * 21.0);
	float n = clamp(world_normal.y, 0.0, 1.0);
	vec3 texel = texture(source_atlas, UV).rgb;
	float shade = dot(texel, vec3(0.30, 0.58, 0.12));
	float growth = smoothstep(0.52, 0.70, colour + n * 0.09) * moss_amount;
	float facing = smoothstep(0.23, 0.79, n);
	float joint = fract(world.y * 1.6 + grain(at * 3.0) * 0.10);
	float crevice = (1.0 - smoothstep(0.025, 0.075, min(joint, 1.0 - joint))) * (1.0 - facing);
	if (masonry) {
		float cap = facing * smoothstep(0.48, 0.72, grain(at * 4.7) * 0.68 + colour * 0.32);
		float recess = crevice * smoothstep(0.61, 0.79, colour) * 0.3;
		growth = clamp(cap + recess, 0.0, 1.0) * moss_amount;
	}
	vec3 tinted = mix(base.rgb, moss.rgb, growth);
	float surface = mix(1.0, mix(0.53, 1.23, smoothstep(0.11, 0.70, shade)), atlas_weight);
	if (masonry) {
		vec2 brush = at * vec2(5.0, 16.0);
		float pigment = grain(brush) * 0.65 + grain(brush * 2.7) * 0.35;
		float wear = grain(at * 2.4 + vec2(17.0, 9.0));
		float edge_buildup = smoothstep(0.09, 0.16, joint) * (1.0 - smoothstep(0.16, 0.24, joint));
		vec3 minerals = mix(vec3(0.76, 0.83, 0.88), vec3(1.19, 1.10, 0.97), wear);
		tinted *= minerals;
	surface *= 0.88 + pigment * 0.20 + flecks * 0.06;
		surface *= 1.0 - crevice * (0.20 + wear * 0.12);
		surface += 0.03 * edge_buildup * wear;
	}
	float erosion = smoothstep(0.36, 0.73, grain(at * 7.5));
	vec3 oxidized = mix(tinted, tinted * vec3(0.70, 0.45, 0.34), erosion * metal_amount);
	ALBEDO = oxidized * surface * (0.82 + colour * 0.28 + flecks * 0.10);
	if (earthen) {
		// Dry earth catches the dusk light. Cool fill preserves its brown undertone.
		float patch = grain(at * 0.85) * 0.58 + grain(at * 2.9) * 0.42;
		ALBEDO *= vec3(0.66, 0.88, 0.92) * mix(0.79, 1.19, smoothstep(0.28, 0.76, patch));
		EMISSION = base.rgb * vec3(0.05, 0.24, 0.21) * surface;
	}
	if (masonry) {
		// Soft fill keeps top moss distinct from rust under the red directional light.
		EMISSION = moss.rgb * growth * (0.12 + flecks * 0.18);
	}
	ROUGHNESS = mix(0.91, 0.74, metal_amount);
	METALLIC = metal_amount * 0.28;
}
