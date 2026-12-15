#!/usr/bin/env python3
"""Fail CI unless photographic 2K ambientCG maps are present and used."""
from pathlib import Path
import hashlib, re, sys
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
errors = []
forbidden = ("BoxMesh", "SphereMesh", "CapsuleMesh", "CylinderMesh", "PlaneMesh", "PrismMesh")
for path in list(ROOT.rglob("*.tscn")) + list(ROOT.rglob("*.tres")):
    if ".godot" in path.parts or "build" in path.parts:
        continue
    content = path.read_text(encoding="utf-8")
    for kind in forbidden:
        if re.search(r"\b" + re.escape(kind) + r"\b", content):
            errors.append(f"{path.relative_to(ROOT)}: forbidden primitive mesh {kind}")

terrain_path = ROOT / "scripts/terrain_world.gd"
shader_path = ROOT / "scripts/terrain_splat.gdshader"
if not terrain_path.exists() or not shader_path.exists():
    errors.append("Missing terrain implementation or splat shader")
else:
    terrain = terrain_path.read_text(encoding="utf-8")
    shader = shader_path.read_text(encoding="utf-8")
    if any(token in terrain + shader for token in ("NoiseTexture2D", "ImageTexture.create_from_image", "_make_albedo", "_make_normal", "_make_roughness")):
        errors.append("Procedurally generated terrain textures are forbidden")
    for token in ("tri_sample", "smoothstep", "grass_color", "soil_color", "rock_color", "grass_normal", "soil_normal", "rock_normal"):
        if token not in shader:
            errors.append(f"Triplanar splat shader missing {token}")
    if "material_override = _create_splat_material()" not in terrain:
        errors.append("Terrain is not assigned the real-texture splat shader")
    for asset_id in ("Grass001", "Ground048", "Rock063"):
        if asset_id not in terrain:
            errors.append(f"Terrain does not load {asset_id}")

manifest_path = ROOT / "ASSETS_MANIFEST.md"
if not manifest_path.exists():
    errors.append("Missing ASSETS_MANIFEST.md")
else:
    manifest = manifest_path.read_text(encoding="utf-8")
    for asset_id in ("Grass001", "Ground048", "Rock063"):
        if asset_id not in manifest:
            errors.append(f"Manifest missing asset ID {asset_id}")
        for map_name in ("Color", "NormalGL", "Roughness", "AmbientOcclusion"):
            path = ROOT / "assets" / "ambientcg" / asset_id / f"{asset_id}_{map_name}.jpg"
            if not path.is_file():
                errors.append(f"Missing texture {path.relative_to(ROOT)}")
                continue
            with Image.open(path) as image:
                if max(image.size) != 2048 or min(image.size) < 1024:
                    errors.append(f"Not a valid 2K-JPG texture for {path.relative_to(ROOT)}: {image.size}")
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if path.relative_to(ROOT).as_posix() not in manifest or digest not in manifest:
                errors.append(f"Manifest SHA256/path mismatch for {path.relative_to(ROOT)}")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("PASS: 12 real 2K PBR maps match manifest SHA256; terrain uses photographic triplanar grass/soil/rock; no procedural terrain textures.")
