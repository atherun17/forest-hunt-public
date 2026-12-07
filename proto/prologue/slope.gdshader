shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D grass : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D earth : source_color, repeat_enable, filter_linear_mipmap;
uniform bool borg_tracks = false;
uniform bool dog_tracks = false;
varying vec2 at;


// Cloven toe outline: tapered, squared shoulders, pointed tips. The two toes
// have different lengths and tilt; each step gets a distinct distortion.
float toe_field(vec2 p, float seed) {
	float side=sign(p.x);
	vec2 q=vec2(abs(p.x)-.265,p.y+.065*side);
	q.x+=.08*q.y*side+.037*sin(q.y*7.+seed);
	float width=mix(.245,.195,smoothstep(-.12,.46,q.y));
	float end=.43+.06*side*sin(seed+1.2);
	vec2 v=abs(vec2(q.x/width,(q.y+.035)/end));
	return pow(pow(v.x,3.)+pow(v.y,3.),1./3.);
}
vec3 print_relief(vec2 p,vec2 center,float angle,vec2 size,float seed,vec3 soil) {
	vec2 d=p-center;
	vec2 q=vec2(cos(angle)*d.x+sin(angle)*d.y,-sin(angle)*d.x+cos(angle)*d.y)/size;
	q+=vec2(sin(q.y*8.+seed),sin(q.x*10.+seed*3.))*.018;
	float f=toe_field(q,seed);
	float pit=1.-smoothstep(.72,1.04,f);
	float rim=smoothstep(.76,1.02,f)*(1.-smoothstep(1.02,1.31,f));
	float crumb=(.5+.5*sin(q.x*39.+sin(q.y*31.)+seed))*rim;
	rim *= mix(.55,1.,smoothstep(-.40,.42,q.y));
	float scuff=(1.-smoothstep(.85,1.5,f))*(.45+.55*soil.r);
	return vec3(pit,rim*.8+crumb*.2,scuff);
}
vec3 spoor_relief(vec2 p,vec3 dirt) {
	vec3 relief=print_relief(p,vec2(44.,-3.45),.90,vec2(.98,1.08),.8,dirt);
	relief=max(relief,print_relief(p,vec2(45.95,-4.15),1.53,vec2(.80,.98),3.2,dirt));
	relief=max(relief,print_relief(p,vec2(47.65,-4.50),.95,vec2(.91,1.18),5.1,dirt));
	relief=max(relief,print_relief(p,vec2(49.3,-5.6),1.38,vec2(.69,.89),7.4,dirt));
	return relief;
}
// Small four-toed dog spoor on the chapter-eight dirt, distinct from the
// much larger two-toed Borg bowls beyond the bend. Only revealed after combat.
float paw_ellipse(vec2 q, vec2 center, vec2 radius) {
	return length((q-center)/radius);
}
vec2 paw_relief(vec2 p,vec2 center,float angle,float scale) {
	vec2 d=(p-center)/scale;
	vec2 q=vec2(-sin(angle)*d.x+cos(angle)*d.y,cos(angle)*d.x+sin(angle)*d.y);
	float f=paw_ellipse(q,vec2(0.,-.08),vec2(.145,.105));
	f=min(f,paw_ellipse(q,vec2(-.141,.064),vec2(.053,.071)));
	f=min(f,paw_ellipse(q,vec2(-.051,.145),vec2(.050,.080)));
	f=min(f,paw_ellipse(q,vec2(.059,.137),vec2(.054,.076)));
	f=min(f,paw_ellipse(q,vec2(.151,.043),vec2(.047,.065)));
	f+=.042*sin(q.x*87.+q.y*61.);
	return vec2(1.-smoothstep(.68,1.02,f),smoothstep(.83,1.03,f)*(1.-smoothstep(1.03,1.34,f)));
}
vec2 dog_relief(vec2 p) {
	vec2 r=paw_relief(p,vec2(34.65,-.20),.13,1.18);
	r=max(r,paw_relief(p,vec2(35.38,.07),-.09,1.10));
	r=max(r,paw_relief(p,vec2(36.08,-.45),.18,1.21));
	r=max(r,paw_relief(p,vec2(36.98,-.12),.04,1.12));
	return r;
}
void vertex() {
	at=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	if (borg_tracks && at.x>42.6 && at.x<50.6 && at.y> -7.6 && at.y<-.5) {
		vec3 dirt=textureLod(earth,at*.93,0.).rgb;
		vec3 r=spoor_relief(at,dirt);
		VERTEX.y += -.100*r.x + .026*r.y;
	}
}
float segment_distance(vec2 p,vec2 a,vec2 b) {
	vec2 d=b-a;
	return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.));
}
void fragment() {
	vec2 uv = at * 0.28;
	vec3 leaf = texture(grass, uv).rgb;
	vec3 fine = texture(grass, uv*2.27+vec2(.34,.71)).rgb;
	float pockets = sin(at.x*1.13+sin(at.y*.91)*1.8)*sin(at.y*1.39+at.x*.41);
	float shade = smoothstep(-.7,.65,pockets);
	leaf = mix(leaf,fine,.35)*mix(vec3(.70,.76,.69),vec3(1.03,1.02,.88),shade);
	vec3 soil = texture(earth, uv * 0.79).rgb;
	float verge = abs(at.y + max(at.x - 33., 0.) * 0.34 - 0.65 * sin(at.x * 0.39));
	float upper = abs(at.y + max(at.x - 31., 0.) * 0.94);
	// Two visible treads diverge across the existing encounter area.
	float branch = segment_distance(at,vec2(30.5,0.5),vec2(37.4,3.7));
	float path = min(min(verge, upper + 0.55), branch);
	path = min(path, segment_distance(at, vec2(23.62,-2.40), vec2(31.2,0.65)));
	// Past the fight there is one road: sweep around the outside of the
	// stone shoulder, then turn downhill into the clearing and toward Brent.
	if (at.x>36.0) {
		vec2 a=vec2(36.4,-.55), b=vec2(38.6,4.1), c=vec2(43.1,-3.1), d=vec2(49.,-5.7);
		float turn=min(segment_distance(at,a,b),min(segment_distance(at,b,c),segment_distance(at,c,d)));
		path=min(path,turn);
	}
	float worn = 1. - smoothstep(0.62, 1.8, path + 1.05 * leaf.g);
	float dirt_pockets = smoothstep(.31,.87,pockets+fine.r*.36)*.28;
	float edge_mottle = (1.-smoothstep(1.35,2.75,path))*smoothstep(-.2,.6,pockets)*.32;
	worn = max(worn,max(dirt_pockets,edge_mottle));
	vec3 color = mix(leaf * vec3(.72,.80,.87), soil * vec3(.79,.83,.92), worn);
	// The stone shoulder sits in a bed of exposed shale which rises into the
	// rooted bank. Broken edges leave a few tongues of grass between stones.
	float ledge = segment_distance(at, vec2(39.12,-1.15), vec2(37.70,-4.90));
	float shale = 1.0 - smoothstep(.66, 1.43, ledge + pockets*.20 + fine.g*.29);
	float earth_value = dot(soil, vec3(.299,.587,.114));
	color = mix(color, earth_value * vec3(.89,.91,.76), shale*.86);
	// The shallow paw pads darken the compressed dirt and catch light at
	// their lip without an overlay plane or a combat telegraph.
	if (dog_tracks && at.x>34.1 && at.x<37.5 && abs(at.y)<.9) {
		vec2 paw=dog_relief(at);
		vec3 grains=texture(earth,at*1.8).rgb;
		vec3 floor_soil=soil*vec3(.55,.49,.42)*mix(.82,1.12,grains.r);
		color=mix(color,soil*vec3(.87,.84,.79),paw.y*.27);
		color=mix(color,floor_soil,paw.x*.94);
		if (paw.x+paw.y>.001) {
			float dx=dot(dog_relief(at+vec2(.013,0.))-dog_relief(at-vec2(.013,0.)),vec2(-.012,.003))/.026;
			float dz=dot(dog_relief(at+vec2(0.,.013))-dog_relief(at-vec2(0.,.013)),vec2(-.012,.003))/.026;
			NORMAL=normalize((VIEW_MATRIX*vec4(normalize(vec3(.105-dx,1.,-dz)),0.)).xyz);
		}
	}
	if (borg_tracks && at.x>42.6 && at.x<50.6) {
		vec3 dirt=texture(earth,at*.93).rgb;
		vec3 relief=spoor_relief(at,dirt);
		float damp=(1.-smoothstep(1.0,2.5,abs(at.y+3.45+(at.x-44.)*.31)))*.22;
		color=mix(color,soil*vec3(.66,.58,.47),damp);
		float grey=dot(soil,vec3(.299,.587,.114));
		vec3 wet=mix(soil,vec3(grey)*vec3(.92,.94,.87),.77);
		vec3 interior=mix(soil,wet,.53)*mix(.61,.88,dirt.r);
		vec3 lip=mix(soil,vec3(.56,.44,.29),.35)*mix(.88,1.18,dirt.g);
		color=mix(color,wet*.83,relief.z*.65);
		color=mix(color,lip,relief.y*.70);
		color=mix(color,interior,relief.x*.86);
		// Analytic finite-difference normal from the same world-space
		// depression profile, avoiding doubled screen-space derivatives.
		if (relief.x+relief.y>.001) {
			vec3 px=spoor_relief(at+vec2(.026,0.),dirt);
			vec3 mx=spoor_relief(at-vec2(.026,0.),dirt);
			vec3 pz=spoor_relief(at+vec2(0.,.026),dirt);
			vec3 mz=spoor_relief(at-vec2(0.,.026),dirt);
			float dx=dot(px-mx,vec3(-.100,.026,0.))/.052;
			float dz=dot(pz-mz,vec3(-.100,.026,0.))/.052;
			NORMAL=normalize((VIEW_MATRIX*vec4(normalize(vec3(.105-dx,1.,-dz)),0.)).xyz);
		}
	}
	ALBEDO=color;
	ROUGHNESS=.95;
}
