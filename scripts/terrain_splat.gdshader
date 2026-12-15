shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Static texture() call sites: 9. Runtime worst case: 12 reads/pixel (limit 12).
// Build #43 fixes applied here:
// - Slope-adaptive triplanar: the top projection is suppressed smoothly as the
//   ground steepens, so side projections take over before stretching starts;
//   the blend is continuous (no hard if/else switch -> no zigzag contours).
// - Two-scale detail noise + low-frequency procedural value noise break the
//   flat uniform middle zone (owner defect 3).
// - Per-material color grade: desaturation plus tint corrections so the olive
//   Grass001 albedo reads green, Ground048 reads warm brown and Rock063 reads
//   neutral gray (owner defect 1: lemon-yellow peaks, measured RGB 197,201,105).
uniform sampler2D grass_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Seamless 256 FBM noise texture generated at runtime by terrain_world.gd.
uniform sampler2D detail_noise : filter_linear_mipmap_anisotropic, repeat_enable;
// One repeat covers ~2.5 m of world space.
uniform float texture_scale = 0.4;
varying vec3 world_pos;
varying vec3 world_nrm;
void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
float vnoise(vec2 p) {
    // Cheap value noise (ALU only, no texture reads) for the low-frequency
    // macro variation that breaks large-scale uniformity.
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5453);
    float b = fract(sin(dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7))) * 43758.5453);
    float c = fract(sin(dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
    float d = fract(sin(dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
vec3 grade(vec3 color, float saturation, vec3 tint) {
    // Luma-preserving desaturation plus per-material hue correction.
    float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
    return clamp(mix(vec3(luma), color, saturation) * tint, vec3(0.0), vec3(1.0));
}
vec4 tri_sample(sampler2D tex, vec3 p, vec3 n, float scale) {
    // Slope-adaptive axis selection: on steep ground the top projection weight
    // is scaled down smoothly (smoothstep) so side projections dominate before
    // the xz projection starts stretching; continuous blend avoids seams.
    vec3 a = abs(n);
    float steep = smoothstep(0.12, 0.42, 1.0 - a.y);
    vec3 blend = pow(vec3(a.x, a.y * mix(1.0, 0.5, steep), a.z), vec3(5.0));
    blend /= max(blend.x + blend.y + blend.z, 0.0001);
    return texture(tex, p.zy * scale) * blend.x
         + texture(tex, p.xz * scale) * blend.y
         + texture(tex, p.xy * scale) * blend.z;
}
void fragment() {
    vec3 n = normalize(world_nrm);
    float slope = 1.0 - clamp(n.y, 0.0, 1.0);
    // Weight bands recalibrated for the 13 m amplitude terrain (builds #49:
    // the old 0.08-0.22 slope gate turned almost the whole world gray rock).
    // Rock keeps the peaks (>6.5 m) and the steep faces; soil owns the deep
    // basins plus scattered patches; grass takes the gentle middle belt.
    float highland = smoothstep(3.5, 6.5, world_pos.y);
    float lowland = 1.0 - smoothstep(-6.0, -2.5, world_pos.y);
    // Soil patches: denser frequency so patch cores (soil weight ~0.88 after
    // normalization -> r > g, the tierra signature) reliably fall inside the
    // camera frame; build #50 had tierra 0.0% because patches never dominated.
    float patch = 0.5 + 0.5 * sin(world_pos.x * 0.14 + sin(world_pos.z * 0.21) * 1.9)
                      * sin(world_pos.z * 0.115 + sin(world_pos.x * 0.17) * 1.6);
    float rock_w = clamp(smoothstep(0.22, 0.42, slope) * 0.95 + highland * 0.95, 0.0, 0.96);
    float soil_w = (1.0 - smoothstep(0.32, 0.55, slope)) * clamp(mix(0.12, 0.88, patch) + lowland * 0.5, 0.0, 0.88);
    float grass_w = max(0.0, 1.0 - rock_w - soil_w);
    vec3 weights = vec3(grass_w, soil_w, rock_w);
    weights /= max(weights.x + weights.y + weights.z, 0.0001);
    vec2 uv = world_pos.xz * texture_scale;
    vec3 grass = grade(texture(grass_color, uv).rgb, 0.80, vec3(0.88, 1.06, 0.80));
    vec3 soil = grade(texture(soil_color, uv).rgb, 0.78, vec3(1.04, 0.96, 0.84));
    vec4 rock_col = tri_sample(rock_color, world_pos, n, texture_scale);
    vec4 rock_orm_sample = tri_sample(rock_orm, world_pos, n, texture_scale);
    rock_col.rgb = grade(rock_col.rgb, 0.45, vec3(0.97, 0.99, 1.02));
    // Two-scale detail (one sampler, two reads): ~0.5 m grain over the ~2.5 m
    // base repeat, plus a half-meter layer, plus the ALU macro noise.
    float d1 = texture(detail_noise, world_pos.xz * 1.9).r;
    float d2 = texture(detail_noise, world_pos.xz * 8.5).r;
    float macro = vnoise(world_pos.xz * 0.021) * 0.65 + vnoise(world_pos.xz * 0.063) * 0.35;
    float detail = 0.80 + 0.30 * (d1 - 0.5) + 0.16 * (d2 - 0.5) + 0.22 * (macro - 0.5);
    ALBEDO = (grass * weights.x + soil * weights.y + rock_col.rgb * weights.z) * detail;
    vec4 grass_orm_sample = texture(grass_orm, uv);
    vec4 soil_orm_sample = texture(soil_orm, uv);
    vec4 orm = grass_orm_sample * weights.x + soil_orm_sample * weights.y + rock_orm_sample * weights.z;
    ROUGHNESS = orm.r;
    AO = orm.g;
    SPECULAR = 0.2;
}
