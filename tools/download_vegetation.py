#!/usr/bin/env python3
"""Descarga vegetación y personaje reales (GLB) en CI — orden técnica del propietario.

Fuentes (todas verificadas por API antes del commit de esta herramienta):
- Poly Haven API (CC0): modelos fotogramétricos reales, sin primitivas.
  https://api.polyhaven.com/assets?t=models filtrado por tags tree/shrub/rock/boulder.
  Resolución de archivos: https://api.polyhaven.com/files/{slug} (entrada "gltf" 1k).
- Khronos glTF-Sample-Assets: CesiumMan.glb (CC-BY 4.0) como personaje humanoide
  animado (fallback estable autorizado por el propietario).

Pipeline por modelo Poly Haven:
  1. Descargar .gltf 1k + .bin + texturas (include del endpoint /files).
  2. Renombrar superficies/materiales a trunk*/foliage* (obligatorio para aplicar
     viento solo a la copa).
  3. Reempaquetar el mapa metallicRoughness (ARM de Poly Haven: R=AO, G=rough,
     B=metal) a la convención del PLAN: R=roughness, G=AO, B=metal.
  4. Empaquetar un GLB único (JSON + BIN + imágenes embebidas).
  5. Simplificar con gltf-transform simplify (npx) hasta el presupuesto de
     triángulos: árbol <= 6000, arbusto <= 2000, roca <= 1500.
  6. Verificar materiales/triángulos, calcular SHA256 y registrar el manifiesto.

Salidas: assets/vegetation/*.glb, assets/character/character.glb,
vegetation_stats.json (para los logs de runtime) y sección nueva en
ASSETS_MANIFEST.md (ID, URL exacta, licencia, SHA256, triángulos, materiales).

Idempotente: si el GLB ya existe (cache de Actions) se reutiliza y solo se
regeneran el manifiesto y el JSON de estadísticas.
"""
from pathlib import Path
import hashlib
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
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) godot-android-ci/0.4"}

POLY_HAVEN_LICENSE = ("CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ "
                      "(Poly Haven, via api.polyhaven.com)")
CESIUM_LICENSE = ("CC-BY 4.0 — https://creativecommons.org/licenses/by/4.0/ "
                  "Attribution: 'Cesium Man' by Cesium / glTF-Sample-Assets (Khronos Group)")
CESIUM_URL = ("https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/"
              "Models/CesiumMan/glTF-Binary/CesiumMan.glb")

# Mínimo exigido por el propietario: 2 árboles, 2 arbustos, 3 rocas.
ASSETS = [
    {"slug": "island_tree_01", "out": "tree_a.glb", "kind": "tree", "budget": 6000},
    {"slug": "island_tree_02", "out": "tree_b.glb", "kind": "tree", "budget": 6000},
    {"slug": "shrub_03", "out": "shrub_a.glb", "kind": "shrub", "budget": 2000},
    {"slug": "weed_plant_02", "out": "shrub_b.glb", "kind": "shrub", "budget": 2000},
    {"slug": "rock_07", "out": "rock_a.glb", "kind": "rock", "budget": 1500},
    {"slug": "rock_09", "out": "rock_b.glb", "kind": "rock", "budget": 1500},
    # boulder_01 se descartó empíricamente: su malla (66k tris) no simplifica por
    # debajo de ~50k incluso con weld+error 1.0; namaqualand_boulder_02
    # (fotogrametría real, ~1 m) simplifica limpio a <= 1500 tris.
    {"slug": "namaqualand_boulder_02", "out": "rock_c.glb", "kind": "rock", "budget": 1500},
]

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


def repack_orm_images(gltf: dict, images: dict[int, bytes]) -> int:
    """ARM de Poly Haven (R=AO, G=rough, B=metal) -> PLAN (R=rough, G=AO, B=metal).

    Devuelve el numero de imagenes reempaquetadas. Godot importa el GLB y
    asigna roughness_texture = este mapa; foliage_wind.gdshader lee .r como
    roughness y .g como AO siguiendo la convencion del PLAN.
    """
    from io import BytesIO

    from PIL import Image

    orm_texture_ids: set[int] = set()
    for material in gltf.get("materials", []):
        pbr = material.get("pbrMetallicRoughness", {})
        mrt = pbr.get("metallicRoughnessTexture")
        if mrt is not None:
            orm_texture_ids.add(mrt["index"])
    repacked = 0
    for texture_index in sorted(orm_texture_ids):
        texture = gltf.get("textures", [])[texture_index]
        image_index = texture.get("source")
        if image_index is None or image_index not in images:
            continue
        raw = images[image_index]
        with Image.open(BytesIO(raw)) as im:
            rgb = im.convert("RGB")
            channels = list(rgb.split())
            roughness = channels[1]  # G original = roughness
            occlusion = channels[0]  # R original = AO
            metallic = channels[2]
            packed = Image.merge("RGB", (roughness, occlusion, metallic))
            out = BytesIO()
            packed.save(out, "JPEG", quality=92, optimize=True)
        images[image_index] = out.getvalue()
        repacked += 1
    return repacked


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


def _summary_from_glb(asset: dict, gltf: dict, path: Path, url: str) -> dict:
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
        "license": POLY_HAVEN_LICENSE,
        "sha256": sha256(path.read_bytes()),
        "triangles": tris,
        "materials": names,
        "height_m": round(model_height(gltf), 2),
    }


