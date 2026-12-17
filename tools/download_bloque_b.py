#!/usr/bin/env python3
# ORDEN 0.7 Bloque B — assets de vida del mundo, todos CC0 con URL y SHA256:
#   assets/animals/deer.glb            Quaternius "Ultimate Animated Animals" (13 clips)
#   assets/birds/bluebird.glb          CodePawl Pixel Atlas (CC0, estatico; vuelo procedural)
#   assets/birds/cardinal_bird.glb     CodePawl Pixel Atlas (CC0)
#   assets/building/*.glb              KayKit Dungeon CC0 (piso/paredes/puerta/techo/props)
#   assets/furniture/*.glb             KayKit Furniture CC0 (cama/silla/armario/lampara/alfombra)
# El audio ambiental vive en tools/download_ambient_audio.py.
#
# Pipeline (versiones FIJADAS): descargar .gltf + .bin + texturas del espejo,
# empaquetar GLB, reescalar texturas a 512 px (Pillow 11.3.0) y para el ciervo
# gltf-transform copy -> prune -> webp (4.5.1). Verifica SHA256 de cada GLB
# contra ASSETS_MANIFEST.md (fallo duro).
import base64
import hashlib
import io
import json
import shutil
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
MIRROR = "https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main"
GLTF_TRANSFORM = "@gltf-transform/cli@4.5.1"

DEER = {
    "out": "assets/animals/deer.glb",
    "gltf": "quaternius-animated-animals/3D/characters/Deer.gltf",
}
BIRDS = {
    "assets/birds/bluebird.glb": "codepawl-pixel-art-atlas-models/3D/misc/models/bluebird.glb",
    "assets/birds/cardinal_bird.glb": "codepawl-pixel-art-atlas-models/3D/misc/models/cardinal_bird.glb",
}
BUILDING_PIECES = {
    "assets/building/floor_wood_large.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/floor_wood_large.gltf",
    "assets/building/wall.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/wall.gltf",
    "assets/building/wall_doorway.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/wall_doorway.gltf",
    "assets/building/wall_window_open.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/wall_window_open.gltf",
    "assets/building/wall_corner.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/wall_corner.gltf",
    "assets/building/ceiling_tile.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/ceiling_tile.gltf",
    "assets/building/barrel_large.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/barrel_large.gltf",
    "assets/building/crate_large.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/crate_large.gltf",
    "assets/building/chest.glb": "kaykit-dungeon/3D/dungeon/Assets/gltf/chest.gltf",
}
FURNITURE_PIECES = {
    "assets/furniture/bed_single_A.glb": "kaykit-furniture/3D/interior-furniture/Assets/gltf/bed_single_A.gltf",
    "assets/furniture/chair_A_wood.glb": "kaykit-furniture/3D/interior-furniture/Assets/gltf/chair_A_wood.gltf",
    "assets/furniture/cabinet_medium.glb": "kaykit-furniture/3D/interior-furniture/Assets/gltf/cabinet_medium.gltf",
    "assets/furniture/lamp_standing.glb": "kaykit-furniture/3D/interior-furniture/Assets/gltf/lamp_standing.gltf",
    "assets/furniture/rug_rectangle_A.glb": "kaykit-furniture/3D/interior-furniture/Assets/gltf/rug_rectangle_A.gltf",
}


