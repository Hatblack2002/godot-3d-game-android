#!/usr/bin/env python3
"""Descarga aves 3D riggeadas con animaciones glTF reales para Godot 4.8."""
from __future__ import annotations
import hashlib, json, struct, time, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIRDS = {
    "crow.glb": "https://vinish-models.pages.dev/birds/crow.glb",
    "house_sparrow.glb": "https://vinish-models.pages.dev/birds/house-sparrow.glb",
}
REQUIRED = {"Idle", "Fly", "Glide", "Peck", "Call"}

def download(url: str) -> bytes:
    last = None
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "ValleAbierto-Godot-CI/1.0"})
            with urllib.request.urlopen(req, timeout=120) as response:
                data = response.read()
            if len(data) < 1024:
                raise ValueError(f"respuesta demasiado pequeña: {len(data)} bytes")
            return data
        except Exception as exc:
            last = exc
            print(f"AVE_DOWNLOAD_RETRY attempt={attempt + 1} url={url} error={exc}", flush=True)
            time.sleep(2 ** attempt)
    raise SystemExit(f"No se pudo descargar {url}: {last}")

def inspect(data: bytes) -> dict:
    if len(data) < 20:
        raise ValueError("GLB truncado")
    magic, version, total = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2 or total != len(data):
        raise ValueError(f"cabecera GLB inválida magic={magic!r} version={version} total={total} bytes={len(data)}")
    chunk_len, chunk_type = struct.unpack_from("<I4s", data, 12)
    if chunk_type != b"JSON":
        raise ValueError("primer chunk GLB no es JSON")
    gltf = json.loads(data[20:20 + chunk_len].decode("utf-8"))
    names = [a.get("name", "") for a in gltf.get("animations", [])]
    missing = REQUIRED - set(names)
    if missing or not ({"Walk", "Hop"} & set(names)):
        raise ValueError(f"clips ausentes {sorted(missing)} o locomoción Walk/Hop; encontrados={names}")
    bones = len(gltf.get("skins", [{}])[0].get("joints", [])) if gltf.get("skins") else 0
    if bones < 20:
        raise ValueError(f"ave sin rig articulado suficiente: {bones} huesos")
    tris = sum(gltf.get("accessors", [])[p["indices"]]["count"] // 3
               for m in gltf.get("meshes", []) for p in m.get("primitives", [])
               if p.get("mode", 4) == 4 and "indices" in p)
    return {"animations": names, "bones": bones, "triangles": tris,
            "images": len(gltf.get("images", []))}

def main() -> None:
    out_dir = ROOT / "assets/birds"
    out_dir.mkdir(parents=True, exist_ok=True)
    manifest = ROOT / "ASSETS_MANIFEST.md"
    additions = ["\n## Aves riggeadas y animadas — Vinish.Dev (CC BY 4.0)\n",
                 "Descarga directa de GLB glTF 2.0; modelos a escala real, rig completo y clips Idle/Walk/Peck/Call/Fly/Glide. Se conserva la geometría y las texturas originales. Atribución requerida: Vinish.Dev, https://vinish.dev/free-3d-models/birds, CC BY 4.0.\n"]
    for filename, url in BIRDS.items():
        data = download(url)
        info = inspect(data)
        path = out_dir / filename
        path.write_bytes(data)
        digest = hashlib.sha256(data).hexdigest()
        additions += [f"\n- File: assets/birds/{filename}\n",
                      f"- ID: {filename.removesuffix('.glb')} — Vinish.Dev animated bird\n",
                      f"- URL: {url}\n",
                      "- License: CC BY 4.0 — https://creativecommons.org/licenses/by/4.0/\n",
                      f"- Geometry: {info['triangles']} triangles; rig: {info['bones']} bones; textures: {info['images']}\n",
                      f"- Animations: {', '.join(info['animations'])}\n",
                      f"- SHA256: {digest}\n"]
        print(f"ANIMATED_BIRD_OK file={filename} bytes={len(data)} triangles={info['triangles']} bones={info['bones']} clips={len(info['animations'])} sha256={digest}", flush=True)
    with manifest.open("a", encoding="utf-8") as handle:
        handle.write("".join(additions))
    print("ANIMATED_BIRDS_DOWNLOAD_OK count=%d" % len(BIRDS), flush=True)

if __name__ == "__main__":
    main()
