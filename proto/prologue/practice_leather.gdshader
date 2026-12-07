shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
varying vec3 local_pos;
void vertex() {
	local_pos = VERTEX;
}
void fragment() {
	vec3 tex = texture(grain, UV * 2.0).rgb;
	float wear = dot(tex,vec3(0.30,0.59,0.11));
	float seam = 1.0 - smoothstep(0.015,0.035,abs(fract(UV.y*5.0)-0.5));
	float stitch = step(0.45,fract(UV.x*29.0))*seam;
	vec3 hide = mix(vec3(0.24,0.115,0.064),vec3(0.52,0.34,0.19),wear);
	ALBEDO = mix(hide,vec3(0.65,0.49,0.29),stitch*0.72);
	ROUGHNESS = 0.87;
}