def download_poly_haven(asset: dict) -> dict:
    slug = asset["slug"]
    out_path = VEG_DIR / asset["out"]
    files_url = f"https://api.polyhaven.com/files/{slug}"
    if out_path.is_file() and out_path.stat().st_size > 1024:
        gltf, _bin = parse_glb(out_path.read_bytes())
        print(f"  {slug}: reutilizando cache {out_path.name} "
              f"({count_triangles(gltf)} tris)", flush=True)
        return _summary_from_glb(asset, gltf, out_path, files_url)

    print(f"  {slug}: resolviendo https://api.polyhaven.com/files/{slug}", flush=True)
    files = json.loads(http_get(files_url))
    if "gltf" not in files:
        raise SystemExit(f"{slug}: la API de Poly Haven no ofrece gltf")
    entry = files["gltf"]["1k"]["gltf"]
    gltf_bytes = http_get(entry["url"])
    gltf = json.loads(gltf_bytes)
    include = entry.get("include", {})

    # Binario del buffer principal.
    bin_data = b""
    for buffer in gltf.get("buffers", []):
        uri = buffer.get("uri")
        if uri:
            base = entry["url"].rsplit("/", 1)[0]
            bin_data += http_get(f"{base}/{uri}")
    images: dict[int, bytes] = {}
    for image_index, image in enumerate(gltf.get("images", [])):
        uri = image.get("uri")
        if not uri:
            continue
        key = f"textures/{Path(uri).name}"
        if key in include:
            images[image_index] = http_get(include[key]["url"])
        else:
            base = entry["url"].rsplit("/", 1)[0]
            images[image_index] = http_get(f"{base}/{uri}")

    print(f"  {slug}: gltf={len(gltf_bytes)//1024}KB bin={len(bin_data)//1024}KB "
          f"texturas={sum(len(v) for v in images.values())//1024}KB", flush=True)
    before = material_names(gltf)
    rename_materials(gltf, asset["kind"])
    repacked = repack_orm_images(gltf, images)
    print(f"  {slug}: materiales {before} -> {material_names(gltf)}; "
          f"mapas ORM reempaquetados={repacked}", flush=True)

    glb = pack_glb(gltf, bin_data, images)
    out_path.write_bytes(glb)
    tris = simplify_glb(out_path, asset["budget"])
    gltf_final, _ = parse_glb(out_path.read_bytes())
    print(f"  {slug}: GLB final {out_path.stat().st_size // 1024}KB, {tris} tris, "
          f"materiales {material_names(gltf_final)}", flush=True)
    return _summary_from_glb(asset, gltf_final, out_path, files_url)


def download_character() -> dict:
    out_path = CHAR_DIR / "character.glb"
    if not (out_path.is_file() and out_path.stat().st_size > 1024):
        CHAR_DIR.mkdir(parents=True, exist_ok=True)
        data = http_get(CESIUM_URL)
        out_path.write_bytes(data)
        print(f"  CesiumMan: {len(data) // 1024}KB descargado", flush=True)
    gltf, _ = parse_glb(out_path.read_bytes())
    animations = len(gltf.get("animations", []))
    if animations < 1:
        raise SystemExit("CesiumMan.glb sin animaciones")
    return {
        "id": "CesiumMan",
        "kind": "character",
        "file": "assets/character/character.glb",
        "url": CESIUM_URL,
        "license": CESIUM_LICENSE,
        "sha256": sha256(out_path.read_bytes()),
        "triangles": count_triangles(gltf),
        "materials": material_names(gltf),
        "height_m": round(model_height(gltf), 2),
        "animations": animations,
    }


def write_outputs(summaries: list[dict]) -> None:
    stats = {
        "TREE_MODELS": "real",
        "trees": sum(1 for s in summaries if s["kind"] == "tree"),
        "shrubs": sum(1 for s in summaries if s["kind"] == "shrub"),
        "rocks": sum(1 for s in summaries if s["kind"] == "rock"),
        "triangles": {s["file"].split("/")[-1]: s["triangles"] for s in summaries},
        "heights": {s["file"].split("/")[-1]: s["height_m"] for s in summaries},
        "budgets": {"tree": 6000, "shrub": 2000, "rock": 1500},
    }
    STATS_PATH.parent.mkdir(parents=True, exist_ok=True)
    STATS_PATH.write_text(json.dumps(stats, indent=1), encoding="utf-8")

    rows = [
        "",
        "## Vegetación y personaje GLB (descarga CI — orden técnica del propietario)",
        "",
        "GLB reales descargados en cada build de Actions (sin primitivas). "
        "Superficies renombradas a trunk*/foliage* para el viento por copa; "
        "mapa ARM reempaquetado a la convención del PLAN (R=roughness, G=AO).",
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
        "Presupuestos: árbol <= 6000 tris, arbusto <= 2000 tris, roca <= 1500 tris "
        "(simplificados con gltf-transform simplify cuando la fuente los excede).",
        "",
    ]
    with MANIFEST_PATH.open("a", encoding="utf-8") as handle:
        handle.write("\n".join(rows) + "\n")


def main() -> None:
    VEG_DIR.mkdir(parents=True, exist_ok=True)
    CHAR_DIR.mkdir(parents=True, exist_ok=True)
    print("Descargando vegetación real (GLB) según la orden técnica:", flush=True)
    summaries = []
    for asset in ASSETS:
        summaries.append(download_poly_haven(asset))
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
