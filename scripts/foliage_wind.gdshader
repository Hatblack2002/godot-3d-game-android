shader_type spatial;
// Viento en follaje (orden técnica del propietario): desplazamiento por vértices
// SOLO en la copa (máscara por altura), tronco quieto. La superficie de copa usa
// ShaderMaterial con este shader; la de tronco conserva su material original.
//
// Nota de integración sobre el shader pedido: los follajes reales de Poly Haven
// usan alphaMode MASK/BLEND, así que se escribe ALPHA + ALPHA_SCISSOR_THRESHOLD
// (líneas marcadas como alfa). En Godot 4 alpha_scissor NO es un render_mode:
// el recorte alfa se activa al escribir ALPHA_SCISSOR_THRESHOLD; con texturas
// sin canal alfa (a=1) el resultado es opaco e idéntico al shader base. El resto
// del código es el de la orden literal.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// hint_default_white: los GLB de Quaternius NO traen mapa ORM; sin textura el
// default blanco da ROUGHNESS=1 y AO=1 (follaje mate, sin brillo de espejo).
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float uv_scale = 1.0;
uniform float tree_height = 3.0;
uniform float wind_strength = 0.10;
uniform float wind_speed = 1.8;
uniform float wind_frequency = 0.35;
uniform float alpha_threshold : hint_range(0.0, 1.0) = 0.5;
// Orden 0.4 punto 4: desvanecimiento a distancia para el PASTO (cruces de
// planos recortados). Con fade_distance = 0 el fade queda desactivado y el
// follaje de arboles/arbustos no cambia (los dos usan este mismo shader).
uniform float fade_distance = 0.0;
uniform float fade_start = 0.0;

void vertex() {
    float h = clamp(VERTEX.y / max(tree_height, 0.01), 0.0, 1.0);
    float mask = smoothstep(0.35, 0.90, h);
    vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    float phase = TIME * wind_speed + dot(wp.xz, vec2(0.17, 0.11)) * wind_frequency * 6.28318;
    float sway = sin(phase) + 0.35 * sin(phase * 2.3 + 0.7);
    VERTEX.x += sway * wind_strength * mask;
    VERTEX.z += cos(phase * 0.8) * wind_strength * 0.6 * mask;
    VERTEX.y -= abs(sway) * wind_strength * 0.15 * mask;
}

void fragment() {
    vec4 albedo_sample = texture(albedo_tex, UV * uv_scale);
    vec3 alb = albedo_sample.rgb;
    vec3 orm = texture(orm_tex, UV * uv_scale).rgb;
    // Alfa: recorta las tarjetas de hojas; con texturas sin canal alfa (a=1)
    // el resultado es opaco e idéntico al shader base.
    ALPHA = albedo_sample.a;
    // Fade por distancia (solo pasto): al superar fade_start el alfa cae y el
    // recorte alfa elimina las matas de forma progresiva.
    if (fade_distance > 0.0) {
        float dist = length(VERTEX);
        ALPHA *= 1.0 - smoothstep(fade_start, fade_distance, dist);
    }
    ALPHA_SCISSOR_THRESHOLD = alpha_threshold;
    ALBEDO = alb;
    ROUGHNESS = orm.r; // convención del PLAN: R=roughness, G=AO
    AO = orm.g;
    NORMAL_MAP = texture(normal_tex, UV * uv_scale).rgb;
    NORMAL_MAP_DEPTH = 1.0;
}
