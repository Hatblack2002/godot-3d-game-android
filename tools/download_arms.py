#!/usr/bin/env python3
# ORDEN 0.7 punto 2 — brazos en primera persona: fp_arms.glb (DJMaasen).
#
# Fuente canonica: Sketchfab "FP arms" de DJMaasen (CC-BY 4.0)
#   https://sketchfab.com/3d-models/fp-arms-06ee1407117d4e5ab343becb4ee44bb6
#   (9860 caras, 60 huesos, 3 texturas PBR 4K, SIN animaciones)
# La API de descarga de Sketchfab exige sesion de usuario, asi que CI
# descarga el GLB ORIGINAL (sin tocar) desde un espejo publico de GitHub
# cuyo SHA256 se comprueba contra el manifiesto, y lo reproduce con
# gltf-transform FIJADO a la misma version que la vegetacion (4.5.1):
#   weld -> prune -> resize 1024 -> webp
# (SIN simplify: la geometria se conserva tris=9860). El resultado que
# usa el juego es assets/arms/fp_arms.glb; su SHA256 de salida tambien va
# en ASSETS_MANIFEST.md y debe coincidir byte a byte.
import hashlib
import shutil
import struct
import json
import subprocess
import sys
import urllib.request
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
ARMS_DIR = REPO_ROOT / "assets" / "arms"
OUT_GLB = ARMS_DIR / "fp_arms.glb"

MIRROR_URL = (
    "https://raw.githubusercontent.com/SimusDev/Multiplayer-Test-Fixed/"
    "main/Games/source_game/player/hands/fp_arms.glb"
)
MIRROR_SHA256 = "c6d49dff33cc3be9bcd073e7e6dfb02345fb301c3df2f220b646a50d4ee3a97c"
GLTF_TRANSFORM_VERSION = "4.5.1"


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def download_original(tmp: Path) -> Path:
    original = tmp / "fp_arms_original.glb"
    print("ARMS_DOWNLOAD url=%s" % MIRROR_URL)
    urllib.request.urlretrieve(MIRROR_URL, original)
    size = original.stat().st_size
    digest = sha256_of(original)
    print("ARMS_ORIGINAL sha256=%s size=%d" % (digest, size))
    if digest != MIRROR_SHA256:
        raise SystemExit(
            "FALLO: el GLB original del espejo no coincide con el manifiesto "
            "(sha256 %s != %s)" % (digest, MIRROR_SHA256)
        )
    return original


def gltf_transform(args: list) -> None:
    command = ["npx", "--yes", "@gltf-transform/cli@%s" % GLTF_TRANSFORM_VERSION] + args
    result = subprocess.run(command, capture_output=True, text=True)
    tail = (result.stdout + result.stderr).strip().splitlines()[-3:]
    print("ARMS_STEP %s -> %s" % (args[0], " | ".join(tail)))
    if result.returncode != 0:
        raise SystemExit("gltf-transform %s fallo: %s" % (args[0], tail))


def inspect_glb(path: Path) -> dict:
    data = path.read_bytes()
    if data[:4] != b"glTF":
        raise SystemExit("FALLO: %s no es un GLB valido" % path.name)
    chunk_len = struct.unpack("<I", data[12:16])[0]
    js = json.loads(data[20:20 + chunk_len])
    skins = js.get("skins", [])
    bones = len(skins[0].get("joints", [])) if skins else 0
    triangles = sum(
        js["accessors"][prim["indices"]]["count"] // 3
        for mesh in js.get("meshes", [])
        for prim in mesh.get("primitives", [])
    )
    return {
        "triangles": triangles,
        "bones": bones,
        "animations": len(js.get("animations", [])),
        "images": len(js.get("images", [])),
    }


def main() -> None:
    ARMS_DIR.mkdir(parents=True, exist_ok=True)
    tmp = Path("/tmp/fp_arms_pipeline")
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)

    original = download_original(tmp)
    staged = tmp / "fp_arms_out.glb"
    gltf_transform(["weld", str(original), str(tmp / "fp_arms_w.glb")])
    gltf_transform(["prune", str(tmp / "fp_arms_w.glb"), str(tmp / "fp_arms_p.glb")])
    gltf_transform([
        "resize", "--width", "1024", "--height", "1024",
        str(tmp / "fp_arms_p.glb"), str(tmp / "fp_arms_r.glb"),
    ])
    gltf_transform(["webp", str(tmp / "fp_arms_r.glb"), str(staged)])
    for junk in ("fp_arms_w.glb", "fp_arms_p.glb", "fp_arms_r.glb"):
        (tmp / junk).unlink(missing_ok=True)

    info = inspect_glb(staged)
    print("ARMS_INSPECT tris=%d bones=%d anims=%d images=%d" % (
        info["triangles"], info["bones"], info["animations"], info["images"]))
    if info["bones"] < 55:
        raise SystemExit("FALLO: el rig de brazos perdio huesos (%d)" % info["bones"])
    if info["animations"] != 0:
        raise SystemExit("FALLO: el GLB de brazos no debe traer animaciones")
    if info["images"] < 3:
        raise SystemExit("FALLO: faltan texturas PBR (%d de 3)" % info["images"])
    if info["triangles"] != 9860:
        raise SystemExit("FALLO: geometria alterada (%d != 9860 tris)" % info["triangles"])

    digest = sha256_of(staged)
    print("ARMS_FINAL sha256=%s size=%d" % (digest, staged.stat().st_size))
    shutil.copyfile(staged, OUT_GLB)
    print("ARMS_ASSET path=%s sha256=%s" % (OUT_GLB.relative_to(REPO_ROOT), digest))


if __name__ == "__main__":
    sys.exit(main())
