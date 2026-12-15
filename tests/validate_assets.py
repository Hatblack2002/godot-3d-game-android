#!/usr/bin/env python3
"""Reject visible primitive meshes and incomplete terrain PBR setup."""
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
terrain_path = ROOT / "scripts/terrain_world.gd"
if not terrain_path.exists():
    errors.append("Missing procedural terrain implementation")
else:
    terrain = terrain_path.read_text(encoding="utf-8")
    required = ("SurfaceTool.new()", "surface.commit()", "StandardMaterial3D.new()",
                "material.albedo_texture", "material.normal_enabled = true",
                "material.normal_texture", "material.roughness_texture", "material.cull_mode = BaseMaterial3D.CULL_DISABLED", "surface.set_normal")
    for token in required:
        if token not in terrain:
            errors.append(f"Terrain is missing required geometry/PBR feature: {token}")
    if any(name in terrain for name in forbidden):
        errors.append("Terrain script references a forbidden primitive mesh")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print(f"Asset checks passed: {len(scene_files)} scene/resource files scanned; no forbidden primitive meshes; procedural terrain uses mesh geometry with albedo, normal, and roughness textures.")
