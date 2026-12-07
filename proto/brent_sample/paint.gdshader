shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D painted_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform bool workshop = false;
varying vec3 world_pos;

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    float id = floor(UV2.x);
    vec2 cell = vec2(mod(id, 4.0), floor(id / 4.0));
    // A finer slate grain breaks up the oversized original roof blocks without moving a vertex.
    vec2 scale = id == 2.0 ? vec2(1.45, 1.45) : vec2(1.0);
    vec2 point = (cell * 256.0 + vec2(4.0) + fract(UV * scale) * 248.0) / 1024.0;
    vec3 paint = texture(painted_atlas, point).rgb * clamp(UV2.y, 0.55, 1.2);
    // Broad, low-contrast weathering avoids a uniformly repeated stone/plaster tile.
    float mottling = 0.5 + 0.5 * sin(world_pos.x * 1.8 + world_pos.y * 2.5)
        * cos(world_pos.z * 2.0 - world_pos.y * 1.6);
    float masonry = 1.0 - step(2.0, id);
    paint *= 0.94 + 0.12 * mottling;
    float damp = (1.0 - smoothstep(0.04, 0.7, world_pos.y)) * masonry;
    paint *= mix(vec3(1.0), vec3(0.69, 0.74, 0.65), damp);
    // Soot is confined to the upper stone of the workshop, not the shared home or props.
    if (workshop && id == 0.0) {
        float soot = smoothstep(1.8, 4.4, world_pos.y) * (0.45 + 0.55 * mottling);
        paint *= mix(vec3(1.0), vec3(0.55, 0.56, 0.52), soot);
    }
    ALBEDO = paint;
    ROUGHNESS = 0.94;
    SPECULAR = 0.16;
}
