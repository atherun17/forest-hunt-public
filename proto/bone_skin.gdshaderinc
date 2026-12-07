// Linear blend skinning in the vertex shader, for figures prepared by
// art/hero_skin.gd. Godot's own GLES3 skinning runs as a transform-feedback
// pass that some phone drivers skip: on Android the hero slid around in its
// bind pose while every clip played on PC. CUSTOM0 holds four bind indices,
// CUSTOM1 their weights, and bone_rows the top three rows of
// (bone pose * bind pose) per bind, written after every animation step.
// Off for everything else.
uniform bool bone_skin = false;
uniform vec4 bone_rows[216];	// 72 binds x 3 rows (hero_skin.gd MAX_BINDS)

void skin_pose(inout vec3 v, inout vec3 n, vec4 index, vec4 weight) {
	ivec4 b = ivec4(index + vec4(0.5)) * 3;
	vec4 r0 = bone_rows[b.x] * weight.x + bone_rows[b.y] * weight.y + bone_rows[b.z] * weight.z + bone_rows[b.w] * weight.w;
	vec4 r1 = bone_rows[b.x + 1] * weight.x + bone_rows[b.y + 1] * weight.y + bone_rows[b.z + 1] * weight.z + bone_rows[b.w + 1] * weight.w;
	vec4 r2 = bone_rows[b.x + 2] * weight.x + bone_rows[b.y + 2] * weight.y + bone_rows[b.z + 2] * weight.z + bone_rows[b.w + 2] * weight.w;
	vec4 p = vec4(v, 1.0);
	v = vec3(dot(r0, p), dot(r1, p), dot(r2, p));
	n = vec3(dot(r0.xyz, n), dot(r1.xyz, n), dot(r2.xyz, n));
}
