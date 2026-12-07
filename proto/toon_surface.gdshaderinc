// Reusable toon material. Build it through art/toon_kit.gd, not by hand.
// Flat paint: set ink_color. Baked vertex-coloured figures: use_vertex_color.
// Textured figures (the hero): use_albedo_texture.
#include "res://toon_light.gdshaderinc"
#include "res://crowd_gait.gdshaderinc"
#include "res://bone_skin.gdshaderinc"

uniform vec4 ink_color : source_color = vec4(1.0);
uniform bool use_vertex_color = false;
uniform bool use_albedo_texture = false;
uniform float albedo_mip_bias = 0.0;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap;
uniform bool model_palette = false;
uniform bool soft_face_tone = false;
uniform vec4 navy_shadow : source_color = vec4(0.1412, 0.2039, 0.2784, 1.0);

// Batched enemies only (ToonKit.enemy_figure): hit flash and gallop read the
// MultiMesh custom data. Off for everything else, which stays untouched.
uniform bool crowd_anim = false;
uniform vec4 flash_color : source_color = vec4(1.0, 0.99, 0.95, 1.0);
varying float flash;
uniform float hero_hit_flash = 0.0;
// Awaken glow (hero looks only): alpha 0 = off. A warm wash plus a brighter rim.
uniform vec4 glow_color : source_color = vec4(1.0, 0.78, 0.32, 0.0);

// Opt-in finish for the tutorial's slope foliage and gate-raid fur.
uniform int nature_finish = 0; // 1 foliage/bark, 2 fur
varying vec3 nature_local;

float nature_hash(vec3 p) {
    p = fract(p * 0.3183099 + vec3(0.13, 0.27, 0.41));
    return fract(17.0 * p.x * p.y * p.z * (p.x + p.y + p.z));
}
float nature_noise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(mix(nature_hash(i), nature_hash(i+vec3(1,0,0)), f.x),
                   mix(nature_hash(i+vec3(0,1,0)), nature_hash(i+vec3(1,1,0)), f.x), f.y),
               mix(mix(nature_hash(i+vec3(0,0,1)), nature_hash(i+vec3(1,0,1)), f.x),
                   mix(nature_hash(i+vec3(0,1,1)), nature_hash(i+vec3(1,1,1)), f.x), f.y), f.z);
}

uniform bool weathered_structure = false;
// Natural props: use existing painted terrain textures and soften the cel bands.
uniform bool forest_finish = false;
uniform bool forest_stone = false;
uniform bool forest_fur = false;
uniform sampler2D forest_leaf_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D forest_bark_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D forest_stone_tex : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 forest_position;
varying vec3 forest_normal;

vec3 forest_sample(sampler2D tex, vec3 p, vec3 n) {
	vec3 weight = pow(abs(normalize(n)), vec3(3.0));
	weight /= max(dot(weight, vec3(1.0)), 0.001);
	return texture(tex, p.yz).rgb * weight.x +
		texture(tex, p.xz).rgb * weight.y + texture(tex, p.xy).rgb * weight.z;
}

varying vec3 structure_position;

uniform bool slope_paint = false;
uniform bool slope_stone = false;
uniform sampler2D slope_brush : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D slope_stone_grain : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 slope_local;
varying vec3 slope_normal;

uniform bool forge_finish = false;
uniform sampler2D forge_stone : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D forge_roof : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D forge_wood : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 local_structure;
varying vec3 local_structure_normal;

