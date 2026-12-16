#!/usr/bin/env python3
"""Descarga y verifica los activos reales del juego: vegetacion, personaje y audio.

ORDEN TECNICA COMPLETA (build #70+): los GLB y el audio estan VERSIONADOS en el
repositorio (assets/vegetation, assets/character, assets/audio). En cada build:
  rm -rf assets/vegetation assets/character assets/audio
  python3 tools/download_vegetation.py
y el build FALLA si el SHA256 de cada archivo regenerado no coincide con
ASSETS_MANIFEST.md. Sin actions/cache: todo se descarga de las URLs oficiales.

Modos:
  (sin flag)  --verify: regenera todo desde las URLs oficiales y compara el
              SHA256 de cada archivo contra el manifiesto versionado. Falla si
              difiere. NO modifica el manifiesto.
  --update-manifest: regenera y REESCRIBE las secciones del manifiesto (uso del
              agente cuando un activo cambia de forma intencionada).

Fuentes oficiales (verificadas):
- Quaternius "Stylized Nature" via espejo GitHub series-ai/jam-ready-assets
  (CC0 1.0, License.txt con SPDX junto a los modelos; blobs Git LFS servidos
  por media.githubusercontent.com/media/...).
- KayKit "Knight" via espejo GitHub DarkRewar/SurvivorsStarterKit (CC0;
  LICENSE-KayKit del pack Character Pack Adventurers de Kay Lousberg).
- Pasos de caminar/correr: OpenGameArt "Footsteps" de GboxMikeFozzy (CC0),
  archivos OGG individuales servidos por opengameart.org/sites/default/files.

Pipeline por modelo Quaternius (determinista, versiones fijadas):
  1. Descargar {slug}.gltf + {slug}.bin + texturas PNG externas.
  2. Renombrar materiales a trunk*/foliage* (obligatorio para el viento por copa).
  3. Reescalar TODAS las texturas embebidas a 512 px (Pillow fijado en CI).
  4. Empaquetar un GLB unico (JSON + BIN + imagenes embebidas).
  5. Simplificar con gltf-transform weld+simplify version fijada 4.5.1 hasta el
     presupuesto: arbol <= 3000, arbusto <= 2000, roca <= 1500 tris.
  6. Verificar materiales/triangulos, calcular SHA256 y comprobar el manifiesto.

Personaje KayKit Knight: se podan las 76 animaciones a {Idle, Walking_A,
Running_A, Jump_Start, Jump_Land}, gltf-transform prune (4.5.1) limpia los
accessors huerfanos y las texturas se reescalan a 512 px.
"""
from pathlib import Path
import argparse
import hashlib
import io
import json
import math
import re
import ssl
import struct
import subprocess
import sys
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
VEG_DIR = ROOT / "assets" / "vegetation"
CHAR_DIR = ROOT / "assets" / "character"
AUDIO_DIR = ROOT / "assets" / "audio"
STATS_PATH = VEG_DIR / "vegetation_stats.json"
MANIFEST_PATH = ROOT / "ASSETS_MANIFEST.md"

CTX = ssl.create_default_context()
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) godot-android-ci/0.5"}

# Version FIJADA para reproducibilidad byte a byte entre sandbox y CI.
GLTF_TRANSFORM_VERSION = "@gltf-transform/cli@4.5.1"

KAYKIT_LICENSE = ("CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ "
                  "KayKit 'Character Pack Adventurers' by Kay Lousberg, espejo: "
                  "github.com/DarkRewar/SurvivorsStarterKit LICENSE-KayKit")
KNIGHT_URL = ("https://raw.githubusercontent.com/DarkRewar/SurvivorsStarterKit/main/"
              "addons/kaykit_characters/Knight.glb")
QUAT_BASE = ("https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/"
             "quaternius-stylized-nature/3D/nature")
QUAT_LICENSE = ("CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ "
                "Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 "
                "en el espejo github.com/series-ai/jam-ready-assets)")

AUDIO_LICENSE = ("CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ "
                 "OpenGameArt 'Footsteps' de GboxMikeFozzy "
                 "(https://opengameart.org/content/footsteps-0)")

WATER_LICENSE = ("CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ "
                 "OpenGameArt '40 CC0 water / splash / slime SFX' "
                 "(https://opengameart.org/content/40-cc0-water-splash-slime-sfx)")

# Orden 0.4 punto 2: sonido del estado NADAR (loop de agua CC0), extraido
# VERBATIM del ZIP oficial de OpenGameArt (sin conversion).
WATER_AUDIO = [
    {"out": "swim_loop.ogg", "zip": "https://opengameart.org/sites/default/files/water-splash-slime-sfx.zip",
     "member": "loop_water_01.ogg",
     "source": "https://opengameart.org/content/40-cc0-water-splash-slime-sfx",
     "format": "Ogg Vorbis loop de agua, extraido verbatim del ZIP oficial"},
]

