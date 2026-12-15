#!/usr/bin/env python3
"""Static safety checks for visible Godot scene resources."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
scene_files = list(ROOT.rglob("*.tscn")) + list(ROOT.rglob("*.tres"))
forbidden = ("BoxMesh", "SphereMesh", "CapsuleMesh", "CylinderMesh", "PlaneMesh", "PrismMesh")
errors = []

for path in scene_files:
    if ".godot" in path.parts or "build" in path.parts:
        continue
    content = path.read_text(encoding="utf-8")
    for mesh_type in forbidden:
        if re.search(r"\b" + re.escape(mesh_type) + r"\b", content):
            errors.append(f"{path.relative_to(ROOT)}: forbidden primitive mesh {mesh_type}")

    # Each explicit StandardMaterial3D resource must define all required PBR channels.
    blocks = re.findall(
        r'(?ms)^\[(?:sub_)?resource[^\]]*type="StandardMaterial3D"[^\]]*\](.*?)(?=^\[|\Z)',
        content,
    )
    for index, block in enumerate(blocks, 1):
        has_albedo = "albedo_texture" in block or "albedo_color" in block
        has_normal = re.search(r"normal_enabled\s*=\s*true", block) and "normal_texture" in block
        has_roughness = re.search(r"roughness\s*=", block)
        if not (has_albedo and has_normal and has_roughness):
            errors.append(
                f"{path.relative_to(ROOT)} material #{index}: requires albedo, enabled normal map, and roughness"
            )

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print(f"Asset checks passed: {len(scene_files)} scene/resource files scanned; no primitive meshes; all declared StandardMaterial3D resources satisfy PBR requirements.")