vec3 forge_paint(vec3 atlas) {
	vec3 p = local_structure;
	vec3 n = abs(normalize(local_structure_normal));
	vec2 face = vec2(n.x > n.z ? p.z : p.x, -p.y);
	face = n.y > 0.8 ? p.xz : face;
	float value = dot(atlas, vec3(0.2126, 0.7152, 0.0722));
	// The atlas keeps the original baked shading and identifies the roof and timber.
	float warm = 1.0 - smoothstep(0.75, 0.90, atlas.g / max(atlas.r, 0.01));
	float tile = (1.0 - smoothstep(0.28, 0.43, atlas.g / max(atlas.r, 0.01))) * warm;
	vec3 stone = texture(forge_stone, face * 1.75).rgb;
	vec3 wood = texture(forge_wood, face * 1.60).rgb;
	vec2 slope = vec2(p.z, -p.y + p.x * sign(local_structure_normal.x) * 0.18);
	vec3 shingle = texture(forge_roof, slope * vec2(1.65, 2.5)).rgb;
	float roof_value = dot(shingle, vec3(0.45, 0.47, 0.08));
	vec3 slate = vec3(0.42, 0.48, 0.50) * (0.56 + 1.05 * roof_value);
	vec3 mason = stone * mix(vec3(0.65, 0.72, 0.76), vec3(1.14, 1.07, 0.96), smoothstep(0.21, 0.76, value));
	// The tools and forge mouth use the darkest atlas swatches.
	mason = mix(atlas, mason, smoothstep(0.15, 0.39, value));
	wood *= mix(0.61, 1.28, smoothstep(0.13, 0.62, value));
	return mix(mix(mason, wood, warm), slate, tile);
}

void vertex() {
	nature_local = VERTEX;
	vec3 n = NORMAL;
	if (slope_paint) {
		slope_local = VERTEX;
		slope_normal = NORMAL;
	}
	flash = 0.0;
	if (bone_skin) { skin_pose(VERTEX, n, CUSTOM0, CUSTOM1); }
	if (crowd_anim) {
		flash = INSTANCE_CUSTOM.r;
		gait_pose(VERTEX, n, INSTANCE_CUSTOM, length(MODEL_MATRIX[2].xyz));
	}
	toon_normal = MODEL_NORMAL_MATRIX * n;
	if (forest_finish) {
		forest_position = VERTEX;
		forest_normal = n;
	}
	structure_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (forge_finish) {
		local_structure = VERTEX;
		local_structure_normal = NORMAL;
	}
}

