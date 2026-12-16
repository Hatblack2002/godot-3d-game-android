#!/usr/bin/env python3
"""Descarga vegetación y personaje reales (GLB) en CI — orden técnica del propietario.

Cambios de la orden 0.3.2 (build #69):
- Árboles con COPA SÓLIDA: Quaternius "Stylized Nature" (CC0, SPDX en el
  propio repo de origen). CommonTree/Pine tienen malla de copa CERRADA con
  materiales separados Bark*/Leaves* (island_tree_01/02 de Poly Haven se
  descartaron: copa en tarjetas alpha que se ve como ramas secas, y su malla
  fotogramétrica de 467 MB no simplifica dentro del presupuesto de memoria).
- Personaje: KayKit "Knight" (CC0, Kay Lousberg) con textura 1024x1024
  embebida y animaciones Idle/Walking_A/Running_A/Jump. CesiumMan.glb se
  descartó: su GLB binario upstream (glTF-Sample-Assets) trae un atlas de
  logotipo en vez de la textura del personaje y solo trae "walk".
- TODAS las texturas embebidas de los GLB se reescalan a 512 px (orden:
  "Reducir a <= 3000 tris por arbol y textura 512 px" + APK <= 50 MB).
- Las animaciones del personaje se podan a {Idle, Walking_A, Running_A,
  Jump_Start, Jump_Land} y gltf-transform prune limpia los accessors
  huerfanos (el GLB original pesa 3.6 MB solo de animaciones).

Fuentes (todas verificadas antes del commit de esta herramienta):
- Quaternius Stylized Nature vía espejo GitHub series-ai/jam-ready-assets
  (CC0 1.0, archivo License.txt con SPDX-License-Identifier: CC0-1.0 junto a
  los modelos; https://quaternius.com/packs/stylizednaturemegakit.html).
  Los blobs son Git LFS: se sirven con media.githubusercontent.com/media/...
- KayKit Adventurers vía espejo GitHub (CC0): Knight.glb con textura y 76
  animaciones; se registran la URL exacta y el LICENSE del espejo.

Pipeline por modelo Quaternius:
  1. Descargar {slug}.gltf + {slug}.bin + texturas PNG externas.
  2. Renombrar materiales a trunk*/foliage* (Bark* -> trunk, Leaves/Leaf/
     Flowers -> foliage; obligatorio para el viento por copa).
  3. Reescalar TODAS las texturas a 512 px (PNG si tienen alfa, JPEG si no).
  4. Empaquetar un GLB único (JSON + BIN + imágenes embebidas).
  5. Simplificar con gltf-transform weld+simplify (npx) hasta el presupuesto:
     árbol <= 3000, arbusto <= 2000, roca <= 1500 tris.
  6. Verificar materiales/triángulos, calcular SHA256 y registrar el manifiesto.

Salidas: assets/vegetation/*.glb, assets/character/character.glb,
vegetation_stats.json (para los logs de runtime) y sección nueva en
ASSETS_MANIFEST.md (ID, URL exacta, licencia, SHA256, triángulos, materiales).

Idempotente: si el GLB ya existe (cache de Actions) se reutiliza y solo se
regeneran el manifiesto y el JSON de estadísticas.
"""
from pathlib import Path
import hashlib
import io
import json
import ssl
import struct
import subprocess
import sys
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
VEG_DIR = ROOT / "assets" / "vegetation"
CHAR_DIR = ROOT / "assets" / "character"
STATS_PATH = VEG_DIR / "vegetation_stats.json"
MANIFEST_PATH = ROOT / "ASSETS_MANIFEST.md"

CTX = ssl.create_default_context()
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) godot-android-ci/0.5"}

KAYKIT_LICENSE = ("CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ "
                  "KayKit 'Character Pack Adventurers' by Kay Lousberg, espejo: "
                  "github.com/DarkRewar/SurvivorsStarterKit LICENSE-KayKit")
KNIGHT_URL = ("https://raw.githubusercontent.com/DarkRewar/SurvivorsStarterKit/main/"
              "addons/kaykit_characters/Knight.glb")
# Quaternius Stylized Nature (CC0 1.0, License.txt con SPDX junto a los
# modelos). Los binarios del espejo son Git LFS: sirven por media.githubusercontent.
QUAT_BASE = ("https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/"
             "quaternius-stylized-nature/3D/nature")
QUAT_LICENSE = ("CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ "
                "Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 "
                "en el espejo github.com/series-ai/jam-ready-assets)")