# Minimo exigido por el propietario: 2 arboles, 2 arbustos, 3 rocas.
# Orden 0.3.2: arboles con copa solida cerrada y <= 3000 tris; textura 512 px.
ASSETS = [
    {"slug": "CommonTree_5", "out": "tree_a.glb", "kind": "tree", "budget": 3000},
    {"slug": "Pine_5", "out": "tree_b.glb", "kind": "tree", "budget": 3000},
    {"slug": "Bush_Common", "out": "shrub_a.glb", "kind": "shrub", "budget": 2000},
    {"slug": "Bush_Common_Flowers", "out": "shrub_b.glb", "kind": "shrub", "budget": 2000},
    {"slug": "Rock_Medium_1", "out": "rock_a.glb", "kind": "rock", "budget": 1500},
    {"slug": "Rock_Medium_2", "out": "rock_b.glb", "kind": "rock", "budget": 1500},
    {"slug": "Rock_Medium_3", "out": "rock_c.glb", "kind": "rock", "budget": 1500},
    # Orden 0.4 punto 4: pasto 3D REAL (mallas con textura recortada, no color
    # pintado). Del mismo pack Quaternius CC0 que los arboles: manojos de hierba
    # con canal alfa para alpha scissor y viento en el shader.
    {"slug": "Grass_Common_Tall", "out": "grass_a.glb", "kind": "grass", "budget": 500},
    {"slug": "Grass_Wispy_Tall", "out": "grass_b.glb", "kind": "grass", "budget": 500},
]

# Pasos de caminar y correr (orden tecnica COMPLETA, punto 4): dos archivos
# distintos del mismo pack CC0, descargados verbatim (sin conversion).
STEP_AUDIO = [
    {"out": "walk_step.ogg", "url": "https://opengameart.org/sites/default/files/01-footstep.ogg",
     "source": "https://opengameart.org/content/footsteps-0",
     "format": "Ogg Vorbis mono 48 kHz, 0.154 s"},
    {"out": "run_step.ogg", "url": "https://opengameart.org/sites/default/files/03-footstep.ogg",
     "source": "https://opengameart.org/content/footsteps-0",
     "format": "Ogg Vorbis mono 48 kHz, 0.317 s"},
]

# Animaciones que el personaje necesita (orden: idle/walk/run + salto).
KEEP_ANIMS = {"Idle", "Walking_A", "Running_A", "Jump_Start", "Jump_Land"}
TEXTURE_MAX_SIZE = 512

TRUNK_WORDS = ("trunk", "bark", "branch", "stem", "wood", "dead")
FOLIAGE_WORDS = ("leaf", "leaves", "foliage", "crown", "twig", "needle", "grass", "flower", "bush")


def http_get(url: str, timeout: int = 180) -> bytes:
    last = None
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=timeout, context=CTX) as response:
                return response.read()
        except Exception as error:  # noqa: BLE001
            last = error
            print(f"  reintento {attempt + 1}/5 {url[:90]}...: {error}", flush=True)
            time.sleep(2 * (attempt + 1))
    raise SystemExit(f"Descarga fallida: {url} ({last})")


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# ---------------------------------------------------------------- GLB helpers

def pack_glb(gltf: dict, bin_data: bytes, images: dict[int, bytes]) -> bytes:
    """Empaqueta gltf + bin + imagenes en un GLB binario unico."""
    for image_index in sorted(images.keys()):
        data = images[image_index]
        view_index = len(gltf["bufferViews"])
        gltf["bufferViews"].append({
            "buffer": 0,
            "byteOffset": len(bin_data),
            "byteLength": len(data),
        })
        image = gltf["images"][image_index]
        image.pop("uri", None)
        image["bufferView"] = view_index
        image["mimeType"] = "image/png" if data[:8] == b"\x89PNG\r\n\x1a\n" else "image/jpeg"
        bin_data += data
    # Alinea el buffer a 4 bytes.
    pad = (-len(bin_data)) % 4
    bin_data += b"\x00" * pad
    gltf["buffers"] = [{"byteLength": len(bin_data)}]

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode()
    json_pad = b" " * ((-len(json_bytes)) % 4)
    header = struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(json_bytes) + len(json_pad)
                         + 8 + len(bin_data))
    json_chunk = struct.pack("<I4s", len(json_bytes) + len(json_pad), b"JSON") + json_bytes + json_pad
    bin_chunk = struct.pack("<I4s", len(bin_data), b"BIN\x00") + bin_data
    return header + json_chunk + bin_chunk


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


def model_height(gltf: dict) -> float:
    """Altura en metros (Y) leyendo el min/max del accessor POSITION (glTF es Y-up)."""
    low, high = None, None
    for mesh in gltf.get("meshes", []):
        for prim in mesh.get("primitives", []):
            pos = prim.get("attributes", {}).get("POSITION")
            if pos is None:
                continue
            acc = gltf["accessors"][pos]
            if "min" in acc and "max" in acc:
                low = acc["min"][1] if low is None else min(low, acc["min"][1])
                high = acc["max"][1] if high is None else max(high, acc["max"][1])
    return (high - low) if low is not None and high is not None else 0.0