void fragment() {
	vec3 paint = ink_color.rgb;
	if (use_vertex_color) { paint *= COLOR.rgb; }
	if (use_albedo_texture) { paint *= texture(albedo_texture, UV, albedo_mip_bias).rgb; }
	if (forge_finish) { paint = forge_paint(paint); }
	if (weathered_structure) {
		float luma = dot(paint, vec3(0.2126, 0.7152, 0.0722));
		float tile_red = smoothstep(0.08, 0.28, paint.r - max(paint.g, paint.b));
		vec3 warm_tint = vec3(luma) * vec3(1.06, 1.00, 0.91);
		vec3 slate = vec3(0.24, 0.25, 0.24) * (0.78 + luma * 0.75);
		paint = mix(mix(paint, warm_tint, 0.24), slate, tile_red * 0.78);
		vec3 p = structure_position;
		float plaster = sin(p.x * 3.7 + p.z * 4.3 + sin(p.y * 4.4)) * sin(p.z * 6.2 - p.y * 5.3);
		float grain = sin(p.y * 23.0 + sin(p.x * 5.4 + p.z * 6.9)) * 0.02;
		paint *= 1.0 + plaster * 0.085 + grain;
	}
	if (nature_finish != 0) {
        // Object-space broad brush masses and smaller strokes do not swim as
        // a wolf moves or a tree fades. Retain the authored palette and horn.
        vec3 p = nature_local;
        float broad = nature_noise(p * 5.2);
        float grain = nature_noise(p * (nature_finish == 2 ? vec3(35,18,9) : vec3(15,19,15)));
        float strokes = smoothstep(0.28, 0.76, nature_noise(p * vec3(23,9,23)));
        float luma = dot(paint, vec3(0.2126,0.7152,0.0722));
        if (nature_finish == 2) {
            float horn = smoothstep(0.035,0.18,paint.r-max(paint.g,paint.b));
            vec3 warm = luma * vec3(1.15,0.99,0.82);
            paint = mix(mix(paint,warm,0.42),paint,horn);
            paint *= 0.76 + 0.43*broad + 0.20*grain + 0.10*strokes;
        } else {
            float leaf = smoothstep(0.0,0.12,paint.g-paint.r);
            vec3 moss = mix(vec3(0.72,0.80,0.68),vec3(1.12,1.12,0.85), broad);
            vec3 bark = mix(vec3(0.74,0.68,0.60),vec3(1.18,1.07,0.91), grain);
            paint *= mix(bark,moss,leaf) * (0.85+0.24*strokes+0.10*grain);
        }
        float sun = dot(normalize(toon_normal),normalize(key_dir));
        vec3 shade = mix(vec3(0.67,0.72,0.77),vec3(0.91,0.92,0.88),smoothstep(-0.48,0.12,sun));
        ALBEDO = paint * mix(shade,vec3(1.10,1.06,0.94),smoothstep(0.06,0.80,sun));
    } else 	if (forest_finish) {
		vec3 p = forest_position;
		vec3 n = forest_normal;
		float leaf = smoothstep(0.0, 0.13, paint.g - paint.r);
		vec3 grain;
		if (forest_fur) {
			// Directional short strokes along the body, preserving red ore paint.
			grain = forest_sample(forest_bark_tex, p * vec3(3.7, 1.35, 4.4), n);
		} else if (forest_stone) {
			grain = forest_sample(forest_stone_tex, p * 1.25, n);
		} else {
			grain = mix(forest_sample(forest_bark_tex, p * vec3(1.1, 0.48, 1.1), n),
				forest_sample(forest_leaf_tex, p * 1.65, n), leaf);
		}
		float brush = dot(grain, vec3(0.22, 0.68, 0.10));
		float mottling = sin(p.x * 4.3 + p.z * 3.8 + sin(p.y * 4.1)) * sin(p.y * 3.7 - p.z * 4.8);
		float highlight = smoothstep(-0.45, 0.85, dot(normalize(toon_normal), normalize(key_dir)));
		paint = mix(paint, paint * vec3(1.04, 0.98, 0.85), 0.28);
		paint *= clamp(0.78 + brush * 0.75 + mottling * 0.10, 0.65, 1.35);
		ALBEDO = paint * mix(vec3(0.63, 0.67, 0.72), vec3(1.10, 1.06, 0.93), highlight);
	} else 
if (slope_stone) {
		vec3 p = slope_local;
		vec3 n = abs(normalize(slope_normal));
		vec3 weights = pow(n, vec3(4.0));
		weights /= max(dot(weights, vec3(1.0)), .001);
		vec3 grain = texture(slope_stone_grain, p.zy * vec2(1.37, .89)).rgb * weights.x
			+ texture(slope_stone_grain, p.xz * 1.1).rgb * weights.y
			+ texture(slope_stone_grain, p.xy * vec2(1.37, .89)).rgb * weights.z;
		float brush = texture(slope_brush, vec2(p.x + p.z * .68, p.y - p.z * .52) * 2.2).g;
		float moss = smoothstep(.18, .49, .16 * n.y + .45 * brush + .22 * (1.0 - smoothstep(.04, .45, p.y)));
		float light = smoothstep(-.80, .88, dot(normalize(toon_normal), normalize(key_dir)));
		float relief = dot(grain, vec3(.24,.68,.08));
		float seams = sin((p.y + .23 * p.x - .12 * p.z + brush * .11) * 19.0);
		float fracture = smoothstep(.54, .92, seams) * smoothstep(.16, .44, 1.0 - relief);
		vec3 slate = mix(vec3(.12,.17,.18), vec3(.48,.47,.41), smoothstep(.25,.72,relief));
		slate *= 1.0 - fracture * .22;
		vec3 pigment = mix(slate, vec3(.17,.24,.09) * (.72 + brush * .88), moss * .83);
		ALBEDO = pigment * mix(.58, 1.24, light) * mix(.76, 1.06, smoothstep(-.04, .22, p.y));
	} else if (slope_paint) {
		vec3 p = slope_local;
		float brush = texture(slope_brush, vec2(p.x + p.z * .72, p.y - p.z * .39) * vec2(.86, .45)).r;
		float fleck = sin(p.y * 12.0 + sin(p.x * 5.3 + p.z * 3.6) * 1.4);
		float light = smoothstep(-.73, .89, dot(normalize(toon_normal), normalize(key_dir)));
		vec3 shade = mix(vec3(.73,.77,.79), vec3(1.14,1.08,.94), light);
		float canopy = smoothstep(.02,.18,paint.g - paint.r);
		float wash = smoothstep(.06, 1.48, p.y + brush * .37);
		vec2 grain_uv = vec2(p.x * .71 + p.z * .53, p.y * .94 - p.z * .37);
		float dapples = texture(slope_brush, grain_uv * 2.35).r;
		float ridges = smoothstep(.25, .63, brush * .62 + dapples * .38 + fleck * .12);
		float pigment = mix(0.69, 1.20, ridges);
		float leaf_scale = dot(paint, vec3(.21,.72,.07));
		paint = mix(paint, leaf_scale * mix(vec3(.60,.86,.73), vec3(.94,1.04,.64), ridges), canopy * .64);
		paint = mix(paint * vec3(.84,.96,1.04), paint * vec3(1.13,1.06,.78), ridges * .70);
		paint *= mix(vec3(.83,.88,.95), vec3(1.08,1.12,.91), wash * canopy);
		ALBEDO = paint * shade * pigment;
	} else if (soft_face_tone) {
		float fill = smoothstep(-0.60, 0.76, dot(normalize(toon_normal), normalize(key_dir)));
		ALBEDO = paint * mix(vec3(0.84, 0.81, 0.80), key_tone, fill);
	} else if (model_palette) {
		float sun = dot(normalize(toon_normal), normalize(key_dir));
		if (use_albedo_texture) {
			// Soften occlusion on painted figures to retain facial detail at field scale.
			vec3 shadow = mix(paint, navy_shadow.rgb, 0.17) * 0.91;
			vec3 middle = mix(paint, navy_shadow.rgb, 0.07) * 0.98;
			vec3 base = mix(shadow, middle, smoothstep(shadow_edge - 0.08, shadow_edge + 0.08, sun));
			ALBEDO = mix(base, paint, smoothstep(key_edge - 0.08, key_edge + 0.08, sun));
		} else {
			vec3 shadow = mix(paint, navy_shadow.rgb, 0.36) * 0.84;
			vec3 middle = mix(paint, navy_shadow.rgb, 0.13) * 0.96;
			ALBEDO = sun > key_edge ? paint : (sun > shadow_edge ? middle : shadow);
		}
	} else {
		ALBEDO = paint * toon_tone();
	}
	float hit_rim = 1.0 - clamp(dot(normalize(toon_normal), normalize(INV_VIEW_MATRIX[2].xyz)), 0.0, 1.0);
	if (crowd_anim) {
		ALBEDO = mix(ALBEDO, flash_color.rgb, (0.09 + 0.11 * hit_rim * hit_rim) * clamp(flash, 0.0, 1.0));
	}
	if (glow_color.a > 0.0) {
		// Ortho camera: its back axis is the view direction for every pixel.
		float rim = 1.0 - clamp(dot(normalize(toon_normal), normalize(INV_VIEW_MATRIX[2].xyz)), 0.0, 1.0);
		ALBEDO = mix(ALBEDO, glow_color.rgb, glow_color.a * (0.22 + 0.78 * rim * rim));
	}
	if (hero_hit_flash > 0.0) {
		vec3 warm_paint = ALBEDO * vec3(1.36, 0.86, 0.88);
		ALBEDO = mix(ALBEDO, warm_paint, hero_hit_flash);
		ALBEDO = mix(ALBEDO, vec3(1.0, 0.71, 0.68), (0.04 + 0.16 * hit_rim * hit_rim) * hero_hit_flash);
	}
	ALBEDO = actor_night_paint(ALBEDO, SCREEN_UV);
}
