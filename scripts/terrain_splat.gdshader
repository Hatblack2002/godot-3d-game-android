shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Static texture() call budget: 12 maximum. Runtime worst case: 10 reads/pixel.
uniform sampler2D grass_color : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_color : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_color : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_orm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_orm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_orm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float texture_scale = 1.7;
varying vec3 world_pos;
varying vec3 world_nrm;
void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
vec4 tri_sample(sampler2D tex, vec3 p, vec3 n, float scale) {
    vec3 blend = pow(abs(n), vec3(4.0));
    blend /= max(blend.x + blend.y + blend.z, 0.0001);
    return texture(tex, p.zy * scale) * blend.x
         + texture(tex, p.xz * scale) * blend.y
         + texture(tex, p.xy * scale) * blend.z;
}
void fragment() {
    vec3 n = normalize(world_nrm);
    float slope = 1.0 - clamp(n.y, 0.0, 1.0);
    float highland = smoothstep(1.5, 6.0, world_pos.y);
    float rock_w = clamp(smoothstep(0.28, 0.72, slope) * 0.82 + highland * 0.55, 0.0, 0.92);
    float soil_w = (1.0 - smoothstep(0.18, 0.58, slope)) * (0.24 + highland * 0.32);
    float grass_w = max(0.0, 1.0 - rock_w - soil_w);
    vec3 weights = vec3(grass_w, soil_w, rock_w);
    weights /= max(weights.x + weights.y + weights.z, 0.0001);
    vec2 uv = world_pos.xz * texture_scale;
    vec3 grass = texture(grass_color, uv).rgb;
    vec3 soil = texture(soil_color, uv).rgb;
    vec3 rock;
    vec4 rock_orm_sample;
    if (slope > 0.34) {
        rock = tri_sample(rock_color, world_pos, n, texture_scale).rgb;
        rock_orm_sample = tri_sample(rock_orm, world_pos, n, texture_scale);
    } else {
        rock = texture(rock_color, uv).rgb;
        rock_orm_sample = texture(rock_orm, uv);
    }
    ALBEDO = grass * weights.x + soil * weights.y + rock * weights.z;
    vec4 grass_orm_sample = texture(grass_orm, uv);
    vec4 soil_orm_sample = texture(soil_orm, uv);
    vec4 orm = grass_orm_sample * weights.x + soil_orm_sample * weights.y + rock_orm_sample * weights.z;
    ROUGHNESS = orm.r;
    AO = orm.g;
}