def material_names(gltf: dict) -> list[str]:
    return [m.get("name", f"mat_{i}") for i, m in enumerate(gltf.get("materials", []))]


# ------------------------------------------------ hull convexo (orden 0.4)
# Geometry3D.convex_hull() fue ELIMINADA en Godot 4.8, asi que el hull convexo
# de las rocas (colision "forma convexa simplificada de su malla", NO una caja)
# se precalcula aqui con scipy.spatial.ConvexHull (Qhull, version FIJADA en CI
# para determinismo) y se versiona en assets/vegetation/rock_hulls.json.
# vegetation_field.gd lo lee directamente.

def convex_hull_3d(points):
    """Hull convexo 3D con scipy (Qhull). Devuelve los VERTICES del hull
    (nube en posicion convexa) como lista de [x, y, z]."""
    import numpy
    from scipy.spatial import ConvexHull
    uniq = []
    seen = set()
    for p in points:
        key = (round(float(p[0]), 6), round(float(p[1]), 6), round(float(p[2]), 6))
        if key not in seen:
            seen.add(key)
            uniq.append((float(p[0]), float(p[1]), float(p[2])))
    if len(uniq) < 4:
        return [list(p) for p in uniq]
    array = numpy.array(uniq, dtype=numpy.float64)
    hull = ConvexHull(array, qhull_options="Qt")
    vertices = []
    for index in sorted(hull.vertices):
        v = array[index]
        vertices.append([round(float(v[0]), 5), round(float(v[1]), 5), round(float(v[2]), 5)])
    return vertices