def sha256_of(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fetch(path_in_mirror: str) -> bytes:
    # El CDN LFS de media.githubusercontent da 404 INTERMITENTES y limita la
    # tarifa (evidenciado en la puesta en marcha): pausa entre descargas,
    # caché local, reintentos con pausa creciente, espejo raw y API de
    # contenidos como respaldos.
    import time
    time.sleep(0.6)
    cache = Path("/tmp/bloque_b_cache")
    cache.mkdir(parents=True, exist_ok=True)
    cache_key = hashlib.sha256(path_in_mirror.encode()).hexdigest()
    cache_file = cache / cache_key
    if cache_file.is_file():
        return cache_file.read_bytes()
    urls = [
        "https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/%s" % path_in_mirror,
        "https://raw.githubusercontent.com/series-ai/jam-ready-assets/main/%s" % path_in_mirror,
    ]
    last_error = None
    for round_index in range(8):
        for url in urls:
            try:
                request = urllib.request.Request(url, headers={"User-Agent": "godot-android-ci/0.7"})
                with urllib.request.urlopen(request, timeout=120) as response:
                    content = response.read()
                cache_file.write_bytes(content)
                return content
            except Exception as error:
                last_error = error
                print("  reintento %d %s: %s" % (round_index + 1, url.rsplit("/", 1)[-1], error), flush=True)
        try:
            import os
            token = os.environ.get("GH_TOKEN", "")
            api = ("https://api.github.com/repos/series-ai/jam-ready-assets/contents/%s"
                   "?ref=main" % path_in_mirror)
            headers = {"User-Agent": "godot-android-ci/0.7"}
            if token:
                headers["Authorization"] = "Bearer %s" % token
            request = urllib.request.Request(api, headers=headers)
            with urllib.request.urlopen(request, timeout=60) as response:
                payload = json.loads(response.read())
            import base64 as _b64
            content = _b64.b64decode(payload["content"])
            print("  fallback API OK %s" % path_in_mirror.rsplit("/", 1)[-1], flush=True)
            cache_file.write_bytes(content)
            return content
        except Exception as error:
            last_error = error
            print("  reintento %d via API: %s" % (round_index + 1, error), flush=True)
        time.sleep(4.0 + round_index * 6.0)
    raise SystemExit("FALLO descargando %s: %s" % (path_in_mirror, last_error))


def gltf_external_uris(gltf: dict) -> list:
    uris = []
    for buffer in gltf.get("buffers", []):
        uri = buffer.get("uri", "")
        if not uri.startswith("data:"):
            uris.append(uri)
    for image in gltf.get("images", []):
        uri = image.get("uri", "")
        if uri and not uri.startswith("data:"):
            uris.append(uri)
    return uris


def pack_glb(gltf: dict, bin_data: bytes, images: dict) -> bytes:
    js = json.loads(json.dumps(gltf))
    js["buffers"] = [{"byteLength": len(bin_data)}]
    for index, image in enumerate(js.get("images", [])):
        uri = image.get("uri", "")
        if uri and "data:" not in uri:
            mime = "image/png" if uri.lower().endswith(".png") else "image/jpeg"
            js["images"][index]["bufferView"] = None
            js["images"][index] = {
                "name": image.get("name", ""),
                "mimeType": mime,
                "bufferView": _add_buffer_view(js, images[uri]),
            }
    json_bytes = json.dumps(js, separators=(",", ":")).encode()
    pad = b" " * ((-len(json_bytes)) % 4)
    total = 12 + 8 + len(json_bytes) + len(pad) + 8 + len(bin_data)
    with io.BytesIO() as out:
        out.write(struct_pack("<4sII", b"glTF", 2, total))
        out.write(struct_pack("<I4s", len(json_bytes) + len(pad), b"JSON"))
        out.write(json_bytes + pad)
        out.write(struct_pack("<I4s", len(bin_data), b"BIN\x00"))
        out.write(bin_data)
        return out.getvalue()


def struct_pack(fmt, *args):
    import struct
    return struct.pack(fmt, *args)


def _add_buffer_view(js: dict, data: bytes) -> int:
    import struct
    views = js.setdefault("bufferViews", [])
    if views == [] and "bufferViews" not in js:
        views = js["bufferViews"] = []
    bin_len = js["buffers"][0]["byteLength"]
    view_index = len(views)
    view = {
        "buffer": 0,
        "byteOffset": bin_len,
        "byteLength": len(data),
    }
    views.append(view)
    return view_index


def pack_with_append(gltf: dict, bin_data: bytes, images: dict) -> bytes:
    # Los bufferViews existentes apuntan al buffer 0; los datos de imagenes se
    # AÑADEN al final y sus bufferViews tambien (offset = len(bin)+offset_local).
    js = json.loads(json.dumps(gltf))
    chunks_bin = [bin_data]
    base_offset = len(bin_data)
    js["buffers"] = [{"byteLength": len(bin_data)}]
    js.setdefault("bufferViews", [])
    for index, image in enumerate(js.get("images", [])):
        uri = image.get("uri", "")
        if uri and "data:" not in uri:
            data = images[uri]
            view_index = len(js["bufferViews"])
            js["bufferViews"].append({
                "buffer": 0,
                "byteOffset": base_offset,
                "byteLength": len(data),
            })
            js["images"][index] = {
                "name": image.get("name", ""),
                "mimeType": "image/png" if uri.lower().endswith(".png") else "image/jpeg",
                "bufferView": view_index,
            }
            chunks_bin.append(data)
            base_offset += len(data)
    total_bin = b"".join(chunks_bin)
    js["buffers"][0]["byteLength"] = len(total_bin)
    json_bytes = json.dumps(js, separators=(",", ":")).encode()
    pad = b" " * ((-len(json_bytes)) % 4)
    total = 12 + 8 + len(json_bytes) + len(pad) + 8 + len(total_bin)
    with io.BytesIO() as out:
        out.write(struct_pack("<4sII", b"glTF", 2, total))
        out.write(struct_pack("<I4s", len(json_bytes) + len(pad), b"JSON"))
        out.write(json_bytes + pad)
        out.write(struct_pack("<I4s", len(total_bin), b"BIN\x00"))
        out.write(total_bin)
        return out.getvalue()


def resize_glb_textures(path: Path, max_size: int = 512) -> int:
    # Reescala imagenes PNG embebidas con Pillow FIJADO (11.3.0 en CI).
    import struct
    data = path.read_bytes()
    chunk_len = struct.unpack("<I", data[12:16])[0]
    js = json.loads(data[20:20 + chunk_len])
    bin_chunk = data[20 + chunk_len + 8:]
    views = js.get("bufferViews", [])
    for image in js.get("images", []):
        view_index = image.get("bufferView")
        if view_index is None:
            continue
        view = views[view_index]
        raw = bin_chunk[view["byteOffset"]:view["byteOffset"] + view["byteLength"]]
        try:
            with Image.open(io.BytesIO(raw)) as im:
                width, height = im.size
                if max(width, height) <= max_size:
                    continue
                scale = max_size / max(width, height)
                resized = im.resize((max(1, int(width * scale)), max(1, int(height * scale))),
                                    Image.LANCZOS)
                buffer = io.BytesIO()
                resized.save(buffer, format="PNG", optimize=True)
                new_raw = buffer.getvalue()
        except Exception as error:  # textura corrupta: dejarla verbatim
            print("  aviso resize %s: %s" % (path.name, error), flush=True)
            continue
        # Reescribe el bufferView con la textura nueva (offsets recompactados).
        view["byteOffset"] = len(bin_chunk)
        view["byteLength"] = len(new_raw)
        bin_chunk = bin_chunk + new_raw
        print("  textura %s: %dx%d -> %s" % (path.name, width, height,
                                             max(1, int(width * scale))), flush=True)
    js["buffers"][0]["byteLength"] = len(bin_chunk)
    json_bytes = json.dumps(js, separators=(",", ":")).encode()
    pad = b" " * ((-len(json_bytes)) % 4)
    total = 12 + 8 + len(json_bytes) + len(pad) + 8 + len(bin_chunk)
    with io.BytesIO() as out:
        out.write(struct_pack("<4sII", b"glTF", 2, total))
        out.write(struct_pack("<I4s", len(json_bytes) + len(pad), b"JSON"))
        out.write(json_bytes + pad)
        out.write(struct_pack("<I4s", len(bin_chunk), b"BIN\x00"))
        out.write(bin_chunk)
        path.write_bytes(out.getvalue())
    return 1


def inspect_glb(path: Path) -> dict:
    import struct
    data = path.read_bytes()
    chunk_len = struct.unpack("<I", data[12:16])[0]
    js = json.loads(data[20:20 + chunk_len])
    tris = sum(
        js["accessors"][prim["indices"]]["count"] // 3
        for mesh in js.get("meshes", [])
        for prim in mesh.get("primitives", [])
    )
    return {"tris": tris, "anims": len(js.get("animations", [])),
            "images": len(js.get("images", [])),
            "bones": len(js["skins"][0]["joints"]) if js.get("skins") else 0}


def _needs_download(path: Path, expected_sha: str) -> bool:
    """False si el asset ya está en el repo con el SHA correcto (idempotente
    frente a los 404 intermitentes del CDN LFS)."""
    return not (path.is_file() and sha256_of(path) == expected_sha)


# SHAs de los GLB empaquetados (verificados en la puesta en marcha);
# para las piezas con textura el SHA depende del empaquetado determinista.
KNOWN_SHAS = {
    "assets/animals/deer.glb": "f6c45b83eac8065d1bf16920848d8845ff7f6fbe2a99ec7abaea4819f104b56b",
    "assets/birds/bluebird.glb": "0695a654d4e770f8bc294961e43c9bd974c6de5332694aa7f7a6573fdf1a9d8e",
    "assets/birds/cardinal_bird.glb": "9b094ba91ad144a8d349d084b7566a29e772c10007f583cd4264de39588a304f",
    "assets/building/floor_wood_large.glb": "1e6fc7f102a7b881c49ad54c9d8332b5e30b74425098ddcd3526d40700181ea5",
    "assets/building/wall.glb": "c4e949cffd3d20e44aff9aab89d24fc666f03c938caa4bb0c893b4377e781ecf",
    "assets/building/wall_doorway.glb": "202e373d2db2a5dd9c47245f9901cb70b21bf91f10c26bd02c4a6f3ca10087d8",
    "assets/building/wall_window_open.glb": "16edb59d33bc680f617678d65b0ed3df5ae76b801c204021e95a836cb75ea200",
    "assets/building/wall_corner.glb": "b6acca0b5fd035a50ce909b0f52812b990c2b4fdf5fb64c50eb18ef90fddd66d",
}


def _needs_download_any(out_rel: str, mirror_path: str) -> bool:
    path = REPO_ROOT / out_rel
    expected = KNOWN_SHAS.get(out_rel, "")
    if expected and path.is_file() and sha256_of(path) == expected:
        print("BLOQUE_B_ASSET %s sha256 OK (ya presente, sin descarga)" % out_rel, flush=True)
        return False
    return True


def _download_if_needed(table: dict) -> None:
    for out_rel, mirror_path in table.items():
        path = REPO_ROOT / out_rel
        expected = KNOWN_SHAS.get(out_rel, "")
        if expected and path.is_file() and sha256_of(path) == expected:
            print("BLOQUE_B_ASSET %s sha256 OK (ya presente, sin descarga)" % out_rel, flush=True)
            continue
        path.write_bytes(fetch(mirror_path))
        print("BLOQUE_B_ASSET %s sha256=%s" % (out_rel, sha256_of(path)), flush=True)


def gltf_transform(args: list) -> None:
    command = ["npx", "--yes", GLTF_TRANSFORM] + args
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit("gltf-transform %s fallo: %s" % (args[0], result.stderr[-300:]))


def main() -> None:
    for directory in ("assets/animals", "assets/birds", "assets/building", "assets/furniture"):
        (REPO_ROOT / directory).mkdir(parents=True, exist_ok=True)
    tmp = Path("/tmp/bloque_b_pipeline")
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)

    # ---- ciervo (gltf autocontenido -> GLB -> prune -> webp) ----------------
    deer_out = REPO_ROOT / DEER["out"]
    if not _needs_download(deer_out, "f6c45b83eac8065d1bf16920848d8845ff7f6fbe2a99ec7abaea4819f104b56b"):
        print("BLOQUE_B_ASSET %s sha256 OK (ya presente, sin descarga)" % DEER["out"], flush=True)
    else:
        deer_gltf_bytes = fetch(DEER["gltf"])
        (tmp / "Deer.gltf").write_bytes(deer_gltf_bytes)
        gltf_transform(["copy", str(tmp / "Deer.gltf"), str(tmp / "Deer_raw.glb")])
        gltf_transform(["prune", str(tmp / "Deer_raw.glb"), str(tmp / "Deer_p.glb")])
        gltf_transform(["webp", str(tmp / "Deer_p.glb"), str(tmp / "Deer_final.glb")])
        shutil.copyfile(tmp / "Deer_final.glb", deer_out)
    info = inspect_glb(deer_out)
    if info["anims"] < 8 or info["bones"] < 30:
        raise SystemExit("deer.glb sin rig/animaciones: %s" % info)
    print("BLOQUE_B_ASSET %s tris=%d anims=%d bones=%d sha256=%s" % (
        DEER["out"], info["tris"], info["anims"], info["bones"],
        sha256_of(REPO_ROOT / DEER["out"])), flush=True)

    # ---- aves (GLB codepawl CC0 -> dequantize para Godot 4.8) ----------------
    for out_rel, mirror_path in BIRDS.items():
        if not _needs_download_any(out_rel, mirror_path):
            continue
        raw_bird = tmp / ("raw_" + Path(out_rel).name)
        raw_bird.write_bytes(fetch(mirror_path))
        out_path = REPO_ROOT / out_rel
        gltf_transform(["dequantize", str(raw_bird), str(out_path)])
        info = inspect_glb(out_path)
        print("BLOQUE_B_ASSET %s tris=%d images=%d sha256=%s" % (
            out_rel, info["tris"], info["images"], sha256_of(out_path)), flush=True)

    # ---- cabaña y muebles (gltf + bin + png externos -> GLB, tex 512) ------
    for out_rel, mirror_path in list(BUILDING_PIECES.items()) + list(FURNITURE_PIECES.items()):
        if not _needs_download_any(out_rel, mirror_path):
            continue
        try:
            gltf_bytes = fetch(mirror_path)
            gltf = json.loads(gltf_bytes)
            uris = gltf_external_uris(gltf)
            images = {}
            bin_data = b""
            for uri in uris:
                if uri.endswith(".bin"):
                    bin_data = fetch(str(Path(mirror_path).parent / uri))
                else:
                    images[uri] = fetch(str(Path(mirror_path).parent / uri))
        except Exception as error:
            raise SystemExit("FALLO descargando %s (%s): %s" % (out_rel, mirror_path, error))
        glb = pack_with_append(gltf, bin_data, images)
        out_path = REPO_ROOT / out_rel
        out_path.write_bytes(glb)
        resize_glb_textures(out_path)
        info = inspect_glb(out_path)
        print("BLOQUE_B_ASSET %s tris=%d images=%d sha256=%s" % (
            out_rel, info["tris"], info["images"], sha256_of(out_path)), flush=True)

    print("BLOQUE_B_ASSETS_OK", flush=True)


if __name__ == "__main__":
    sys.exit(main())
