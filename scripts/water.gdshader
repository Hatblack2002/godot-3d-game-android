shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;
// ORDEN TECNICA 0.4 punto 2: superficie de oceano con shader propio.
// - Oleaje: dos ondas senoidales desplazan vertices y producen la normal
//   analitica (codigo propio, sin texturas generadas).
// - Reflejo: fresnel hacia el color del horizonte + brillo especular del sol
//   (la iluminacion de Godot trabaja sobre la normal animada).
// - Espuma de orilla y profundidad: se leen del DEPTH BUFFER (hint_depth_
//   texture, soportado en Forward+/Mobile/Compatibility): la columna de agua
//   bajo cada pixel decide color (profundo/claro) y espuma en la orilla.
// - Textura real CC0 (Ground037 de ambientCG) rompe la espuma para que no sea
//   una banda plana.

uniform vec3 deep_color : source_color = vec3(0.015, 0.10, 0.16);
uniform vec3 shallow_color : source_color = vec3(0.10, 0.40, 0.42);
uniform vec3 foam_color : source_color = vec3(0.92, 0.97, 1.0);
uniform vec3 sky_reflect : source_color = vec3(0.64, 0.72, 0.80);
uniform sampler2D foam_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float wave_height = 0.16;
uniform float wave_speed = 1.15;
uniform float foam_depth = 2.6;
uniform float uv_foam_scale = 0.11;

void vertex() {
    vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    float t = TIME * wave_speed;
    // Onda 1 (grande, lenta) + onda 2 (pequena, rapida, diagonal).
    float w1 = sin(wp.x * 0.14 + t * 1.9) * 0.65 + sin(wp.z * 0.11 + t * 1.4) * 0.35;
    float w2 = sin((wp.x + wp.z) * 0.33 + t * 2.6) * 0.35;
    VERTEX.y += (w1 + w2) * wave_height;
    // Derivadas analiticas -> normal de la superficie ondulada.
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

    // Color por profundidad + fresnel hacia el cielo.
    vec3 water = mix(shallow_color, deep_color, smoothstep(0.6, 7.0, column));
    float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 4.0);
    water = mix(water, sky_reflect, fresnel * 0.75);

    // Espuma de orilla: poca columna de agua = playa. El ruido real CC0 rompe
    // el borde; una segunda banda de crestas anima la linea de espuma.
    float shore_foam = 1.0 - smoothstep(0.25, foam_depth, column);
    float grain = texture(foam_noise, UV * uv_foam_scale + vec2(TIME * 0.02, TIME * 0.013)).r;
    float crest = smoothstep(0.72, 0.9, sin(column * 2.6 - TIME * 1.7) * 0.5 + 0.5)
            * smoothstep(0.4, 1.2, column);
    float foam = clamp(max(shore_foam * smoothstep(0.35, 0.75, grain + shore_foam * 0.5), crest * 0.55), 0.0, 1.0);

    ALBEDO = mix(water, foam_color, foam * 0.9);
    ROUGHNESS = mix(0.08, 0.55, foam);
    SPECULAR = 0.55;
    ALPHA = mix(0.62, 0.94, smoothstep(0.2, 2.5, column));
    ALPHA = max(ALPHA, foam);
}
