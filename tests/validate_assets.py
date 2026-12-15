#!/usr/bin/env python3
"""Validate 1K photo maps, packed ORM and <=12 shader texture reads."""
from pathlib import Path
import hashlib, re, sys
from PIL import Image
ROOT = Path(__file__).resolve().parents[1]
errors = []
shader = (ROOT / "scripts/terrain_splat.gdshader").read_text()
terrain = (ROOT / "scripts/terrain_world.gd").read_text()
reads = len(re.findall(r"\btexture\s*\(", shader))
print(f"SHADER_TEXTURE_READ_CALLS={reads} LIMIT=12")
if reads > 12:
    errors.append(f"Shader texture read budget exceeded: {reads} > 12")
for token in ("grass_color", "soil_color", "rock_color", "grass_orm", "soil_orm", "rock_orm", "tri_sample", "slope > 0.34"):
    if token not in shader:
        errors.append(f"Shader missing {token}")
if "render_mode cull_back" not in shader:
    errors.append("Back-face culling is not restored")
if "fog_enabled = true" not in terrain:
    errors.append("Fog is not restored")
if "generate_tangents" in terrain or "UV" in terrain:
    errors.append("Terrain must not use tangents/UV as a patch")
for asset_id in ("Grass001", "Ground048", "Rock063"):
    for map_name in ("Color", "ORM"):
        path = ROOT / "assets/ambientcg" / asset_id / f"{asset_id}_{map_name}.jpg"
        if not path.is_file():
            errors.append(f"Missing {path.relative_to(ROOT)}")
            continue
        with Image.open(path) as im:
            if max(im.size) != 1024 or min(im.size) < 512:
                errors.append(f"Expected 1K map, got {im.size}: {path}")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        manifest = (ROOT / "ASSETS_MANIFEST.md").read_text()
        if path.relative_to(ROOT).as_posix() not in manifest or digest not in manifest:
            errors.append(f"Manifest SHA256 mismatch: {path}")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("PASS: 1K Color/ORM maps, SHA256 manifest, culling/fog and shader budget.")
