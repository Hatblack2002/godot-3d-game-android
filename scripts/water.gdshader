shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;
// ORDEN 0.7 punto 3 - DIAGNOSTICO del agua blanca del build 107 (en 2 líneas):
//  1) La espuma no estaba limitada a la orilla: la columna de agua (column)
//     era < 2.6 m en TODO el lago interior y en todo el estante costero, y
//     shore_foam*0.5 SUMADO al ruido saturaba el smoothstep -> espuma ~ 1 en
//     toda esa zona, pintando blanco opaco (foam_color, alfa 1) la masa de agua.
//  2) El fresnel mezclaba al 75% con el gris CLARO del horizonte
//     (sky_reflect 0.64,0.72,0.80) en todos los ángulos rasantes -> el
//     horizonte del océano también se volvía blanco.
// CORRECCION: espuma SOLO en banda de orilla < 0.9 m sin sesgo; colores
// azul-verdosos que oscurecen con la profundidad; alfa semitransparente en
// orillas; fresnel moderado (35%) hacia un gris azul más OSCURO; normales
// animadas (oleaje sin cambios); specular bajo para no quemar el brillo.

uniform vec3 deep_color : source_color = vec3(0.006, 0.055, 0.095);
uniform vec3 shallow_color : source_color = vec3(0.07, 0.29, 0.33);
uniform vec3 foam_color : source_color = vec3(0.90, 0.95, 0.97);
uniform vec3 sky_reflect : source_color = vec3(0.28, 0.42, 0.55);
uniform sampler2D foam_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float wave_height = 0.16;
uniform float wave_speed = 1.15;
uniform float foam_depth = 0.9;
uniform float uv_foam_scale = 0.11;

void vertex() {
    vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    float t = TIME * wave_speed;
    // Onda 1 (grande, lenta) + onda 2 (pequeña, rápida, diagonal).
    float w1 = sin(wp.x * 0.14 + t * 1.9) * 0.65 + sin(wp.z * 0.11 + t * 1.4) * 0.35;
    float w2 = sin((wp.x + wp.z) * 0.33 + t * 2.6) * 0.35;
    VERTEX.y += (w1 + w2) * wave_height;
    // Derivadas analíticas -> normal de la superficie ondulada.
    float dx = (cos(wp.x * 0.14 + t * 1.9) * 0.65 * 0.14
            + cos((wp.x + wp.z) * 0.33 + t * 2.6) * 0.35 * 0.33) * wave_height;
    float dz = (cos(wp.z * 0.11 + t * 1.4) * 0.35 * 0.11
            + cos((wp.x + wp.z) * 0.33 + t * 2.6) * 0.35 * 0.33) * wave_height;
    NORMAL = normalize(vec3(-dx, 1.0, -dz));
}

void fragment() {
    // Profundidad de la escena bajo la superficie (espacio de vista).
    float depth_raw = texture(depth_tex, SCREEN_UV).r;
    vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
    vec4 view_scene = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
    view_scene.xyz /= view_scene.w;
    float surface_depth = -VERTEX.z;
    float water_column = max(view_scene.z * -1.0 - surface_depth, 0.0);
    float column = min(water_column, 30.0);

    // ORDEN 0.7 punto 3: azul-verdoso que OSCURECE con la profundidad.
    vec3 water = mix(shallow_color, deep_color, smoothstep(0.5, 9.0, column));

    // Fresnel MODERADO (35% máximo) hacia un gris azul oscuro: el reflejo del
    // cielo ya no lava el color del agua.
    float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 5.0);
    water = mix(water, sky_reflect, fresnel * 0.35);

    // Espuma FINA SOLO EN LA ORILLA: banda < foam_depth (0.9 m) SIN sesgo:
    // el ruido real CC0 rompe el borde; una cresta animada fina la acompaña.
    float shore_band = 1.0 - smoothstep(0.0, foam_depth, column);
    float grain = texture(foam_noise, UV * uv_foam_scale + vec2(TIME * 0.02, TIME * 0.013)).r;
    float crest = smoothstep(0.80, 0.95, sin(column * 3.4 - TIME * 1.9) * 0.5 + 0.5)
            * smoothstep(0.3, 0.75, column) * 0.6;
    float foam = clamp(shore_band * smoothstep(0.45, 0.85, grain) + crest * shore_band, 0.0, 0.85);

    ALBEDO = mix(water, foam_color, foam);
    ROUGHNESS = mix(0.10, 0.55, foam);
    SPECULAR = 0.25;
    // Semitransparente en las orillas (0.55), opaco en profundidad (0.94).
    ALPHA = mix(0.55, 0.94, smoothstep(0.3, 4.0, column));
    ALPHA = max(ALPHA, foam);
}
