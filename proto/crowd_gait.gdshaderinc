// Gallop for batched enemy figures, shared by toon.gdshader and
// outline.gdshader so the ink hull follows the legs exactly.
// Per-instance data (MultiMesh custom data, written by crowd_renderer.gd):
//   r = hit flash, g = gait phase (radians), b = gait amplitude, a = charge brace.
// Legs are everything under the hip line in mesh space, faded in over gait_blend
// so the belly does not tear. Each leg swings about a line through the hip along X.
uniform float gait_hip = 0.0;                 // hip height (mesh space); 0 = no gait
uniform float gait_blend = 0.2;               // fade band under the hip
uniform float gait_split = 0.0;               // z above this is the front pair
uniform vec2 gait_pivot_z = vec2(0.7, -0.7);  // front / hind hip z
uniform float gait_leg_x = 0.2;               // legs sit at |x| >= this; keeps belly fur still
uniform float gait_angle = 0.5;               // swing at full amplitude, radians
uniform float gait_step_height = 0.0;         // optional four-beat gait, lift in mesh space
uniform float gait_step_stride_m = 1.0;

void gait_pose(inout vec3 v, inout vec3 n, vec4 custom, float forward_scale) {
	if (custom.a > 0.5) {
		// Lower the shoulders and muzzle into the charge while the four paws stay planted.
		float fore = smoothstep(-0.5, 0.8, v.z);
		float body = smoothstep(0.025, gait_hip + 0.07, v.y);
		v.y -= body * mix(0.07, 0.32, fore);
		v.z += body * mix(-0.06, 0.15, fore);
		return;
	}
	float amp = custom.b;
	if (gait_hip <= 0.0 || amp < 0.002) { return; }
	float w = (1.0 - smoothstep(gait_hip - gait_blend, gait_hip, v.y))
		* smoothstep(gait_leg_x * 0.5, gait_leg_x, abs(v.x));
	if (w <= 0.0) { return; }
	bool front = v.z > gait_split;
	if (gait_step_height > 0.0) {
		// Left hind, left front, right hind, right front. One hoof swings at
		// a time. The others travel back by the distance the actor moves.
		float offset = (v.x > 0.0 ? 0.5 : 0.0) - (front ? 0.25 : 0.0);
		float cycle = fract(custom.g / TAU + offset);
		float swing = clamp(cycle * 4.0, 0.0, 1.0);
		float travel = smoothstep(0.0, 1.0, swing) - cycle - 0.375;
		float lift = sin(PI * swing);
		v.y += w * amp * gait_step_height * lift * lift;
		v.z += w * amp * travel * gait_step_stride_m / forward_scale;
		return;
	}
	// Front and hind pair alternate; left and right trail by 0.4 rad.
	float ph = custom.g + (front ? 0.0 : PI) + (v.x > 0.0 ? 0.2 : -0.2);
	float a = w * amp * gait_angle * sin(ph);
	float cs = cos(a);
	float sn = sin(a);
	float pz = front ? gait_pivot_z.x : gait_pivot_z.y;
	vec2 r = vec2(v.y - gait_hip, v.z - pz);
	v.y = gait_hip + r.x * cs - r.y * sn;
	v.z = pz + r.x * sn + r.y * cs;
	n = vec3(n.x, n.y * cs - n.z * sn, n.y * sn + n.z * cs);
}
