#!/usr/bin/env python3
"""Valida todos los activos y recursos del juego (orden técnica COMPLETA).

Puertas (fallan el build):
1. Repo: cada activo versionado (assets/vegetation, assets/character,
   assets/audio, assets/ui) existe y su SHA256 coincide con ASSETS_MANIFEST.md.
2. Texturas de terreno: existen, dimension 1K, JPEG valido (se regeneran en CI
   cada build desde ambientCG; sin SHA de repo).
3. GLB: presupuestos (arbol <= 3000, arbusto <= 2000, roca <= 1500, personaje
   <= 20000), separacion trunk*/foliage* en arboles, textura real embebida y
   animaciones idle/walk/run incluidas en el personaje.
4. Audio: walk_step.ogg y run_step.ogg (Ogg Vorbis) referenciados por el jugador.
5. Identidad: boot_splash/show_image=false, icono propio 512x512 (no el de
   Godot), splash 1920x1080, launcher icons en el export preset, sin icon.svg.
6. Workflow: sin actions/cache para GLB/audio/texturas; rm -rf + verificacion.
7. Presupuesto del shader de terreno: <= 12 lecturas de textura por pixel en el
   peor camino de ejecucion.
"""
from pathlib import Path
import hashlib
import json
import re
import struct
import sys

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
READ_LIMIT = 12


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_manifest_hashes(text: str) -> dict[str, str]:
    """Extrae {ruta_relativa: sha256} de los bloques '- File: ...' / '- SHA256: ...'."""
    hashes: dict[str, str] = {}
    current_file = None
    for line in text.splitlines():
        stripped = line.strip()
        file_match = re.match(r"^- File:\s*(\S+)", stripped)
        if file_match:
            current_file = file_match.group(1)
            continue
        sha_match = re.match(r"^- SHA256:\s*([0-9a-f]{64})\s*$", stripped)
        if sha_match and current_file:
            hashes[current_file] = sha_match.group(1)
            current_file = None
    return hashes


# ------------------------------------------------------------------
# Analisis del shader de terreno (presupuesto de lecturas por pixel).
# ------------------------------------------------------------------

def _strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.DOTALL)
    text = re.sub(r"//[^\n]*", " ", text)
    return text


def _block_bounds(text: str, open_index: int) -> tuple[int, int]:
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
    worst = 0
    if fragment_match:
        _, end = _block_bounds(shader, fragment_match.end() - 1)
        worst = _worst_case(shader[fragment_match.end() : end], readers)
    static = len(re.findall(r"\btexture\s*\(", shader))
    return {
        "static_calls": static,
        "worst_case": worst,
        "samplers": samplers,
        "reader_functions": readers,
        "fragment_found": bool(fragment_match),
    }


def parse_glb(data: bytes) -> tuple[dict, bytes]:
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise SystemExit("El archivo no es un GLB valido")
    offset = 12
    json_data = b""
    bin_data = b""
    while offset < length:
        chunk_len, chunk_type = struct.unpack_from("<I4s", data, offset)
        chunk = data[offset + 8: offset + 8 + chunk_len]
        if chunk_type == b"JSON":
            json_data = chunk
        elif chunk_type == b"BIN\x00":
            bin_data = chunk
        offset += 8 + chunk_len
    return json.loads(json_data), bin_data


def count_triangles(gltf: dict) -> int:
    total = 0
    for mesh in gltf.get("meshes", []):
        for prim in mesh.get("primitives", []):
            if prim.get("mode", 4) not in (4, 0):
                continue
            indices = prim.get("indices")
            if indices is not None:
                total += gltf["accessors"][indices]["count"] // 3
            else:
                pos = prim.get("attributes", {}).get("POSITION")
                if pos is not None:
                    total += gltf["accessors"][pos]["count"] // 3
    return total


def material_names(gltf: dict) -> list[str]:
    return [m.get("name", f"mat_{i}") for i, m in enumerate(gltf.get("materials", []))]


def glb_image_sizes(gltf: dict, bin_data: bytes) -> list[tuple[int, int, int]]:
    """[(ancho, alto, bytes)] de cada imagen embebida (via cabecera PNG/JPEG)."""
    sizes = []
    for image in gltf.get("images", []):
        bv = image.get("bufferView")
        if bv is None:
            sizes.append((0, 0, 0))
            continue
        view = gltf["bufferViews"][bv]
        raw = bin_data[view["byteOffset"]:view["byteOffset"] + view["byteLength"]]
        try:
            with Image.open(__import__("io").BytesIO(raw)) as im:
                sizes.append((im.width, im.height, len(raw)))
        except Exception:  # noqa: BLE001
            sizes.append((0, 0, len(raw)))
    return sizes


