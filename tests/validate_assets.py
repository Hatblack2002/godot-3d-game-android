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
        "tri_sample",
        "detail_noise",
        "vnoise",
        "grade(",
    ):
        if token not in shader_text:
            errors.append(f"Shader sin el token requerido: {token}")
    if "render_mode cull_back" not in shader_text:
        errors.append("El culling de caras traseras no está restaurado")
    if "cull_disabled" in shader_text:
        errors.append("cull_disabled no está permitido como solución permanente")
    if "fog_enabled = true" not in terrain:
        errors.append("La niebla no está activada")
    fog_match = re.search(r"fog_density\s*=\s*([0-9.]+)", terrain)
    if not fog_match or float(fog_match.group(1)) < 0.004:
        errors.append(
            "fog_density debe ser >= 0.004 para fundir el borde del mundo con el horizonte"
        )
    fog_color_match = re.search(r"fog_light_color\s*=\s*horizon_color", terrain)
    if not fog_color_match:
        errors.append("fog_light_color debe igualar el color del horizonte del cielo")
    sky_match = re.search(r"fog_sky_affect\s*=\s*([0-9.]+)", terrain)
    if not sky_match or float(sky_match.group(1)) < 0.15:
        errors.append(
            "fog_sky_affect debe ser >= 0.15 para fundir cielo y terreno sin "
            "convertir el cielo entero en niebla (build #47: 0.60 dio sky_total 0%)"
        )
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
    for asset_id in ("Grass001", "Ground048", "Rock063"):
        for map_name in ("Color", "ORM"):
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

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: mapas 1K Color/ORM con SHA256, culling/niebla y presupuesto de lecturas por píxel.")


if __name__ == "__main__":
    main()