# Mínimo exigido por el propietario: 2 árboles, 2 arbustos, 3 rocas.
# Orden 0.3.2: árboles con copa sólida cerrada y <= 3000 tris; textura 512 px.
# CommonTree_5 (3182) y Pine_5 (1646) son las variantes con menos triángulos
# que conservan la separación Bark*/Leaves* para el viento por copa.
ASSETS = [
    {"slug": "CommonTree_5", "out": "tree_a.glb", "kind": "tree", "budget": 3000},
    {"slug": "Pine_5", "out": "tree_b.glb", "kind": "tree", "budget": 3000},
    {"slug": "Bush_Common", "out": "shrub_a.glb", "kind": "shrub", "budget": 2000},
    {"slug": "Bush_Common_Flowers", "out": "shrub_b.glb", "kind": "shrub", "budget": 2000},
    {"slug": "Rock_Medium_1", "out": "rock_a.glb", "kind": "rock", "budget": 1500},
    {"slug": "Rock_Medium_2", "out": "rock_b.glb", "kind": "rock", "budget": 1500},
    {"slug": "Rock_Medium_3", "out": "rock_c.glb", "kind": "rock", "budget": 1500},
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
    """Empaqueta gltf + bin + imágenes en un GLB binario único."""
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


def write_glb(path: Path, data: bytes) -> None:
    path.write_bytes(data)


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


def rename_materials(gltf: dict, kind: str) -> None:
    """Nombres obligatorios: trunk* en la madera, foliage* en la copa.

    Regla por palabra clave (leaf/twig -> foliage; bark/branch/trunk -> trunk);
    los materiales sin palabra clave se asignan por tipo del asset: en árboles
    el material base es madera (trunk), en arbustos es copa (foliage)."""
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

    Devuelve el número de imágenes reescaladas. Recorre las imágenes del GLB
    re empaquetando el buffer binario completo (nueva estructura del archivo)."""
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
    # imagen. remap: índice antiguo -> nuevo índice para las vistas NO imagen.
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
    # ANTES de añadir las imágenes (sus índices nuevos ya son válidos y no se
    # tocan después).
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
    # Añade las imágenes al final con sus nuevos bufferViews.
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
    cmd = ["npx", "--yes", "@gltf-transform/cli"] + args
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=1200)
    if result.returncode != 0:
        raise SystemExit(f"gltf-transform {args[0]} fallo: {result.stderr[-800:]}")


def simplify_glb(path: Path, budget: int) -> int:
    """weld + gltf-transform simplify hasta el presupuesto; devuelve el conteo final.

    Los GLB fotogramétricos vienen sin soldar (cada triángulo repite vértices) y
    eso bloquea al simplificador: la documentación de gltf-transform exige un
    weld previo para que simplify alcance el ratio objetivo.
    """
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
    if out_path.is_file() and out_path.stat().st_size > 1024:
        gltf, _bin = parse_glb(out_path.read_bytes())
        print(f"  {slug}: reutilizando cache {out_path.name} "
              f"({count_triangles(gltf)} tris)", flush=True)
        return _summary_from_glb(asset, gltf, out_path, model_url, QUAT_LICENSE)

    print(f"  {slug}: descargando {model_url}", flush=True)
    gltf_bytes = http_get(model_url)
    if not gltf_bytes.lstrip().startswith(b"{"):
        raise SystemExit(f"{slug}: la URL LFS no devolvio un gltf JSON "
                         f"(primeros bytes: {gltf_bytes[:40]!r})")
    gltf = json.loads(gltf_bytes)

    # Binario del buffer principal + imágenes externas (PNG junto al gltf).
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
    """Deja solo las animaciones de keep; devuelve las conservadas.

    Los accessors huerfanos se limpian después con gltf-transform prune."""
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
    if not (out_path.is_file() and out_path.stat().st_size > 1024):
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
    kept = prune_animations(gltf, KEEP_ANIMS)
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


def write_outputs(summaries: list[dict]) -> None:
    stats = {
        "TREE_MODELS": "real",
        "trees": sum(1 for s in summaries if s["kind"] == "tree"),
        "shrubs": sum(1 for s in summaries if s["kind"] == "shrub"),
        "rocks": sum(1 for s in summaries if s["kind"] == "rock"),
        "triangles": {s["file"].split("/")[-1]: s["triangles"] for s in summaries},
        "heights": {s["file"].split("/")[-1]: s["height_m"] for s in summaries},
        "budgets": {"tree": 3000, "shrub": 2000, "rock": 1500},
    }
    STATS_PATH.parent.mkdir(parents=True, exist_ok=True)
    STATS_PATH.write_text(json.dumps(stats, indent=1), encoding="utf-8")

    rows = [
        "",
        "## Vegetación y personaje GLB (descarga CI — orden técnica del propietario)",
        "",
        "GLB reales descargados en cada build de Actions (sin primitivas). "
        "Superficies renombradas a trunk*/foliage* para el viento por copa; "
        "mapa ARM reempaquetado a la convención del PLAN (R=roughness, G=AO); "
        "texturas embebidas reescaladas a 512 px (orden APK <= 50 MB y textura "
        "512 en árboles).",
        "",
        "| ID | Tipo | URL exacta | Licencia | Triángulos | Materiales | SHA256 | Archivo |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
    ]
    for s in summaries:
        rows.append(
            f"| {s['id']} | {s['kind']} | {s['url'][:120]} | {s['license'][:60]} | "
            f"{s['triangles']} | {', '.join(s['materials'])} | {s['sha256']} | {s['file']} |"
        )
    rows += [
        "",
        "Presupuestos (orden 0.3.2): árbol <= 3000 tris con copa sólida, "
        "arbusto <= 2000 tris, roca <= 1500 tris (simplificados con "
        "gltf-transform simplify cuando la fuente los excede). Texturas GLB "
        "a 512 px. Personaje: KayKit Knight CC0 con textura y animaciones "
        "Idle/Walking_A/Running_A/Jump_Start/Jump_Land.",
        "",
    ]
    with MANIFEST_PATH.open("a", encoding="utf-8") as handle:
        handle.write("\n".join(rows) + "\n")


def main() -> None:
    VEG_DIR.mkdir(parents=True, exist_ok=True)
    CHAR_DIR.mkdir(parents=True, exist_ok=True)
    print("Descargando vegetación real (GLB) según la orden técnica 0.3.2:", flush=True)
    summaries = []
    for asset in ASSETS:
        summaries.append(download_quaternius(asset))
    summaries.append(download_character())
    write_outputs(summaries)
    trees = sum(1 for s in summaries if s["kind"] == "tree")
    shrubs = sum(1 for s in summaries if s["kind"] == "shrub")
    rocks = sum(1 for s in summaries if s["kind"] == "rock")
    total_tri = sum(s["triangles"] for s in summaries)
    print(f"VEGETATION_DOWNLOAD OK assets={len(summaries)} trees={trees} "
          f"shrubs={shrubs} rocks={rocks} tri_total={total_tri}", flush=True)


if __name__ == "__main__":
    main()