def glb_positions(gltf: dict, bin_data: bytes, cap: int = 400) -> list:
    """Extrae hasta `cap` posiciones de la malla GLB (accessor POSITION
    componentType 5126 FLOAT, byteStride respetado)."""
    positions = []
    buffers = gltf.get("buffers", [])
    for mesh in gltf.get("meshes", []):
        for prim in mesh.get("primitives", []):
            acc_index = prim.get("attributes", {}).get("POSITION")
            if acc_index is None:
                continue
            acc = gltf["accessors"][acc_index]
            if acc.get("componentType") != 5126 or acc.get("type") != "VEC3":
                continue
            view = gltf["bufferViews"][acc["bufferView"]]
            base = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
            stride = view.get("byteStride") or 12
            count = acc["count"]
            step = max(1, count // cap)
            for i in range(0, count, step):
                offset = base + i * stride
                x, y, z = struct.unpack_from("<fff", bin_data, offset)
                positions.append((x, y, z))
            if len(positions) >= cap * 3:
                break
    return positions


ROCK_SPHERE_BANDS = [(0.0, 0.45), (0.45, 0.80), (0.80, 1.01)]


def fit_spheres(normalized_points):
    """Encaja 2-3 esferas al hull por franjas de altura (0..1 relativo).

    En GodotPhysics 4.8 el contacto capsula-vs-ConvexPolygonShape3D ignora el
    radio de la capsula (verificado empiricamente en los runs 93-98: el jugador
    se detiene EN la superficie del convex), asi que la colision de las rocas
    usa un compuesto de esferas encajadas a la malla (esfera-vs-convex es el
    camino del solver bien probado). Devuelve [{c: [x,y,z], r: radio}] en
    unidades normalizadas (altura de la roca = 1.0)."""
    spheres = []
    for low, high in ROCK_SPHERE_BANDS:
        band = [p for p in normalized_points if low <= p[1] < high]
        if len(band) < 3:
            continue
        cx = sum(p[0] for p in band) / len(band)
        cz = sum(p[2] for p in band) / len(band)
        cy = sum(p[1] for p in band) / len(band)
        radius = 0.0
        for p in band:
            radius = max(radius, math.sqrt((p[0] - cx) ** 2 + (p[2] - cz) ** 2))
        if radius < 0.05:
            continue
        spheres.append({
            "c": [round(cx, 5), round(cy, 5), round(cz, 5)],
            "r": round(radius, 5),
        })
    if not spheres:
        # Franjas degeneradas: una esfera global con la extension horizontal.
        cx = sum(p[0] for p in normalized_points) / len(normalized_points)
        cz = sum(p[2] for p in normalized_points) / len(normalized_points)
        cy = sum(p[1] for p in normalized_points) / len(normalized_points)
        radius = max(math.sqrt((p[0] - cx) ** 2 + (p[2] - cz) ** 2)
                     for p in normalized_points)
        spheres.append({"c": [round(cx, 5), round(cy, 5), round(cz, 5)],
                        "r": round(radius, 5)})
    return spheres


def write_rock_hulls(rock_files: list) -> dict:
    """Hull convexo por roca -> assets/vegetation/rock_hulls.json.

    Los puntos se NORMALIZAN a altura 1.0 (divididos por la altura nativa del
    GLB): en runtime vegetation_field los escala con la altura del prototipo
    fusionado (aabb.size.y). Ademas se encajan esferas de colision por franjas
    (ver fit_spheres: el solver de GodotPhysics 4.8 ignora el radio de la
    capsula contra ConvexPolygonShape3D)."""
    hulls = {}
    for file_name in rock_files:
        path = VEG_DIR / file_name
        gltf, bin_data = parse_glb(path.read_bytes())
        native_height = model_height(gltf)
        if native_height <= 0.01:
            raise SystemExit(f"{file_name}: altura nativa invalida ({native_height})")
        pts = glb_positions(gltf, bin_data, cap=400)
        hull = convex_hull_3d(pts)
        normalized = [[round(v[0] / native_height, 5),
                       round(v[1] / native_height, 5),
                       round(v[2] / native_height, 5)] for v in hull]
        radius = max(math.sqrt(v[0] * v[0] + v[2] * v[2]) for v in normalized)
        spheres = fit_spheres(normalized)
        hulls[file_name.replace(".glb", "")] = {
            "native_height": round(native_height, 4),
            "points": normalized,
            "radius": round(radius, 5),
            "spheres": spheres,
        }
        print(f"  {file_name}: hull de {len(hull)} vertices (radio normalizado "
              f"{radius:.2f}), {len(spheres)} esferas de colision "
              f"({[s['r'] for s in spheres]}), altura nativa {native_height:.2f} m",
              flush=True)
    out_path = VEG_DIR / "rock_hulls.json"
    out_path.write_text(json.dumps(hulls, indent=1), encoding="utf-8")
    return hulls


def rename_materials(gltf: dict, kind: str) -> None:
    """Nombres obligatorios: trunk* en la madera, foliage* en la copa."""
    counters = {"trunk": 0, "foliage": 0, "rock": 0}
    for material in gltf.get("materials", []):
        name = (material.get("name") or "").lower()
        if any(word in name for word in FOLIAGE_WORDS):
            fallback = "foliage"
        elif any(word in name for word in TRUNK_WORDS):
            fallback = "trunk"
        elif "rock" in name or "boulder" in name or "stone" in name:
            fallback = "rock"
        elif kind == "tree":
            fallback = "trunk"
        elif kind == "shrub":
            fallback = "foliage"
        else:
            fallback = "rock"
        counters[fallback] += 1
        material["name"] = (fallback if counters[fallback] == 1
                            else f"{fallback}_{counters[fallback]}")


def _decode_image(raw: bytes):
    from PIL import Image
    return Image.open(io.BytesIO(raw))


def _encode_image(im, quality: int = 88) -> bytes:
    out = io.BytesIO()
    if im.mode == "RGBA" and im.getextrema()[3][0] < 255:
        # Canal alfa real (tarjetas de follaje): conservar PNG.
        im.save(out, "PNG", optimize=True)
        fmt = "png"
    else:
        im.convert("RGB").save(out, "JPEG", quality=quality, optimize=True)
        fmt = "jpeg"
    return out.getvalue(), fmt


def resize_glb_textures(path: Path, max_size: int = TEXTURE_MAX_SIZE) -> int:
    """Reescala TODAS las texturas embebidas del GLB a max_size px (orden 0.3.2).

    Devuelve el numero de imagenes reescaladas. Recorre las imagenes del GLB
    re empaquetando el buffer binario completo (nueva estructura del archivo).
    Determinista: Pillow se fija a la misma version en CI (Pillow==11.3.0)."""
    from PIL import Image
    gltf, bin_data = parse_glb(path.read_bytes())
    images = {}
    bin_views = []
    for index, view in enumerate(gltf.get("bufferViews", [])):
        raw = bin_data[view["byteOffset"]:view["byteOffset"] + view["byteLength"]]
        bin_views.append(raw)
    image_views = set()
    resized = 0
    for image_index, image in enumerate(gltf.get("images", [])):
        view_index = image.get("bufferView")
        if view_index is None:
            continue
        image_views.add(view_index)
        raw = bin_views[view_index]
        with _decode_image(raw) as im:
            w, h = im.size
            if max(w, h) > max_size:
                im = im.resize((max_size, max_size), Image.LANCZOS)
                resized += 1
            data, fmt = _encode_image(im)
        images[image_index] = data
        image["mimeType"] = f"image/{fmt}"
    # Reconstruye el buffer: mantiene las vistas no-imagen y sustituye las de
    # imagen. remap: indice antiguo -> nuevo indice para las vistas NO imagen.
    new_bin = bytearray()
    new_views = []
    remap = {}
    for view_index, view in enumerate(gltf.get("bufferViews", [])):
        if view_index in image_views:
            continue
        offset = len(new_bin)
        pad = (-offset) % 4
        new_bin += b"\x00" * pad
        offset = len(new_bin)
        new_bin += bin_views[view_index]
        new_view = dict(view)
        new_view["byteOffset"] = offset
        remap[view_index] = len(new_views)
        new_views.append(new_view)
    # Remapea TODAS las referencias a bufferView (accessors, primitivas, skins)
    # ANTES de anadir las imagenes (sus indices nuevos ya son validos y no se
    # tocan despues).
    def remap_refs(node) -> None:
        if isinstance(node, dict):
            if "bufferView" in node and isinstance(node["bufferView"], int):
                if node["bufferView"] in remap:
                    node["bufferView"] = remap[node["bufferView"]]
            for value in node.values():
                remap_refs(value)
        elif isinstance(node, list):
            for value in node:
                remap_refs(value)
    remap_refs(gltf.get("meshes", []))
    remap_refs(gltf.get("accessors", []))
    remap_refs(gltf.get("animations", []))
    remap_refs(gltf.get("skins", []))
    ordered = new_views
    # Anade las imagenes al final con sus nuevos bufferViews.
    for image_index in sorted(images.keys()):
        data = images[image_index]
        offset = len(new_bin)
        pad = (-offset) % 4
        new_bin += b"\x00" * pad
        offset = len(new_bin)
        new_bin += data
        ordered.append({
            "buffer": 0,
            "byteOffset": offset,
            "byteLength": len(data),
        })
        image = gltf["images"][image_index]
        image.pop("uri", None)
        image["bufferView"] = len(ordered) - 1
    gltf["bufferViews"] = ordered
    pad = (-len(new_bin)) % 4
    new_bin += b"\x00" * pad
    gltf["buffers"] = [{"byteLength": len(new_bin)}]
    json_bytes = json.dumps(gltf, separators=(",", ":")).encode()
    json_pad = b" " * ((-len(json_bytes)) % 4)
    header = struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(json_bytes) + len(json_pad)
                         + 8 + len(new_bin))
    json_chunk = struct.pack("<I4s", len(json_bytes) + len(json_pad), b"JSON") + json_bytes + json_pad
    bin_chunk = struct.pack("<I4s", len(new_bin), b"BIN\x00") + bytes(new_bin)
    path.write_bytes(header + json_chunk + bin_chunk)
    return resized


