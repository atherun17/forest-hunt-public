shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform bool scarred = true;
varying vec3 local_at;
void vertex() { local_at = VERTEX; }
void fragment() {
	vec3 p = local_at;
	float angle = atan(p.x,p.z);
	// Angular coordinates match the actual carved trunk (x=cos(a), z=sin(a)).
	float a = atan(p.z,p.x);
	float da = abs(atan(sin(a-.59),cos(a-.59)));
	vec2 uv = vec2(angle*1.8,p.y*.52);
	vec3 painted = texture(grain,uv).rgb;
	float warp = sin(p.y*4.7+angle*5.)*.18+sin(p.y*11.3)*.045;
	float fibers = sin(angle*41.+warp*8.);
	float grain_line = pow(.5+.5*sin(angle*69.+warp*15.),6.);
	vec3 bark = mix(vec3(.12,.076,.043),vec3(.34,.25,.15),painted.r*.82+.08);
	bark *= .90+.12*fibers-.20*grain_line;
	bark = mix(bark,vec3(.19,.23,.105),(.5+.5*sin(angle*9.+p.y*4.))*(1.-smoothstep(.05,.62,p.y))*.65);
	float uneven = .045*sin(a*43.)+.03*sin(a*21.+p.y*13.);
	float h = abs(p.y-.99-.10*sin(a*3.)+uneven);
	float tear = (1.-smoothstep(.32,.42,h))*(1.-smoothstep(.92,1.18,da));
	float hollow = (1.-smoothstep(.12,.29,h))*(1.-smoothstep(.48,.90,da));
	vec3 wood = mix(vec3(.43,.28,.12),vec3(.67,.48,.25),painted.r*.7+.15);
	wood *= .81+.19*sin(a*67.+p.y*20.);
	vec3 inside = mix(vec3(.23,.14,.067),vec3(.47,.32,.15),painted.r)*(.76+.24*sin(a*49.+p.y*34.));
	ALBEDO = scarred ? mix(bark,mix(wood,inside,hollow),tear) : bark;
	ROUGHNESS = .93;
}