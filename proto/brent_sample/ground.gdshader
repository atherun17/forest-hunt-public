shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D strokes : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 world;
float height_at(vec2 p) {
    float edge = smoothstep(10.5,19.0,max(abs(p.x),abs(p.y)));
    return edge*(0.8+0.65*sin(p.x*0.21+p.y*0.12)+0.42*cos(p.y*0.31-p.x*0.08));
}
void vertex() {
    vec2 p = VERTEX.xz;
    VERTEX.y += height_at(p);
    float h = height_at(p);
    NORMAL = normalize(vec3(h-height_at(p+vec2(0.08,0)),0.08,h-height_at(p+vec2(0,0.08))));
    world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}
void fragment() {
    vec2 p=world.xz;
    float lane=abs(p.y-(3.4+1.0*sin(p.x*0.29)));
    float crossing=abs(p.x-(0.3+sin(p.y*0.32)*1.3))+max(0.0,-p.y-3.0)*1.8;
    float distance_to_path=min(lane,crossing*1.25);
    float rough=texture(grass,p*0.38).g*0.75+0.22*sin(p.x*2.1+p.y*1.7);
    float track=1.0-smoothstep(1.38,2.07,distance_to_path+rough);
    float border=smoothstep(1.05,1.42,distance_to_path+rough)*(1.0-smoothstep(1.76,2.25,distance_to_path+rough));
    vec3 g0=texture(grass,p*0.34).rgb;
    float g_lum=dot(g0,vec3(0.299,0.587,0.114));
    vec3 g=mix(vec3(0.13,0.16,0.075),vec3(0.38,0.39,0.19),smoothstep(0.18,0.72,g_lum));
    float blades=dot(mix(texture(strokes,p*0.9).rgb,texture(strokes,vec2(p.y,-p.x)*1.7).rgb,0.42),vec3(0.299,0.587,0.114));
    g*=0.65+0.72*blades;
    float patch=0.5+0.5*sin(p.x*0.79+p.y*0.39)*cos(p.y*0.51-p.x*0.21);
    vec3 d0=texture(dirt,p*0.43).rgb;
    float d_lum=dot(d0,vec3(0.299,0.587,0.114));
    vec3 d=mix(vec3(0.22,0.15,0.095),vec3(0.54,0.40,0.26),smoothstep(0.18,0.78,d_lum));
    g=mix(g,d,smoothstep(0.69,0.96,patch)*0.44);
    vec3 s=texture(stone,p*0.65).rgb*vec3(0.55,0.54,0.46);
    float court=(1.0-smoothstep(9.0,10.0,abs(p.x)))*smoothstep(-7.9,-6.8,p.y)*(1.0-smoothstep(1.8,3.1,p.y));
    float courtyard=0.78*court;
    ALBEDO=mix(mix(g,d,max(track,courtyard)),s,max(border*0.68,courtyard*0.50));
    ROUGHNESS=1.0;
    SPECULAR=0.05;
}