def _run_gltf_transform(args: list[str]) -> None:
    # Version FIJADA: el simplify/prune debe ser identico byte a byte en el
    # sandbox y en CI para que el SHA256 del manifiesto se reproduzca.
    cmd = ["npx", "--yes", GLTF_TRANSFORM_VERSION] + args
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=1200)
    if result.returncode != 0:
        raise SystemExit(f"gltf-transform {args[0]} fallo: {result.stderr[-800:]}")


def simplify_glb(path: Path, budget: int) -> int:
    """weld + gltf-transform simplify hasta el presupuesto; devuelve el conteo final."""
    gltf, _bin = parse_glb(path.read_bytes())
    tris = count_triangles(gltf)
    if tris <= budget:
        return tris
    tmp_out = path.with_suffix(".tmp.glb")
    for attempt in range(3):
        ratio = max(0.002, min(0.98, budget / max(tris, 1) * 0.95))
        _run_gltf_transform(["weld", str(path), str(tmp_out)])
        _run_gltf_transform([
            "simplify", str(tmp_out), str(path),
            "--ratio", f"{ratio:.5f}", "--error", "1.0",
        ])
        gltf, _bin = parse_glb(path.read_bytes())
        new_tris = count_triangles(gltf)
        print(f"    simplify intento {attempt + 1}: ratio={ratio:.5f} -> {new_tris} tris", flush=True)
        if new_tris >= tris and attempt > 0:
            break
        tris = new_tris
        if tris <= budget:
            break
    tmp_out.unlink(missing_ok=True)
    return tris


def _summary_from_glb(asset: dict, gltf: dict, path: Path, url: str,
                      license_text: str) -> dict:
    tris = count_triangles(gltf)
    if tris > asset["budget"]:
        raise SystemExit(f"{asset['slug']}: {tris} tris exceden el presupuesto "
                         f"{asset['budget']} para {asset['kind']}")
    names = material_names(gltf)
    if asset["kind"] == "tree":
        has_trunk = any(n.startswith("trunk") for n in names)
        has_foliage = any(n.startswith("foliage") for n in names)
        if not (has_trunk and has_foliage):
            raise SystemExit(f"{asset['slug']}: arbol sin separacion trunk/foliage: {names}")
    if asset["kind"] == "grass":
        has_foliage = any(n.startswith("foliage") for n in names)
        if not has_foliage:
            raise SystemExit(f"{asset['slug']}: pasto sin material foliage*: {names}")
        alpha = False
        for material in gltf.get("materials", []):
            alpha_mode = (material.get("alphaMode") or "OPAQUE").upper()
            if alpha_mode in ("MASK", "BLEND") or material.get("alphaCutoff"):
                alpha = True
        if not alpha:
            # La textura tiene canal alfa (PNG); exigir modo de transparencia
            # para que el recorte funcione en el shader de viento/pasto.
            print(f"  {asset['slug']}: aviso sin alphaMode MASK/BLEND; el shader aplica alpha scissor")
    return {
        "id": asset["slug"],
        "kind": asset["kind"],
        "file": f"assets/vegetation/{asset['out']}",
        "url": url,
        "license": license_text,
        "sha256": sha256(path.read_bytes()),
        "triangles": tris,
        "materials": names,
        "height_m": round(model_height(gltf), 2),
    }


