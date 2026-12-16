#!/usr/bin/env python3
"""Valida mapas 1K, ORM empacado y el presupuesto real de lecturas de textura por píxel.

El presupuesto del shader (PLAN.md, Fase 2) es de 12 lecturas de textura por píxel
en el peor camino de ejecución. Contar solo las llamadas textuales `texture(` NO es
prueba suficiente: esta prueba resuelve también el coste de las funciones de
muestreo (cada llamada a tri_sample cuesta sus lecturas internas) y de las ramas
if/else que pueden ejecutarse, y falla si el peor caso real excede el límite.
"""
from pathlib import Path
import hashlib
import json
import re
import sys

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
READ_LIMIT = 12


def _strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.DOTALL)
    text = re.sub(r"//[^\n]*", " ", text)
    return text


def _block_bounds(text: str, open_index: int) -> tuple[int, int]:
    """Devuelve (inicio, fin_exclusivo) del bloque {} que abre en open_index."""
    depth = 0
    for i in range(open_index, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return open_index, i + 1
    raise ValueError("Bloque de llaves sin cerrar en el shader")


def _reader_functions(shader: str) -> dict[str, int]:
    """Funciones que contienen llamadas texture(): nombre -> lecturas internas."""
    readers: dict[str, int] = {}
    for match in re.finditer(
        r"\b(?:vec2|vec3|vec4|float)\s+(\w+)\s*\([^)]*\)\s*\{", shader
    ):
        name = match.group(1)
        if name == "fragment":
            continue
        _, end = _block_bounds(shader, match.end() - 1)
        body = shader[match.end() : end]
        reads = len(re.findall(r"\btexture\s*\(", body))
        if reads:
            readers[name] = reads
    return readers


def _segment_cost(segment: str, readers: dict[str, int]) -> int:
    cost = len(re.findall(r"\btexture\s*\(", segment))
    for name, internal in readers.items():
        cost += len(re.findall(r"\b" + re.escape(name) + r"\s*\(", segment)) * internal
    return cost


def _worst_case(body: str, readers: dict[str, int]) -> int:
    """Peor caso de lecturas del cuerpo: segmentos rectos + máximo de cada rama if/else."""
    total = 0
    i = 0
    while i < len(body):
        cond = re.search(r"\bif\s*\(", body[i:])
        if cond is None:
            total += _segment_cost(body[i:], readers)
            break
        if_start = i + cond.start()
        total += _segment_cost(body[i:if_start], readers)
        paren_open = i + cond.end() - 1
        depth = 0
        cond_close = None
        for j in range(paren_open, len(body)):
            if body[j] == "(":
                depth += 1
            elif body[j] == ")":
                depth -= 1
                if depth == 0:
                    cond_close = j
                    break
        if cond_close is None:
            raise ValueError("if sin paréntesis cerrado")
        brace_open = body.find("{", cond_close)
        _, brace_close = _block_bounds(body, brace_open)
        if_body = body[brace_open + 1 : brace_close - 1]
        rest = body[brace_close:]
        else_match = re.match(r"\s*else\s*\{", rest)
        else_body = ""
        after = brace_close
        if else_match:
            eb_open = brace_close + else_match.end() - 1
            _, eb_close = _block_bounds(body, eb_open)
            else_body = body[eb_open + 1 : eb_close - 1]
            after = eb_close
        total += max(_worst_case(if_body, readers), _worst_case(else_body, readers))
        i = after
    return total


def shader_texture_analysis(shader_text: str) -> dict:
    shader = _strip_comments(shader_text)
    samplers = re.findall(r"uniform\s+sampler2D\s+(\w+)", shader)
    readers = _reader_functions(shader)
    fragment_match = re.search(r"void\s+fragment\s*\(\s*\)\s*\{", shader)
    fragment_body = ""
    worst = 0
    if fragment_match:
        _, end = _block_bounds(shader, fragment_match.end() - 1)
        fragment_body = shader[fragment_match.end() : end]
        worst = _worst_case(fragment_body, readers)
    static = len(re.findall(r"\btexture\s*\(", shader))
    return {
        "static_calls": static,
        "worst_case": worst,
        "samplers": samplers,
        "reader_functions": readers,
        "fragment_found": bool(fragment_match),
    }


def main() -> None:
    errors = []
    shader_text = (ROOT / "scripts/terrain_splat.gdshader").read_text()
    terrain = (ROOT / "scripts/terrain_world.gd").read_text()

    analysis = shader_texture_analysis(shader_text)
    print(
        f"SHADER_STATIC_TEXTURE_CALLS={analysis['static_calls']} "
        f"SHADER_WORST_CASE_READS_PER_PIXEL={analysis['worst_case']} "
        f"SAMPLERS={len(analysis['samplers'])} LIMIT={READ_LIMIT}"
    )
    print(f"SHADER_SAMPLING_FUNCTIONS={analysis['reader_functions']}")
    if analysis["static_calls"] > READ_LIMIT:
        errors.append(f"Presupuesto estático excedido: {analysis['static_calls']} > {READ_LIMIT}")
    if analysis["worst_case"] > READ_LIMIT:
        errors.append(
            f"Presupuesto de peor caso excedido: {analysis['worst_case']} lecturas/píxel > {READ_LIMIT}"
        )
    if not analysis["fragment_found"]:
        errors.append("No se encontró void fragment() en el shader")
    if not analysis["samplers"]:
        errors.append("No se encontraron samplers declarados")

    # Guarda anti-colisión: una variable local del fragment con el mismo nombre
    # que un uniform produce "SHADER ERROR: Redefinition" en runtime (build #45).
    shader_no_comments = _strip_comments(shader_text)
    uniform_names = set(analysis["samplers"]) | set(
        re.findall(r"uniform\s+(?:float|int|vec2|vec3|vec4)\s+(\w+)", shader_no_comments)
    )
    fragment_body_nc = shader_no_comments[
        shader_no_comments.find("void fragment()") :
    ]
    local_names = set(re.findall(r"\b(?:vec2|vec3|vec4|float|int)\s+(\w+)\s*[=:]", fragment_body_nc))
    collisions = sorted(local_names & uniform_names)
    if collisions:
        errors.append(
            "Variables locales que redefinen uniforms (SHADER ERROR: Redefinition): "
            + ", ".join(collisions)
        )

    for token in (
        "grass_color",
        "soil_color",
        "rock_color",
        "grass_orm",
        "soil_orm",
        "rock_orm",
        "detail_tex",
        "macro_noise",
        "grade_mat(",
        "rock_scale",
        "smoothstep(0.70, 0.88, alt)",
        "smoothstep(0.78, 0.92, 1.0 - alt)",
        "smoothstep(0.30, 0.45, alt)",
        "smoothstep(0.45, 0.68, patch)",
    ):
        if token not in shader_text:
            errors.append(f"Shader sin el token requerido: {token}")
    if "render_mode cull_back" not in shader_text:
        errors.append("El culling de caras traseras no está restaurado")
    if "cull_disabled" in shader_text:
        errors.append("cull_disabled no está permitido como solución permanente")
    if re.search(r"NoiseTexture2D\.new\(\)|NoiseTexture\.new\(\)", terrain):
        errors.append("NoiseTexture2D prohibida: el ruido debe ser textura real CC0 descargada")

    # Orden técnica punto 4: niebla por profundidad exacta (FOG_MODE_DEPTH) y
    # cielo sin banda gris (ground_horizon == horizonte == niebla).
    if "fog_enabled = true" not in terrain:
        errors.append("La niebla no está activada")
    if "fog_mode = Environment.FOG_MODE_DEPTH" not in terrain:
        errors.append("fog_mode debe ser Environment.FOG_MODE_DEPTH")
    for prop, expected in (
        ("fog_depth_begin", 70.0),
        ("fog_depth_end", 380.0),
        ("fog_depth_curve", 1.2),
        ("fog_sky_affect", 0.12),
        ("fog_aerial_perspective", 1.0),
        ("fog_light_energy", 1.0),
    ):
        match = re.search(rf"{prop}\s*=\s*([0-9.]+)", terrain)
        if not match or abs(float(match.group(1)) - expected) > 0.001:
            errors.append(f"{prop} debe ser {expected} (orden técnica punto 4)")
    if "environment.fog_light_color = Color(0.64, 0.72, 0.80)" not in terrain:
        errors.append("fog_light_color debe ser el color del horizonte (0.64, 0.72, 0.80)")
    if "sm.ground_horizon_color = Color(0.64, 0.72, 0.80)" not in terrain:
        errors.append("ground_horizon_color debe igualar el horizonte (sin banda gris)")
    if "TONE_MAPPER_FILMIC" not in terrain:
        errors.append("tonemap FILMIC requerido")
    expo_match = re.search(r"tonemap_exposure\s*=\s*([0-9.]+)", terrain)
    if not expo_match or abs(float(expo_match.group(1)) - 1.0) > 0.001:
        errors.append("tonemap_exposure debe ser 1.0")
    main_scene = (ROOT / "Main.tscn").read_text()
    if "far = 500.0" not in main_scene:
        errors.append("La cámara debe tener far = 500.0")
    size_match = re.search(r"const\s+TERRAIN_SIZE\s*:=\s*([0-9.]+)", terrain)
    if not size_match or float(size_match.group(1)) < 300.0:
        errors.append("TERRAIN_SIZE debe ser >= 300 m para ocultar el borde del mundo")
    if "generate_tangents" in terrain or "UV" in terrain:
        errors.append("El terreno no debe usar tangentes ni parche de coordenadas de textura")

    manifest_text = ""
    manifest_path = ROOT / "ASSETS_MANIFEST.md"
    if manifest_path.is_file():
        manifest_text = manifest_path.read_text()
    texture_count = 0
    for asset_id in ("Grass001", "Ground048", "Rock063", "Ground037", "Ground014"):
        for map_name in ("Color", "ORM"):
            if asset_id in ("Ground037", "Ground014") and map_name == "ORM":
                continue  # ruido: solo mapa Color
            path = ROOT / "assets/ambientcg" / asset_id / f"{asset_id}_{map_name}.jpg"
            if not path.is_file():
                errors.append(f"Falta el mapa {path.relative_to(ROOT)}")
                continue
            texture_count += 1
            with Image.open(path) as im:
                if max(im.size) != 1024 or min(im.size) < 512:
                    errors.append(f"Se esperaba un mapa 1K, se obtuvo {im.size}: {path}")
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if not manifest_text:
                errors.append("Falta ASSETS_MANIFEST.md con hashes SHA256")
            elif path.relative_to(ROOT).as_posix() not in manifest_text or digest not in manifest_text:
                errors.append(f"SHA256 del manifiesto no coincide: {path}")

    if not errors:
        # Memoria aproximada de texturas en móvil (import ETC2/ASTC ~1 byte/px,
        # sin comprimir RGBA8 ~4 bytes/px, mapas 1K).
        vram_compressed = texture_count * 1024 * 1024
        vram_uncompressed = texture_count * 4 * 1024 * 1024
        print(
            f"TEXTURE_MEMORY_ESTIMATE maps={texture_count}x1K "
            "compressed~%.1f MiB uncompressed~%.1f MiB"
            % (vram_compressed / 1048576.0, vram_uncompressed / 1048576.0)
        )

    # Auditoría de color de los albedos: diagnóstico del amarillo limón del
    # build #43 (la hierba oliva sobreexpuesta por sol 1.45 + exposición 1.15).
    # El albedo no puede ser tan saturado de origen; la roca debe ser gris.
    import colorsys

    for asset_id in ("Grass001", "Ground048", "Rock063"):
        path = ROOT / "assets/ambientcg" / asset_id / f"{asset_id}_Color.jpg"
        if not path.is_file():
            continue
        with Image.open(path) as im:
            thumb = im.convert("RGB").resize((64, 64))
            pixels = list(thumb.getdata())
        r = sum(p[0] for p in pixels) / len(pixels)
        g = sum(p[1] for p in pixels) / len(pixels)
        b = sum(p[2] for p in pixels) / len(pixels)
        hue, sat, _val = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
        print(
            f"TEXTURE_COLOR {asset_id} mean_rgb=({r:.0f},{g:.0f},{b:.0f}) "
            f"hue={hue * 360:.0f}deg saturation={sat:.2f}"
        )
        if sat > 0.80:
            errors.append(
                f"{asset_id} Color medio saturación {sat:.2f} > 0.80: albedo demasiado "
                "saturado para terreno natural"
            )
        if asset_id == "Rock063" and sat > 0.75:
            errors.append(
                f"Rock063 Color medio saturación {sat:.2f} > 0.75: albedo de roca "
                "inaceptable incluso antes del grade() del shader"
            )

    # ------------------------------------------------------------------
    # Vegetación y personaje GLB reales (orden técnica, punto 1): presupuestos
    # de triángulos, separación trunk/foliage en árboles, SHA256 en manifiesto
    # y animación del personaje. La herramienta de descarga vive en tools/.
    # ------------------------------------------------------------------
    sys.path.insert(0, str(ROOT / "tools"))
    from download_vegetation import count_triangles, material_names, parse_glb

    budgets = {"tree": 3000, "shrub": 2000, "rock": 1500}
    expected_assets = {
        "tree_a.glb": "tree", "tree_b.glb": "tree",
        "shrub_a.glb": "shrub", "shrub_b.glb": "shrub",
        "rock_a.glb": "rock", "rock_b.glb": "rock", "rock_c.glb": "rock",
    }
    for file_name, kind in expected_assets.items():
        path = ROOT / "assets/vegetation" / file_name
        if not path.is_file() or path.stat().st_size < 1024:
            errors.append(f"Falta el GLB de vegetación {path.relative_to(ROOT)} "
                          "(la descarga CI falló o se ejecutó antes)")
            continue
        gltf, _bin = parse_glb(path.read_bytes())
        tris = count_triangles(gltf)
        names = material_names(gltf)
        print(f"VEGETATION_GLB {file_name} kind={kind} triangles={tris} materials={names}")
        if tris > budgets[kind]:
            errors.append(f"{file_name}: {tris} tris exceden el presupuesto {budgets[kind]}")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if manifest_text and digest not in manifest_text:
            errors.append(f"SHA256 de {file_name} no está en ASSETS_MANIFEST.md")
        if kind == "tree":
            has_trunk = any(n.startswith("trunk") for n in names)
            has_foliage = any(n.startswith("foliage") for n in names)
            if not (has_trunk and has_foliage):
                errors.append(f"{file_name}: árbol sin superficies trunk*/foliage* separadas: {names}")
    character_path = ROOT / "assets/character/character.glb"
    if not character_path.is_file() or character_path.stat().st_size < 1024:
        errors.append("Falta assets/character/character.glb (personaje humanoide)")
    else:
        char_gltf, _bin = parse_glb(character_path.read_bytes())
        char_anims = len(char_gltf.get("animations", []))
        char_imgs = len(char_gltf.get("images", []))
        anim_names = [a.get("name", "") for a in char_gltf.get("animations", [])]
        print(f"CHARACTER_GLB triangles={count_triangles(char_gltf)} animations={char_anims} "
              f"images={char_imgs} names={anim_names}")
        if char_anims < 3:
            errors.append("character.glb sin al menos 3 animaciones (idle/walk/run)")
        if not any(n.lower().startswith("idle") for n in anim_names):
            errors.append("character.glb sin animación idle")
        if not any(n.lower().startswith("walk") for n in anim_names):
            errors.append("character.glb sin animación walk")
        if not any(n.lower().startswith("run") or n.lower().startswith("jog")
                   for n in anim_names):
            errors.append("character.glb sin animación run")
        if char_imgs < 1:
            errors.append("character.glb sin textura embebida (material blanco prohibido)")
        digest = hashlib.sha256(character_path.read_bytes()).hexdigest()
        if manifest_text and digest not in manifest_text:
            errors.append("SHA256 del personaje no está en ASSETS_MANIFEST.md")
    stats_path = ROOT / "assets/vegetation/vegetation_stats.json"
    if stats_path.is_file():
        stats = json.loads(stats_path.read_text())
        print(f"VEGETATION_STATS_FILE trees={stats.get('trees')} "
              f"shrubs={stats.get('shrubs')} rocks={stats.get('rocks')} "
              f"TREE_MODELS={stats.get('TREE_MODELS')}")
        if stats.get("trees", 0) < 2 or stats.get("shrubs", 0) < 2 or stats.get("rocks", 0) < 3:
            errors.append("Mínimo de la orden no cubierto: 2 árboles, 2 arbustos y 3 rocas")
        if stats.get("TREE_MODELS") != "real":
            errors.append("TREE_MODELS debe ser 'real' (GLB descargados, no primitivas)")
    else:
        errors.append("Falta assets/vegetation/vegetation_stats.json (lo genera la descarga CI)")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: mapas 1K Color/ORM con SHA256, culling/niebla y presupuesto de lecturas por píxel.")


if __name__ == "__main__":
    main()
