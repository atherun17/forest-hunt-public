shader_type spatial;
render_mode diffuse_burley, specular_disabled, cull_back;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D bark_grain : source_color, repeat_enable, filter_linear_mipmap;
uniform bool use_vertex_color = true;
varying vec3 p;
varying vec3 local;
varying vec3 n;
void vertex() {
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	local=VERTEX;
	n=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment() {
	vec3 w=pow(abs(normalize(n)),vec3(2.));
	w/=max(dot(w,vec3(1.)),.001);
	vec3 t=texture(grain,p.yz*1.1).rgb*w.x+texture(grain,p.xz*1.1).rgb*w.y+texture(grain,p.xy*1.1).rgb*w.z;
	vec3 brush=texture(grain,p.xz*2.7+vec2(local.y*.31)).rgb;
	float cloud=sin(p.x*5.4+sin(p.z*7.1)*1.6+p.y*3.7)*.5+.5;
	float paint=clamp(t.g*.75+brush.g*.45+cloud*.24,0.,1.);
	vec3 foliage=mix(vec3(.105,.16,.085),vec3(.37,.41,.23),paint);
	foliage=mix(foliage, COLOR.rgb*.79,.32);
	float tips=smoothstep(.25,.95,n.y);
	foliage*=mix(vec3(.72,.83,.70),vec3(1.14,1.10,.89),tips);
	float needle=pow(.5+.5*sin(p.y*39.+sin(p.x*19.+p.z*21.)*2.8),4.);
	foliage*=.94+.12*needle;
	vec3 bark=texture(bark_grain,vec2(atan(local.z,local.x)*1.2,local.y*.66)).rgb;
	bark=mix(vec3(.11,.071,.044),vec3(.39,.29,.17),bark.r);
	bool wood=COLOR.r>COLOR.g*1.12 && COLOR.b<COLOR.r*.7;
	bool petal=COLOR.r>.55 && COLOR.g>.45 && COLOR.b>.32;
	ALBEDO=wood?bark:(petal?mix(COLOR.rgb,foliage,.15):foliage);
	ROUGHNESS=.96;
}