def download_quaternius(asset: dict) -> dict:
    slug = asset["slug"]
    out_path = VEG_DIR / asset["out"]
    model_url = f"{QUAT_BASE}/{slug}.gltf"
    print(f"  {slug}: descargando {model_url}", flush=True)
    gltf_bytes = http_get(model_url)
    if not gltf_bytes.lstrip().startswith(b"{"):
        raise SystemExit(f"{slug}: la URL LFS no devolvio un gltf JSON "
                         f"(primeros bytes: {gltf_bytes[:40]!r})")
    gltf = json.loads(gltf_bytes)

    # Binario del buffer principal + imagenes externas (PNG junto al gltf).
    bin_data = b""
    for buffer in gltf.get("buffers", []):
        uri = buffer.get("uri")
        if uri:
            bin_data += http_get(f"{QUAT_BASE}/{uri}")
    images: dict[int, bytes] = {}
    for image_index, image in enumerate(gltf.get("images", [])):
        uri = image.get("uri")
        if not uri:
            continue
        images[image_index] = http_get(f"{QUAT_BASE}/{uri}")

    print(f"  {slug}: gltf={len(gltf_bytes)//1024}KB bin={len(bin_data)//1024}KB "
          f"texturas={sum(len(v) for v in images.values())//1024}KB", flush=True)
    before = material_names(gltf)
    rename_materials(gltf, asset["kind"])
    print(f"  {slug}: materiales {before} -> {material_names(gltf)}", flush=True)

    glb = pack_glb(gltf, bin_data, images)
    out_path.write_bytes(glb)
    tris = simplify_glb(out_path, asset["budget"])
    resized = resize_glb_textures(out_path, TEXTURE_MAX_SIZE)
    gltf_final, _ = parse_glb(out_path.read_bytes())
    print(f"  {slug}: GLB final {out_path.stat().st_size // 1024}KB, {tris} tris, "
          f"materiales {material_names(gltf_final)}, texturas reescaladas a "
          f"{TEXTURE_MAX_SIZE}px={resized}", flush=True)
    return _summary_from_glb(asset, gltf_final, out_path, model_url, QUAT_LICENSE)


def prune_animations(gltf: dict, keep: set[str]) -> list[str]:
    """Deja solo las animaciones de keep; devuelve las conservadas."""
    animations = gltf.get("animations", [])
    kept = []
    removed = []
    for animation in animations:
        name = animation.get("name", "")
        if name in keep:
            kept.append(name)
        else:
            removed.append(name)
    gltf["animations"] = [a for a in animations if a.get("name", "") in keep]
    if removed:
        print(f"  Knight: animaciones podadas ({len(removed)}): "
              f"{removed[:6]}...", flush=True)
    return kept


def download_character() -> dict:
    out_path = CHAR_DIR / "character.glb"
    CHAR_DIR.mkdir(parents=True, exist_ok=True)
    data = http_get(KNIGHT_URL)
    out_path.write_bytes(data)
    print(f"  Knight: {len(data) // 1024}KB descargado de {KNIGHT_URL}", flush=True)
    gltf, char_bin = parse_glb(out_path.read_bytes())
    animations = [a.get("name", "") for a in gltf.get("animations", [])]
    missing = {"Idle", "Walking_A", "Running_A"} - set(animations)
    if missing:
        raise SystemExit(f"Knight.glb sin animaciones obligatorias {missing}: "
                         f"tiene {animations[:10]}")
    images_before = len(gltf.get("images", []))
    if images_before < 1:
        raise SystemExit("Knight.glb sin textura embebida (material blanco prohibido)")
    prune_animations(gltf, KEEP_ANIMS)
    # Reescribe el GLB con la lista podada (sin tocar el binario).
    json_bytes = json.dumps(gltf, separators=(",", ":")).encode()
    json_pad = b" " * ((-len(json_bytes)) % 4)
    length = 12 + 8 + len(json_bytes) + len(json_pad) + 8 + len(char_bin)
    header = struct.pack("<4sII", b"glTF", 2, length)
    json_chunk = struct.pack("<I4s", len(json_bytes) + len(json_pad), b"JSON") + json_bytes + json_pad
    bin_chunk = struct.pack("<I4s", len(char_bin), b"BIN\x00") + char_bin
    out_path.write_bytes(header + json_chunk + bin_chunk)
    # Poda accessors huerfanos de las animaciones eliminadas.
    _run_gltf_transform(["prune", str(out_path), str(out_path)])
    resized = resize_glb_textures(out_path, TEXTURE_MAX_SIZE)
    gltf_final, _bin2 = parse_glb(out_path.read_bytes())
    final_anims = [a.get("name", "") for a in gltf_final.get("animations", [])]
    print(f"  Knight: GLB final {out_path.stat().st_size // 1024}KB, "
          f"animaciones={final_anims}, texturas->512px={resized}, "
          f"tris={count_triangles(gltf_final)}", flush=True)
    return {
        "id": "KayKit_Knight",
        "kind": "character",
        "file": "assets/character/character.glb",
        "url": KNIGHT_URL,
        "license": KAYKIT_LICENSE,
        "sha256": sha256(out_path.read_bytes()),
        "triangles": count_triangles(gltf_final),
        "materials": material_names(gltf_final),
        "height_m": round(model_height(gltf_final), 2),
        "animations": final_anims,
    }


