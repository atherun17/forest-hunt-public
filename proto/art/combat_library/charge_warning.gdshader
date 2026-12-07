shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;

uniform sampler2D paint : source_color, filter_linear_mipmap, repeat_disable;
// A zero half angle selects the straight charge strip.
uniform vec2 sector;
uniform float sector_radius_m = 1.0;
uniform float rim_min_m = 0.0;
uniform bool wolf_charge = false;
uniform bool gate_contrast = false;
uniform vec3 ink : source_color = vec3(0.72, 0.19, 0.12);
uniform vec3 edge : source_color = vec3(1.0, 0.49, 0.30);

// Two affine rows per older decal map world XZ into its local ground plane.
uniform vec3 older_rows[16];
// Half angle, inner radius, and world scale along local X and Z.
uniform vec4 older_shapes[8];
uniform int older_count = 0;

varying vec2 ground_position;
varying vec2 decal_position;

void vertex() {
	decal_position = VERTEX.xz;
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float sector_sides(vec2 p, float half_angle) {
	return dot(vec2(abs(p.x), p.y), vec2(cos(half_angle), -sin(half_angle)));
}

float outside_previous(vec2 p, vec4 shape) {
	if (shape.x == 0.0) {
		return max((abs(p.x) - shape.y) * shape.z, (abs(p.y - 0.5) - 0.5) * shape.w);
	}
	float radius = length(p);
	float outside = max(radius - 1.0, shape.y - radius);
	if (shape.x < PI) {
		outside = max(outside, sector_sides(p, shape.x));
	}
	return outside * shape.z;
}

float crack_segment(vec2 p, vec2 start, vec2 finish, float width) {
	vec2 along = finish - start;
	float t = clamp(dot(p - start, along) / dot(along, along), 0.0, 1.0);
	float distance_to_line = length(p - start - along * t);
	float taper = width * mix(1.0, 0.28, t);
	return 1.0 - smoothstep(taper * 0.3, taper + 0.008, distance_to_line);
}

vec4 charge_paint(vec2 uv) {
	vec4 stroke = texture(paint, uv);
	if (wolf_charge) {
		if (uv.y >= 0.41) {
			return stroke;
		}
		// Draw the same two brush edges from the planted forepaws into the lane.
		// Sliding each edge keeps its weight even where the gap is narrow.
		float opening = smoothstep(0.075, 0.41, uv.y);
		float inset = (1.0 - opening) * 0.436;
		float along = mix(0.15, uv.y, smoothstep(0.07, 0.31, uv.y));
		float left_u = uv.x - inset;
		float right_u = uv.x + inset;
		vec4 left = texture(paint, vec2(left_u, along));
		vec4 right = texture(paint, vec2(right_u, along));
		left.a *= (1.0 - smoothstep(0.12, 0.29, left_u)) * smoothstep(-0.013, 0.012, left_u);
		right.a *= smoothstep(0.71, 0.88, right_u) * (1.0 - smoothstep(0.988, 1.013, right_u));
		vec4 fork = left.a >= right.a ? left : right;
		fork.a *= smoothstep(0.039, 0.085, uv.y);
		return mix(fork, stroke, smoothstep(0.34, 0.41, uv.y));
	}
	if (uv.y >= 0.31) {
		return stroke;
	}
	// The transparent mouth of the brush strip starts at the charger's feet.
	// Let the fork form the mouth before it joins the old side strokes.
	stroke.a *= smoothstep(0.09, 0.19, uv.y);
	vec2 p = uv * vec2(1.0, 2.6);
	vec2 root = vec2(0.50, 0.0);
	vec2 split = vec2(0.44, 0.21);
	vec2 left = vec2(0.24, 0.31);
	vec2 right = vec2(0.63, 0.30);
	float cut = crack_segment(p, root, split, 0.052);
	cut = max(cut, crack_segment(p, split, left, 0.031));
	cut = max(cut, crack_segment(p, left, vec2(0.048, 0.52), 0.024));
	cut = max(cut, crack_segment(p, split, right, 0.040));
	cut = max(cut, crack_segment(p, right, vec2(0.75, 0.27), 0.029));
	cut = max(cut, crack_segment(p, vec2(0.75, 0.27), vec2(0.95, 0.52), 0.022));
	cut = max(cut, 0.72 * crack_segment(p, right, vec2(0.70, 0.53), 0.020));
	float grain = texture(paint, vec2(0.03 + 0.035 * uv.x, 0.15 + uv.y)).r;
	float alpha = cut * mix(0.77, 1.0, grain);
	vec3 soil = mix(ink * 0.73, edge, 0.24 + 0.28 * (1.0 - cut) + grain * 0.12);
	float old_alpha = stroke.a * (1.0 - alpha);
	float coverage = alpha + old_alpha;
	return vec4((soil * alpha + stroke.rgb * old_alpha) / max(coverage, 0.0001), coverage);
}

vec4 sector_paint() {
	float radius = length(decal_position);
	float angle = atan(decal_position.x, decal_position.y + 0.000001);
	float arc = max(0.0, 1.0 - radius);
	float sides = -sector_sides(decal_position, sector.x);
	bool circle = sector.x >= PI;
	float distance_to_edge = circle ? arc : min(arc, sides);
	float rim_width = max(0.128, rim_min_m / sector_radius_m);
	float brush_depth = max(0.0, distance_to_edge) * (0.128 / rim_width);
	float run = circle || arc < sides ? angle / TAU : radius * sign(angle);
	// Wrap the irregular left-hand stroke of the charge brush along the rim.
	vec4 stroke = texture(paint, vec2(0.018 + brush_depth * 1.36, mix(0.10, 0.88, fract(run + 0.51))));

	float forks = circle ? 6.0 : 3.0;
	float turn = (angle / (2.0 * sector.x) + 0.5) * forks;
	float section = floor(turn);
	float along = fract(turn) - 0.5 + sin(section * 2.71) * (circle ? 0.27 : 0.09);
	vec2 crack_space = vec2(along * (2.0 * sector.x / forks) * radius, arc);
	float flip = mod(section, 2.0) * 2.0 - 1.0;
	float crack;
	if (circle) {
		float depth = 0.20 + 0.21 * abs(sin(section * 3.77 + 0.6));
		vec2 bend = vec2(-0.085 * flip, depth * 0.36);
		vec2 elbow = vec2(0.025 * flip, depth * 0.61);
		crack = crack_segment(crack_space, vec2(0.0, 0.044), bend, 0.013);
		crack = max(crack, crack_segment(crack_space, bend, elbow, 0.011));
		crack = max(crack, crack_segment(crack_space, elbow, vec2(-0.14 * flip, depth), 0.009));
		if (mod(section, 3.0) == 1.0) {
			crack = max(crack, 0.65 * crack_segment(crack_space, bend, vec2(-0.18 * flip, depth * 0.69), 0.010));
		}
		crack *= 0.64 + 0.27 * abs(cos(section * 4.13));
	} else {
		vec2 joint = vec2(0.045 * flip, 0.115);
		float length_scale = 0.92 + 0.12 * cos(section * 1.93);
		crack = crack_segment(crack_space, vec2(0.0, 0.044), joint, 0.015);
		crack = max(crack, crack_segment(crack_space, joint, vec2(0.112 * flip, 0.235 * length_scale), 0.013));
		crack = max(crack, 0.72 * crack_segment(crack_space, joint, vec2(-0.035 * flip, 0.196 * length_scale), 0.010));
	}

	float rim = min(1.0, stroke.a * 1.13) * (1.0 - smoothstep(0.084, 0.128, brush_depth));
	float light = max(0.34 * smoothstep(0.21, 0.60, stroke.r), crack * (circle ? 0.17 : 0.36));
	if (rim_min_m > 0.0) {
		float outer_paint = 1.0 - smoothstep(0.03, 0.09, brush_depth);
		rim = max(rim, 0.82 * outer_paint);
		light = max(light, 0.30 * outer_paint);
	}
	float outer_coverage = 1.0 - smoothstep(0.0, 0.026, brush_depth);
	rim = max(rim, 0.43 * outer_coverage);
	float alpha = max(rim, crack * 0.91);
	if (!circle && sector.y > 0.0) {
		alpha *= smoothstep(sector.y, sector.y + 0.14, radius);
	}
	return vec4(mix(ink, edge, light), alpha);
}

void fragment() {
	vec4 pigment = sector.x == 0.0 ? charge_paint(UV) : sector_paint();
	vec3 point = vec3(ground_position, 1.0);
	float coverage = 1.0;
	for (int i = 0; i < older_count; i++) {
		vec2 previous = vec2(dot(older_rows[2 * i], point), dot(older_rows[2 * i + 1], point));
		float outside = outside_previous(previous, older_shapes[i]);
		// Leave a short gap alongside the older rim as well as inside it.
		coverage = min(coverage, smoothstep(0.13, 0.22, outside));
	}
	if (gate_contrast) {
        // Warm rim and subdued transparent fill stay readable on ochre soil.
        // Only the gate sector opts in; field and earlier tutorial attacks do not.
        float d = min(1.0-length(decal_position), -sector_sides(decal_position, sector.x));
        float rim = 1.0-smoothstep(0.035,0.105,d);
        float interior = smoothstep(0.0,0.04,d);
        pigment.rgb = mix(ink, mix(pigment.rgb,edge,0.72), max(rim,pigment.a));
        pigment.a = max(pigment.a, max(0.24*interior,0.92*rim));
    }
    ALBEDO = pigment.rgb;
    ALPHA = pigment.a * coverage;
}
