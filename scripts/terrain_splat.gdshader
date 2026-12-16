shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Presupuesto de lecturas de textura por píxel (orden técnica, punto 5;
// límite 12): hierba color+ORM: 2 · tierra color+ORM: 2 · roca color
// triplanar: 3 · roca ORM planar: 1 · detalle a dos escalas: 2 ·
// macro a dos frecuencias (mismo sampler): 2  =  12 (<= 12)
// Mezcla fotográfica sin "parches planos": pesos con ruido real de baja
// frecuencia (macro_noise) y detalle a dos escalas (detail_tex), más núcleos
// deterministas exclusivos: cumbres -> roca, valles/anillos -> tierra,
// praderas -> hierba. El ruido rompe bordes, no crea manchas planas.
uniform sampler2D grass_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Texturas reales CC0 descargadas de ambientCG (NO NoiseTexture2D): DetailTex =
// Ground037 (grano fino, dos escalas) y MacroNoise = Ground014 (baja frecuencia).
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;
// Un repetido cubre ~2.5 m; rock_scale idéntica en los 3 ejes del triplanar.
uniform float texture_scale = 0.4;
uniform float rock_scale = 0.4;
// Rango de alturas real del terreno (lo fija terrain_world.gd con las mismas
// alturas que la malla y la colisión).
uniform float min_h = -15.0;
uniform float max_h = 15.0;
// Orden 0.4 punto 3: costa y playa. La banda de arena usa la MISMA textura de
// tierra con tinte de arena (0 lecturas nuevas: presupuesto sigue en 12).
uniform float sea_level = 0.0;
varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 grade_mat(vec3 c, float sat, vec3 tint, float gain) {
    // Corrección de color obligatoria: desatura en luma, tiñe y limita el brillo
    // a 0.85 para que ni el sol ni la exposición puedan producir amarillo neón.
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = mix(vec3(l), c, sat);
    return clamp(c * tint * gain, 0.0, 0.85);
}

void fragment() {
    vec3 n = normalize(world_nrm);
    float slope = clamp(1.0 - n.y, 0.0, 1.0);
    float alt = clamp((world_pos.y - min_h) / max(max_h - min_h, 0.001), 0.0, 1.0);
    // Ruido real CC0 (2 escalas de detalle + macro de baja frecuencia).
    // Orden 0.3.2 (punto 4): frecuencia de mezcla MÁS FINA para que las
    // manchas verde/marrón no parezcan pintura (macro 0.0025 -> 0.010 y
    // núcleos de tierra a ~10 m en vez de ~30 m).
    float macro = texture(macro_noise, world_pos.xz * 0.010).r;
    float macro2 = texture(macro_noise, world_pos.xz * 0.031).r;
    float detail1 = texture(detail_tex, world_pos.xz * 0.08).r;
    float detail2 = texture(detail_tex, world_pos.xz * 0.35).r;

    // Anillo de media ladera (tierra entre el prado y la pared de roca) y
    // praderas (núcleo de hierba en cotas medias con pendiente baja).
    float ring = smoothstep(0.06, 0.10, slope) * (1.0 - smoothstep(0.20, 0.30, slope));
    float meadow = smoothstep(0.30, 0.45, alt)
            * (1.0 - smoothstep(0.55, 0.75, alt))
            * (1.0 - smoothstep(0.10, 0.18, slope));
    // Núcleos de tierra deterministas cada ~10 m (orden 0.3.2: manchas más
    // finas): la tierra domina >= 0.8 en anillos/valles; el ruido macro y el
    // detalle rompen sus bordes para que no sean manchas planas de color.
    float patch = 0.5 + 0.5 * sin(world_pos.x * 0.62 + sin(world_pos.z * 0.85) * 1.9)
                        * sin(world_pos.z * 0.53 + sin(world_pos.x * 0.71) * 1.6);
    float soil_core = smoothstep(0.45, 0.68, patch);

    // Pesos base con ruido macro a dos escalas (orden 0.3.2: mezcla más fina
    // sin grano de pintura).
    float macro_mix = macro * 0.62 + macro2 * 0.38;
    float rock_w = smoothstep(0.30, 0.58, slope + (alt - 0.55) * 0.55 + (macro_mix - 0.5) * 0.24);
    rock_w = max(rock_w, smoothstep(0.70, 0.88, alt));            // núcleo roca: cumbres altas
    float soil_w = smoothstep(0.42, 0.72, macro_mix * 0.80 + (1.0 - alt) * 0.45 - slope * 0.8);
    soil_w *= (1.0 - meadow * 0.9);                               // praderas quedan en hierba
    soil_w = max(soil_w, smoothstep(0.78, 0.92, 1.0 - alt));      // núcleo tierra: valles
    soil_w = max(soil_w, ring * 0.85);                            // núcleo tierra: anillos
    soil_w = max(soil_w, soil_core * (1.0 - smoothstep(0.20, 0.32, slope)) * 0.94);
    soil_w *= (1.0 - rock_w);
    float grass_w = 1.0 - rock_w - soil_w;
    // Núcleo hierba: praderas, pero FUERA de los núcleos de tierra
    // (exclusividad: en cada zona concreta domina un material >= 0.8).
    grass_w = max(grass_w, meadow * (1.0 - soil_core) * 0.94);
    vec3 weights = vec3(grass_w, soil_w, rock_w);
    weights /= max(weights.x + weights.y + weights.z, 0.0001);

    // Playa (orden 0.4 punto 3): banda entre el nivel del mar y ~2.5 m; el
    // suelo bajo el agua pasa a arena mojada (tierra con tinte humedo).
    float beach = (1.0 - smoothstep(1.0, 2.6, world_pos.y))
            * smoothstep(sea_level - 0.4, sea_level + 0.6, world_pos.y);
    float underwater = 1.0 - smoothstep(sea_level - 0.8, sea_level + 0.3, world_pos.y);
    weights.y = max(weights.y, max(beach * 0.92, underwater * 0.85));
    weights.x *= (1.0 - max(beach, underwater));
    weights /= max(weights.x + weights.y + weights.z, 0.0001);

    // Hierba/tierra solo en pendientes bajas (los pesos ya las restringen);
    // proyección plana, sin estiramiento lateral.
    vec2 uv = world_pos.xz * texture_scale;
    vec3 grass = grade_mat(texture(grass_color, uv).rgb, 0.65, vec3(0.72, 0.95, 0.55), 0.95);
    vec3 soil = grade_mat(texture(soil_color, uv).rgb, 0.50,
            mix(vec3(1.00, 0.93, 0.82), vec3(1.04, 0.92, 0.68), beach), 0.95);

    // Triplanar de roca normalizado y sin zigzag: pesos bw=pow(|n|,4) con la
    // MISMA rock_scale en los 3 ejes; la proyección superior se suprime de
    // forma continua cuando la pared es vertical (abs(n.y) < 0.35).
    vec3 bw = pow(abs(n), vec3(4.0));
    bw.y *= smoothstep(0.10, 0.35, abs(n.y));
    bw /= max(bw.x + bw.y + bw.z, 0.0001);
    vec3 rock_col = texture(rock_color, world_pos.zy * rock_scale).rgb * bw.x
                  + texture(rock_color, world_pos.xz * rock_scale).rgb * bw.y
                  + texture(rock_color, world_pos.xy * rock_scale).rgb * bw.z;
    vec3 rock = grade_mat(rock_col, 0.20, vec3(0.93, 0.95, 0.98), 0.90); // gris desaturada real

    // ORM por material (R=roughness, G=AO según la convención del PLAN).
    vec3 orm = texture(grass_orm, uv).rgb * weights.x
             + texture(soil_orm, uv).rgb * weights.y
             + texture(rock_orm, world_pos.xz * rock_scale).rgb * weights.z; // ORM roca planar

    // Detalle a dos escalas: rompe la uniformidad de la zona media sin grano.
    float detail = 0.86 + 0.22 * (detail1 - 0.5) + 0.14 * (detail2 - 0.5);
    ALBEDO = (grass * weights.x + soil * weights.y + rock * weights.z) * detail;
    ROUGHNESS = orm.r;
    AO = orm.g;
    SPECULAR = 0.2;
}