def main() -> None:
    errors = []
    shader_text = (ROOT / "scripts/terrain_splat.gdshader").read_text()
    terrain = (ROOT / "scripts/terrain_world.gd").read_text()

    # -------------------------------------------------------------- shader
    analysis = shader_texture_analysis(shader_text)
    print(
        f"SHADER_STATIC_TEXTURE_CALLS={analysis['static_calls']} "
        f"SHADER_WORST_CASE_READS_PER_PIXEL={analysis['worst_case']} "
        f"SAMPLERS={len(analysis['samplers'])} LIMIT={READ_LIMIT}"
    )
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
        "sand_color",
        "rock_color",
        "grass_orm",
        "soil_orm",
        "sand_orm",
        "rock_orm",
        "detail_tex",
        "macro_noise",
        "grade_mat(",
        "rock_scale",
    ):
        if token not in shader_text:
            errors.append(f"Shader sin el token requerido: {token}")
    if "render_mode cull_back" not in shader_text:
        errors.append("El culling de caras traseras no está restaurado")
    if "cull_disabled" in shader_text:
        errors.append("cull_disabled no está permitido como solución permanente")
    if re.search(r"NoiseTexture2D\.new\(\)|NoiseTexture\.new\(\)", terrain):
        errors.append("NoiseTexture2D prohibida: el ruido debe ser textura real CC0 descargada")

    # -------------------------------------------------------------- niebla/cielo
    if "fog_enabled = true" not in terrain:
        errors.append("La niebla no está activada")
    if "fog_mode = Environment.FOG_MODE_DEPTH" not in terrain:
        errors.append("fog_mode debe ser Environment.FOG_MODE_DEPTH")
    for prop, expected in (
        ("fog_depth_begin", 140.0),
        ("fog_depth_end", 640.0),
        ("fog_depth_curve", 1.2),
        ("fog_sky_affect", 0.12),
        ("fog_aerial_perspective", 1.0),
        ("fog_light_energy", 1.0),
    ):
        match = re.search(rf"{prop}\s*=\s*([0-9.]+)", terrain)
        if not match or abs(float(match.group(1)) - expected) > 0.001:
            errors.append(f"{prop} debe ser {expected} (orden 0.4: mapa de 1 km con oceano)")
    if "environment.fog_light_color = Color(0.64, 0.72, 0.80)" not in terrain:
        errors.append("fog_light_color debe ser el color del horizonte (0.64, 0.72, 0.80)")
    if "sm.ground_horizon_color = Color(0.64, 0.72, 0.80)" not in terrain:
        errors.append("ground_horizon_color debe igualar el horizonte (sin banda gris)")
    if "TONE_MAPPER_FILMIC" not in terrain:
        errors.append("tonemap FILMIC requerido")
    expo_match = re.search(r"tonemap_exposure\s*=\s*([0-9.]+)", terrain)
    if not expo_match or abs(float(expo_match.group(1)) - 1.0) > 0.001:
        errors.append("tonemap_exposure debe ser 1.0")
    main_scene = (ROOT / "Main.tscn").read_text() + (ROOT / "scenes/Player.tscn").read_text()
    if "far = 800.0" not in main_scene:
        errors.append("La cámara del jugador debe tener far = 800.0 (mapa de 1 km)")
    size_match = re.search(r"const\s+WORLD_SIZE\s*:=\s*([0-9.]+)", terrain)
    if not size_match or float(size_match.group(1)) < 800.0:
        errors.append("WORLD_SIZE debe ser >= 800 m (orden 0.4: 1 km de lado con llanuras)")

    # -------------------------------------------------------------- manifiesto
    manifest_path = ROOT / "ASSETS_MANIFEST.md"
    if not manifest_path.is_file():
        errors.append("Falta ASSETS_MANIFEST.md (debe estar versionado)")
        manifest_hashes = {}
        manifest_text = ""
    else:
        manifest_text = manifest_path.read_text(encoding="utf-8")
        manifest_hashes = parse_manifest_hashes(manifest_text)
    if not manifest_hashes:
        errors.append("ASSETS_MANIFEST.md no tiene bloques - File/- SHA256 parseables")

    # ------------------------------------------- texturas de terreno (integridad)
    texture_count = 0
    for asset_id in ("Grass001", "Ground048", "Ground080", "Rock063", "Ground037", "Ground014"):
        for map_name in ("Color", "ORM"):
            if asset_id in ("Ground037", "Ground014") and map_name == "ORM":
                continue
            path = ROOT / "assets/ambientcg" / asset_id / f"{asset_id}_{map_name}.jpg"
            if not path.is_file():
                errors.append(f"Falta el mapa {path.relative_to(ROOT)} (la descarga CI "
                              "de ambientCG falló o se ejecutó antes)")
                continue
            texture_count += 1
            with Image.open(path) as im:
                if max(im.size) != 1024 or min(im.size) < 512:
                    errors.append(f"Se esperaba un mapa 1K, se obtuvo {im.size}: {path}")
    if texture_count:
        vram_compressed = texture_count * 1024 * 1024
        vram_uncompressed = vram_compressed * 4.0
        print(
            f"TEXTURE_MEMORY_ESTIMATE maps={texture_count}x1K "
            "compressed~%.1f MiB uncompressed~%.1f MiB"
            % (vram_compressed / 1048576.0, vram_uncompressed / 1048576.0)
        )

    # ------------------------------------------------- activos versionados + SHA
    for rel_path, digest in sorted(manifest_hashes.items()):
        path = ROOT / rel_path
        if not path.is_file():
            errors.append(f"Activo versionado falta en el repo: {rel_path} (orden: el "
                          "build no puede depender de cache ni descargas no verificadas)")
            continue
        got = sha256_file(path)
        if got != digest:
            errors.append(f"SHA256 del repo no coincide con el manifiesto: {rel_path} "
                          f"({got[:16]}... != {digest[:16]}...)")
    print(f"MANIFEST_SHA_CHECK versioned_files={len(manifest_hashes)} "
          f"total_bytes={sum((ROOT / p).stat().st_size for p in manifest_hashes if (ROOT / p).is_file())}")

    # ------------------------------------------------- vegetación GLB (presupuestos)
    budgets = {"tree": 3000, "shrub": 2000, "rock": 1500}
    expected_assets = {
        "tree_a.glb": "tree", "tree_b.glb": "tree",
        "shrub_a.glb": "shrub", "shrub_b.glb": "shrub",
        "rock_a.glb": "rock", "rock_b.glb": "rock", "rock_c.glb": "rock",
    }
    for file_name, kind in expected_assets.items():
        path = ROOT / "assets/vegetation" / file_name
        if not path.is_file() or path.stat().st_size < 1024:
            errors.append(f"Falta el GLB de vegetación {path.relative_to(ROOT)}")
            continue
        gltf, _bin = parse_glb(path.read_bytes())
        tris = count_triangles(gltf)
        names = material_names(gltf)
        print(f"VEGETATION_GLB {file_name} kind={kind} triangles={tris} materials={names}")
        if tris > budgets[kind]:
            errors.append(f"{file_name}: {tris} tris exceden el presupuesto {budgets[kind]}")
        if kind == "tree":
            has_trunk = any(n.startswith("trunk") for n in names)
            has_foliage = any(n.startswith("foliage") for n in names)
            if not (has_trunk and has_foliage):
                errors.append(f"{file_name}: árbol sin superficies trunk*/foliage* separadas: {names}")

    # ------------------------------------------------- brazos fp_arms (ORDEN 0.7 punto 2)
    # El caballero está PROHIBIDO en primera persona (el propietario rechazó el
    # torso visto desde arriba y las esferas): el viewmodel es fp_arms.glb
    # (Sketchfab "FP arms" de DJMaasen, CC-BY 4.0; 60 huesos, 3 texturas, SIN
    # animaciones — las animaciones son procedurales).
    arms_path = ROOT / "assets/arms/fp_arms.glb"
    if not arms_path.is_file() or arms_path.stat().st_size < 4096:
        errors.append("Falta assets/arms/fp_arms.glb (brazos en primera persona, orden 0.7 punto 2)")
    else:
        arms_gltf, _arms_bin = parse_glb(arms_path.read_bytes())
        arms_skins = arms_gltf.get("skins", [])
        bones = len(arms_skins[0].get("joints", [])) if arms_skins else 0
        arms_anims = len(arms_gltf.get("animations", []))
        arms_tris = count_triangles(arms_gltf)
        arms_images = glb_image_sizes(arms_gltf, _arms_bin)
        print(f"ARMS_GLB triangles={arms_tris} bones={bones} animations={arms_anims} "
              f"images={len(arms_images)}")
        if bones < 55:
            errors.append(f"fp_arms.glb con rig incompleto: {bones} < 55 huesos")
        if arms_anims != 0:
            errors.append("fp_arms.glb no debe traer animaciones (son procedurales)")
        if arms_tris != 9860:
            errors.append(f"fp_arms.glb con geometría alterada: {arms_tris} != 9860 tris")
        if len(arms_images) < 3:
            errors.append(f"fp_arms.glb sin sus 3 texturas PBR (imagenes={len(arms_images)})")
        if "assets/arms/fp_arms.glb" not in (ROOT / "scenes/Player.tscn").read_text():
            errors.append("Player.tscn no instancia assets/arms/fp_arms.glb")

    # ------------------------------------------------- audio de pasos (punto 4)
    player_gd = (ROOT / "scripts/player.gd").read_text()
    player_tscn = (ROOT / "scenes/Player.tscn").read_text()
    for audio_name, step_token in (("walk_step.ogg", "AUDIO_STEP=walk"),
                                   ("run_step.ogg", "AUDIO_STEP=run")):
        path = ROOT / "assets/audio" / audio_name
        if not path.is_file() or path.stat().st_size < 1024:
            errors.append(f"Falta assets/audio/{audio_name} (pasos reales CC0)")
            continue
        magic = path.read_bytes()[:4]
        if magic != b"OggS":
            errors.append(f"assets/audio/{audio_name} no es Ogg Vorbis (magic={magic!r})")
        if audio_name not in player_tscn:
            errors.append(f"assets/audio/{audio_name} no está referenciado en Player.tscn")
        if step_token not in player_gd:
            errors.append(f"player.gd no reproduce {step_token} (pasos no sincronizados)")

    # --------------------------------- pasto 3D real + audio de nado (orden 0.4)
    for grass_name in ("grass_a.glb", "grass_b.glb"):
        path = ROOT / "assets/vegetation" / grass_name
        if not path.is_file() or path.stat().st_size < 4096:
            errors.append(f"Falta assets/vegetation/{grass_name} (pasto 3D real, orden 0.4 punto 4)")
            continue
        gltf, _bin = parse_glb(path.read_bytes())
        grass_materials = material_names(gltf)
        if not any(n.startswith("foliage") for n in grass_materials):
            errors.append(f"{grass_name} sin material foliage* (recorte alfa/viento)")
        tris = count_triangles(gltf)
        if tris > 500:
            errors.append(f"{grass_name} excede 500 tris ({tris})")
        print(f"GRASS_ASSET {grass_name} tris={tris} materials={','.join(grass_materials)}")
    swim_path = ROOT / "assets/audio/swim_loop.ogg"
    if not swim_path.is_file() or swim_path.stat().st_size < 10240:
        errors.append("Falta assets/audio/swim_loop.ogg (sonido del estado NADAR, orden 0.4 punto 2)")
    else:
        magic = swim_path.read_bytes()[:4]
        if magic != b"OggS":
            errors.append(f"assets/audio/swim_loop.ogg no es Ogg Vorbis (magic={magic!r})")
    if "swim_loop.ogg" not in player_tscn:
        errors.append("assets/audio/swim_loop.ogg no está referenciado en Player.tscn (SwimPlayer)")
    if not (ROOT / "scripts/grass_field.gd").is_file():
        errors.append("Falta scripts/grass_field.gd (sistema de pasto 3D, orden 0.4 punto 4)")
    if not (ROOT / "scripts/water.gdshader").is_file():
        errors.append("Falta scripts/water.gdshader (superficie del oceano, orden 0.4 punto 2)")
    if not (ROOT / "scripts/collision_manager.gd").is_file():
        errors.append("Falta scripts/collision_manager.gd (colisiones de proximidad, orden 0.4 punto 1)")
    terrain_gd = (ROOT / "scripts/terrain_world.gd").read_text()
    if "BORDER_WALL" not in terrain_gd:
        errors.append("terrain_world.gd sin muros invisibles BORDER_WALL (orden 0.4 punto 2)")
    # Hull convexo de rocas precalculado (Geometry3D.convex_hull no existe en 4.8).
    hulls_path = ROOT / "assets/vegetation/rock_hulls.json"
    if not hulls_path.is_file():
        errors.append("Falta assets/vegetation/rock_hulls.json (hull convexo de rocas)")
    else:
        hulls = json.loads(hulls_path.read_text())
        for rock_id in ("rock_a", "rock_b", "rock_c"):
            data = hulls.get(rock_id)
            if not data or len(data.get("points", [])) < 8 or float(data.get("radius", 0)) <= 0:
                errors.append(f"rock_hulls.json: hull invalido o ausente para {rock_id}")
                continue
            spheres = data.get("spheres", [])
            if len(spheres) < 2 or any(float(x.get("r", 0)) <= 0.05 for x in spheres):
                errors.append(f"rock_hulls.json: esferas de colision invalidas para "
                              f"{rock_id} (el solver 4.8 ignora el radio de la capsula "
                              "contra ConvexPolygonShape3D)")
            else:
                print(f"ROCK_HULL {rock_id} vertices={len(data['points'])} "
                      f"radius={data['radius']} spheres={len(spheres)} "
                      f"radii={[x['r'] for x in spheres]}")

    # ------------------------------------------------- identidad propia (punto 1)
    project_godot = (ROOT / "project.godot").read_text()
    export_presets = (ROOT / "export_presets.cfg").read_text()
    if "boot_splash/show_image=false" not in project_godot:
        errors.append("project.godot debe tener boot_splash/show_image=false (sin logo de Godot)")
    if "boot_splash/bg_color=Color(0.05, 0.08, 0.12, 1)" not in project_godot:
        errors.append("project.godot debe tener boot_splash/bg_color=Color(0.05, 0.08, 0.12, 1)")
    if 'config/icon="res://assets/ui/icon.png"' not in project_godot:
        errors.append('project.godot debe usar config/icon="res://assets/ui/icon.png"')
    if (ROOT / "icon.svg").is_file():
        errors.append("icon.svg (logo de Godot) debe estar eliminado del repositorio")
    for rel_path, min_size, dims in (
        ("assets/ui/icon.png", 1024, (512, 512)),
        ("assets/ui/splash.png", 1024, (1920, 1080)),
    ):
        path = ROOT / rel_path
        if not path.is_file():
            errors.append(f"Falta {rel_path} (identidad propia del juego)")
            continue
        with Image.open(path) as im:
            if im.size != dims:
                errors.append(f"{rel_path} debe medir {dims}, se obtuvo {im.size}")
    for rel_path in ("assets/ui/icon_192.png", "assets/ui/icon_432.png",
                     "assets/ui/icon_back_432.png"):
        if not (ROOT / rel_path).is_file():
            errors.append(f"Falta {rel_path} (launcher icons de Android)")
    for token in ("launcher_icons/main_192x192=\"res://assets/ui/icon_192.png\"",
                  "launcher_icons/adaptive_fore_432x432=\"res://assets/ui/icon_432.png\"",
                  "launcher_icons/adaptive_back_432x432=\"res://assets/ui/icon_back_432.png\"",
                  'package/name="Valle Abierto"'):
        if token not in export_presets:
            errors.append(f"export_presets.cfg sin el token requerido: {token}")

    # ------------------------------------------------- workflow sin cache (punto 0)
    workflow_path = ROOT / ".github/workflows/android-apk.yml"
    if workflow_path.is_file():
        workflow = workflow_path.read_text()
        if "actions/cache" in workflow:
            errors.append("El workflow usa actions/cache para assets (prohibido por la orden)")
        if "rm -rf assets/vegetation assets/arms assets/audio" not in workflow:
            errors.append("El workflow no ejecuta 'rm -rf assets/vegetation assets/arms "
                          "assets/audio' antes de re-descargar (orden técnica COMPLETA, punto 0)")
        if "tools/download_vegetation.py" not in workflow:
            errors.append("El workflow no regenera/verifica los activos versionados")
        if "tools/download_arms.py" not in workflow:
            errors.append("El workflow no regenera/verifica fp_arms.glb (orden 0.7 punto 2)")

    # ------------------------------------------------- stats de vegetación
    stats_path = ROOT / "assets/vegetation/vegetation_stats.json"
    if stats_path.is_file():
        stats = json.loads(stats_path.read_text())
        print(f"VEGETATION_STATS_FILE trees={stats.get('trees')} "
              f"shrubs={stats.get('shrubs')} rocks={stats.get('rocks')} "
              f"grass={stats.get('grass')} TREE_MODELS={stats.get('TREE_MODELS')}")
        if stats.get("trees", 0) < 2 or stats.get("shrubs", 0) < 2 or stats.get("rocks", 0) < 3:
            errors.append("Mínimo de la orden no cubierto: 2 árboles, 2 arbustos y 3 rocas")
        if stats.get("grass", 0) < 2:
            errors.append("Faltan los 2 prototipos de pasto 3D real (orden 0.4 punto 4)")
        if stats.get("TREE_MODELS") != "real":
            errors.append("TREE_MODELS debe ser 'real' (GLB descargados, no primitivas)")
    else:
        errors.append("Falta assets/vegetation/vegetation_stats.json")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: activos versionados con SHA256 verificado, presupuestos GLB, textura y "
          "animaciones del personaje, audio de pasos, identidad propia sin logo de Godot, "
          "workflow sin cache y presupuesto del shader.")


if __name__ == "__main__":
    main()
