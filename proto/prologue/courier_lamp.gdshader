shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D painted : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform float warning : hint_range(0.0, 1.0) = 0.0;
uniform float amber : hint_range(0.0, 1.0) = 0.0;
uniform float pad_pressure : hint_range(0.0, 1.0) = 0.0;
uniform vec4 sleeping_stone : source_color = vec4(0.28, 0.46, 0.42, 1.0);

void fragment() {
    vec3 ink = texture(painted, UV).rgb;
    float lamp = step(0.75, UV2.x);
    float glass = step(0.25, UV2.x) - lamp;
    float eyes = glass * smoothstep(0.26, 0.65, ink.r);
    float seam = (1.0 - lamp - glass) * smoothstep(0.035, 0.18, ink.g - ink.r)
        * smoothstep(0.12, 0.35, ink.g);
    vec3 cyan = vec3(0.12, 0.66, 0.60);
    vec3 signal_color = mix(mix(cyan, vec3(1.0, 0.57, 0.075), amber), vec3(0.87, 0.95, 1.0), warning);
    float facet = clamp(dot(ink, vec3(0.24, 0.62, 0.14)), 0.12, 0.95);
    vec3 dark_stone = sleeping_stone.rgb * (0.55 + 0.85 * facet);
    vec3 jewel = mix(dark_stone, mix(ink, signal_color * (0.34 + facet), max(amber, warning)), power);
    ALBEDO = mix(ink * (1.0 - (1.0 - power) * (0.89 * eyes + 0.69 * seam)), jewel, lamp);
    float hollow = smoothstep(0.51, 0.94, UV2.y) * pad_pressure;
    ALBEDO *= mix(vec3(1.0), vec3(0.48, 0.42, 0.41), hollow);
    EMISSION = power * (lamp * signal_color * (0.22 + 0.85 * warning) * (0.3 + facet)
        + eyes * vec3(0.49, 0.38, 0.31) + seam * cyan * 0.17);
    ROUGHNESS = mix(0.87, 0.38, lamp + glass);
    SPECULAR = 0.18;
}