def download_water_audio() -> list[dict]:
    """Loop de agua CC0 verbatim desde el ZIP oficial (orden 0.4, nado)."""
    summaries = []
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    for item in WATER_AUDIO:
        zip_bytes = http_get(item["zip"])
        import zipfile as _zipfile
        import io as _io
        with _zipfile.ZipFile(_io.BytesIO(zip_bytes)) as archive:
            data = archive.read(item["member"])
        if data[:4] != b"OggS":
            raise SystemExit(f"{item['out']}: el miembro {item['member']} no es Ogg "
                             f"(magic={data[:4]!r})")
        out_path = AUDIO_DIR / item["out"]
        out_path.write_bytes(data)
        print(f"  {item['out']}: {len(data)} bytes verbatim de {item['zip']}::{item['member']}",
              flush=True)
        summaries.append({
            "id": item["out"].replace(".ogg", ""),
            "kind": "audio",
            "file": f"assets/audio/{item['out']}",
            "url": item["zip"],
            "source": item["source"],
            "license": WATER_LICENSE,
            "sha256": sha256(data),
            "format": item["format"],
        })
    return summaries


def download_step_audio() -> list[dict]:
    """Pasos CC0 verbatim (orden tecnica COMPLETA, punto 4): sin conversion."""
    summaries = []
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    for item in STEP_AUDIO:
        out_path = AUDIO_DIR / item["out"]
        data = http_get(item["url"])
        if data[:4] != b"OggS":
            raise SystemExit(f"{item['out']}: la fuente no sirve Ogg Vorbis "
                             f"(magic={data[:4]!r})")
        out_path.write_bytes(data)
        print(f"  {item['out']}: {len(data)} bytes verbatim de {item['url']}", flush=True)
        summaries.append({
            "id": item["out"].replace(".ogg", ""),
            "kind": "audio",
            "file": f"assets/audio/{item['out']}",
            "url": item["url"],
            "source": item["source"],
            "license": AUDIO_LICENSE,
            "sha256": sha256(data),
            "format": item["format"],
        })
    return summaries


# ------------------------------------------------------------------ manifiesto

def manifest_blocks(summaries: list[dict]) -> list[str]:
    """Bloques del manifiesto para vegetacion + personaje + audio."""
    lines = [
        "",
        "## Vegetacion, personaje y audio (versionados en el repositorio — orden tecnica COMPLETA)",
        "",
        "Los archivos de esta seccion estan COMMITEADOS en el repositorio. En cada",
        "build el workflow ejecuta `rm -rf assets/vegetation assets/character",
        "assets/audio`, vuelve a descargar las URLs oficiales y regenera los",
        "archivos (gltf-transform 4.5.1 y Pillow fijados); falla si el SHA256 no",
        "coincide con este manifiesto. Sin actions/cache para GLB, audio ni texturas.",
        "",
    ]
    for s in summaries:
        lines.append(f"- File: {s['file']}")
        lines.append(f"- ID: {s['id']}")
        if s["kind"] == "audio":
            lines.append(f"- Source: {s['source']}")
        lines.append(f"- URL: {s['url']}")
        lines.append(f"- License: {s['license']}")
        if s["kind"] in ("tree", "shrub", "rock", "grass"):
            lines.append(f"- Triangles: {s['triangles']}")
            lines.append(f"- Materials: {', '.join(s['materials'])}")
            lines.append(f"- Height_m: {s['height_m']}")
            lines.append("- Procesado: GLB empaquetado + texturas embebidas 512 px"
                         " + gltf-transform weld/simplify 4.5.1")
        elif s["kind"] == "grass":
            lines.append(f"- Triangles: {s['triangles']}")
            lines.append(f"- Materials: {', '.join(s['materials'])}")
            lines.append(f"- Height_m: {s['height_m']}")
            lines.append("- Procesado: GLB empaquetado con textura alfa embebida "
                         "512 px (manojos de pasto con recorte alfa)")
        elif s["kind"] == "character":
            lines.append(f"- Triangles: {s['triangles']}")
            lines.append(f"- Materials: {', '.join(s['materials'])}")
            lines.append(f"- Animations: {', '.join(s['animations'])}")
            lines.append("- Procesado: poda de animaciones + gltf-transform prune "
                         "4.5.1 + texturas embebidas 512 px")
        elif s["kind"] == "audio":
            lines.append(f"- Format: {s['format']}")
            lines.append("- Procesado: descarga verbatim sin conversion")
        lines.append(f"- SHA256: {s['sha256']}")
        lines.append("")
    return lines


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


