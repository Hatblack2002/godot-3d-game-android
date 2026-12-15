shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D grass_color : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_normal : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_ao : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_color : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_normal : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_ao : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_color : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_ao : hint_default_white, filter_linear_mipmap, repeat_enable;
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
    vec2 uv_x = p.zy * scale;
    vec2 uv_y = p.xz * scale;
    vec2 uv_z = p.xy * scale;
    return texture(tex, uv_x) * blend.x + texture(tex, uv_y) * blend.y + texture(tex, uv_z) * blend.z;
}

void fragment() {
    vec3 n = normalize(world_nrm);
    float slope = 1.0 - clamp(n.y, 0.0, 1.0);
    float highland = smoothstep(1.5, 6.0, world_pos.y);
    float rock_w = smoothstep(0.28, 0.72, slope) * 0.82 + highland * 0.55;
    float soil_w = (1.0 - smoothstep(0.18, 0.58, slope)) * (0.24 + highland * 0.32);
    float grass_w = max(0.0, 1.0 - rock_w - soil_w);
    vec3 weights = vec3(grass_w, soil_w, rock_w);
    weights /= max(weights.x + weights.y + weights.z, 0.0001);

    // Two triplanar frequencies add macro variation without introducing generated textures.
    float macro_scale = texture_scale * 0.63;
    vec3 grass = mix(tri_sample(grass_color, world_pos, n, texture_scale).rgb,
                     tri_sample(grass_color, world_pos, n, macro_scale).rgb, 0.22);
    vec3 soil = mix(tri_sample(soil_color, world_pos, n, texture_scale).rgb,
                    tri_sample(soil_color, world_pos, n, macro_scale).rgb, 0.22);
    vec3 rock = mix(tri_sample(rock_color, world_pos, n, texture_scale).rgb,
                    tri_sample(rock_color, world_pos, n, macro_scale).rgb, 0.22);
    ALBEDO = grass * weights.x + soil * weights.y + rock * weights.z;

    float gr = tri_sample(grass_roughness, world_pos, n, texture_scale).r;
    float sr = tri_sample(soil_roughness, world_pos, n, texture_scale).r;
    float rr = tri_sample(rock_roughness, world_pos, n, texture_scale).r;
    ROUGHNESS = gr * weights.x + sr * weights.y + rr * weights.z;
    float ga = tri_sample(grass_ao, world_pos, n, texture_scale).r;
    float sa = tri_sample(soil_ao, world_pos, n, texture_scale).r;
    float ra = tri_sample(rock_ao, world_pos, n, texture_scale).r;
    AO = ga * weights.x + sa * weights.y + ra * weights.z;
    vec3 gn = tri_sample(grass_normal, world_pos, n, texture_scale).rgb * 2.0 - 1.0;
    vec3 sn = tri_sample(soil_normal, world_pos, n, texture_scale).rgb * 2.0 - 1.0;
    vec3 rn = tri_sample(rock_normal, world_pos, n, texture_scale).rgb * 2.0 - 1.0;
    vec3 detail = normalize(gn * weights.x + sn * weights.y + rn * weights.z);
    NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + detail * 0.18), 0.0)).xyz);
}
