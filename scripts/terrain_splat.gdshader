shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Presupuesto de lecturas de textura por píxel (límite 12):
// hierba color+ORM: 2 · tierra color+ORM: 2 · arena color+ORM: 2 ·
// roca color triplanar: 3 · roca ORM planar: 1 · detalle: 1 · macro: 1 = 12.
// Arena real CC0 (Ground080) en costa y orillas de agua (sin barro marrón);
// praderas verdes limpias con claros de tierra orgánicos y cumbres de roca.
uniform sampler2D grass_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;

uniform float texture_scale = 0.4;
uniform float rock_scale = 0.4;
uniform float min_h = -15.0;
uniform float max_h = 15.0;
uniform float sea_level = 0.0;
varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 grade_mat(vec3 c, float sat, vec3 tint, float gain) {
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = mix(vec3(l), c, sat);
    return clamp(c * tint * gain, 0.0, 0.85);
}

void fragment() {
    vec3 n = normalize(world_nrm);
    float slope = clamp(1.0 - n.y, 0.0, 1.0);
    float alt = clamp((world_pos.y - min_h) / max(max_h - min_h, 0.001), 0.0, 1.0);

    // 2 lecturas de ruido real CC0 (macro baja frecuencia + detalle medio).
    float macro = texture(macro_noise, world_pos.xz * 0.014).r;
    float detail_raw = texture(detail_tex, world_pos.xz * 0.14).r;

    // Banda costera y orillas de agua -> ARENA real (Ground080), nunca barro.
    // Borde orgánico modulado por macro para que la transición arena->pasto sea natural.
    float sand_top = sea_level + 2.35 + (macro - 0.5) * 1.15;
    float shore_mask = 1.0 - smoothstep(sea_level + 0.85, sand_top, world_pos.y);
    float cliff_suppress = 1.0 - smoothstep(0.26, 0.46, slope);
    float sand_w = clamp(shore_mask * cliff_suppress, 0.0, 1.0);
    float wetness = 1.0 - smoothstep(sea_level - 0.35, sea_level + 0.55, world_pos.y);

    // Roca en pendientes y cumbres altas (incluye acantilados costeros).
    float rock_w = smoothstep(0.28, 0.54, slope + (alt - 0.56) * 0.50 + (macro - 0.5) * 0.20);
    rock_w = max(rock_w, smoothstep(0.70, 0.88, alt));
    rock_w *= (1.0 - sand_w * 0.85);

    // Anillos de media ladera y claros orgánicos de tierra (warpeados por macro
    // + rotos por detalle real, sin franjas sinusoidales repetitivas).
    float ring = smoothstep(0.08, 0.14, slope) * (1.0 - smoothstep(0.22, 0.32, slope));
    float meadow = smoothstep(0.30, 0.46, alt)
            * (1.0 - smoothstep(0.58, 0.78, alt))
            * (1.0 - smoothstep(0.10, 0.18, slope));
    float organic_patch = clamp(
            macro * 0.56
            + detail_raw * 0.24
            + (0.5 + 0.25 * sin(world_pos.x * 0.13 + macro * 5.2)
                   + 0.25 * cos(world_pos.z * 0.11 - macro * 4.6)) * 0.20,
            0.0, 1.0);
    // Build #131 reached only 1.9% soil: macro-only weighting still leaves
    // most gentle meadow pixels green. Use the existing warped organic field
    // as the primary clearing mask and soften meadow suppression. No extra reads.
    float soil_core = smoothstep(0.34, 0.56, organic_patch);
    float soil_w = smoothstep(0.38, 0.64, macro) * 0.72;
    soil_w = max(soil_w, smoothstep(0.32, 0.52, organic_patch) * 0.58);
    soil_w = max(soil_w, soil_core * 0.62);
    soil_w *= (1.0 - meadow * 0.24);
    soil_w = max(soil_w, ring * 0.90);
    soil_w = max(soil_w, soil_core * (1.0 - smoothstep(0.20, 0.32, slope)) * 0.86);
    soil_w *= (1.0 - rock_w) * (1.0 - sand_w);

    float grass_w = max(1.0 - sand_w - soil_w - rock_w, 0.0);
    grass_w = max(grass_w, meadow * (1.0 - soil_core) * (1.0 - sand_w) * (1.0 - rock_w) * 0.94);

    float w_sum = max(grass_w + soil_w + sand_w + rock_w, 0.0001);
    grass_w /= w_sum;
    soil_w /= w_sum;
    sand_w /= w_sum;
    rock_w /= w_sum;

    // Muestreo de materiales (10 lecturas restantes -> total exacto 12).
    vec2 uv = world_pos.xz * texture_scale;
    vec3 grass = grade_mat(texture(grass_color, uv).rgb, 0.72, vec3(0.74, 0.98, 0.56), 0.98);
    vec3 soil = grade_mat(texture(soil_color, uv).rgb, 0.52, vec3(1.02, 0.90, 0.76), 0.96);

    // Arena: seca cálida y dorada arriba, más oscura y húmeda junto al agua.
    vec3 sand_tex = texture(sand_color, world_pos.xz * (texture_scale * 0.9)).rgb;
    vec3 sand_dry = grade_mat(sand_tex, 0.78, vec3(1.08, 0.99, 0.85), 1.02);
    vec3 sand_wet = grade_mat(sand_tex, 0.70, vec3(0.78, 0.71, 0.58), 0.86);
    vec3 sand = mix(sand_dry, sand_wet, wetness);

    vec3 bw = pow(abs(n), vec3(4.0));
    bw.y *= smoothstep(0.10, 0.35, abs(n.y));
    bw /= max(bw.x + bw.y + bw.z, 0.0001);
    vec3 rock_col = texture(rock_color, world_pos.zy * rock_scale).rgb * bw.x
                  + texture(rock_color, world_pos.xz * rock_scale).rgb * bw.y
                  + texture(rock_color, world_pos.xy * rock_scale).rgb * bw.z;
    vec3 rock = grade_mat(rock_col, 0.20, vec3(0.93, 0.95, 0.98), 0.90);

    vec3 sand_orm_val = texture(sand_orm, world_pos.xz * (texture_scale * 0.9)).rgb;
    sand_orm_val.r = mix(sand_orm_val.r, 0.26, wetness * 0.75);

    vec3 orm = texture(grass_orm, uv).rgb * grass_w
             + texture(soil_orm, uv).rgb * soil_w
             + sand_orm_val * sand_w
             + texture(rock_orm, world_pos.xz * rock_scale).rgb * rock_w;

    float detail = 0.88 + 0.22 * (detail_raw - 0.5);
    ALBEDO = (grass * grass_w + soil * soil_w + sand * sand_w + rock * rock_w) * detail;
    ROUGHNESS = orm.r;
    AO = orm.g;
    SPECULAR = mix(0.20, 0.34, sand_w * wetness);
}