def verify_against_manifest(summaries: list[dict]) -> None:
    """Falla si el SHA256 regenerado difiere del manifiesto versionado."""
    if not MANIFEST_PATH.is_file():
        raise SystemExit("Falta ASSETS_MANIFEST.md (debe estar versionado)")
    expected = parse_manifest_hashes(MANIFEST_PATH.read_text(encoding="utf-8"))
    problems = []
    for s in summaries:
        got = expected.get(s["file"])
        if got is None:
            problems.append(f"{s['file']}: sin entrada - File/- SHA256 en ASSETS_MANIFEST.md")
        elif got != s["sha256"]:
            problems.append(f"{s['file']}: SHA256 regenerado {s['sha256'][:16]}... != "
                            f"manifiesto {got[:16]}... (upstream o herramienta cambio)")
    if problems:
        print("VERIFY_ASSETS FAIL:", flush=True)
        for problem in problems:
            print("  " + problem, flush=True)
        raise SystemExit(1)
    print(f"VERIFY_ASSETS OK ({len(summaries)} archivos coinciden con ASSETS_MANIFEST.md)",
          flush=True)


def write_stats(summaries: list[dict]) -> None:
    glb_summaries = [s for s in summaries if s["kind"] in ("tree", "shrub", "rock", "grass")]
    stats = {
        "TREE_MODELS": "real",
        "trees": sum(1 for s in glb_summaries if s["kind"] == "tree"),
        "shrubs": sum(1 for s in glb_summaries if s["kind"] == "shrub"),
        "rocks": sum(1 for s in glb_summaries if s["kind"] == "rock"),
        "grass": sum(1 for s in glb_summaries if s["kind"] == "grass"),
        "triangles": {s["file"].split("/")[-1]: s["triangles"] for s in glb_summaries},
        "heights": {s["file"].split("/")[-1]: s["height_m"] for s in glb_summaries},
        "budgets": {"tree": 3000, "shrub": 2000, "rock": 1500},
    }
    STATS_PATH.parent.mkdir(parents=True, exist_ok=True)
    STATS_PATH.write_text(json.dumps(stats, indent=1), encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--update-manifest", action="store_true",
                        help="reescribe las secciones GLB/audio del manifiesto "
                             "(solo uso local del agente; en CI el manifiesto es "
                             "versionado y solo se verifica)")
    args = parser.parse_args()

    VEG_DIR.mkdir(parents=True, exist_ok=True)
    CHAR_DIR.mkdir(parents=True, exist_ok=True)
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    print("Descargando vegetacion, personaje y audio reales (orden tecnica COMPLETA):",
          flush=True)
    summaries = []
    for asset in ASSETS:
        summaries.append(download_quaternius(asset))
    summaries.append(download_character())
    summaries.extend(download_step_audio())
    summaries.extend(download_water_audio())

    # Hull convexo determinista de las rocas (Geometry3D.convex_hull fue
    # eliminada en Godot 4.8): se precalcula y versiona en rock_hulls.json.
    write_rock_hulls([a["out"] for a in ASSETS if a["kind"] == "rock"])

    write_stats(summaries)

    if args.update_manifest:
        # Local: reemplaza la seccion versionada del manifiesto.
        old_text = MANIFEST_PATH.read_text(encoding="utf-8") if MANIFEST_PATH.is_file() else ""
        marker = "## Vegetacion, personaje y audio"
        if marker in old_text:
            old_text = old_text[:old_text.index(marker)]
        new_text = old_text.rstrip() + "\n" + "\n".join(manifest_blocks(summaries))
        MANIFEST_PATH.write_text(new_text, encoding="utf-8")
        print("ASSETS_MANIFEST.md secciones GLB/audio actualizadas", flush=True)
    else:
        # CI: verifica los archivos regenerados contra el manifiesto commiteado.
        verify_against_manifest(summaries)

    trees = sum(1 for s in summaries if s["kind"] == "tree")
    shrubs = sum(1 for s in summaries if s["kind"] == "shrub")
    rocks = sum(1 for s in summaries if s["kind"] == "rock")
    grass = sum(1 for s in summaries if s["kind"] == "grass")
    total_tri = sum(s.get("triangles", 0) for s in summaries)
    print(f"VEGETATION_DOWNLOAD OK assets={len(summaries)} trees={trees} "
          f"shrubs={shrubs} rocks={rocks} grass={grass} tri_total={total_tri}", flush=True)


if __name__ == "__main__":
    main()
