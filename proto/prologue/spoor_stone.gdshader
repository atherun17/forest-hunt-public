shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
varying vec3 p;
varying vec3 n;
void vertex() {
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	n=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment() {
	vec3 w=pow(abs(normalize(n)),vec3(2.));
	w/=max(dot(w,vec3(1.)),.001);
	vec3 t=texture(grain,p.yz*.94).rgb*w.x+texture(grain,p.xz*.94).rgb*w.y+texture(grain,p.xy*.94).rgb*w.z;
	vec3 fine=texture(grain,p.xz*2.4+vec2(p.y*.45,p.y*.17)).rgb;
	float seam=sin(p.y*7.8+sin(p.x*2.5+p.z*3.2)*1.45);
	float seam2=sin(p.y*12.1+p.z*1.7+sin(p.x*4.0)*.8);
	float fracture=smoothstep(.86,.99,seam)*smoothstep(-.25,.75,seam2);
	float paint=clamp(t.r*.84+fine.r*.38+.12*seam,0.,1.);
	vec3 stone=mix(vec3(.19,.22,.19),vec3(.56,.53,.43),paint);
	stone*=1.-.26*fracture;
	float moss=smoothstep(.24,.70,t.g+.24*sin(p.x*5.2+p.z*3.8))*smoothstep(-.22,.68,n.y);
	vec3 moss_paint=mix(vec3(.17,.23,.095),vec3(.41,.43,.22),fine.g*.9);
	ALBEDO=mix(stone,moss_paint,moss*.72);
	ROUGHNESS=.98;
}
