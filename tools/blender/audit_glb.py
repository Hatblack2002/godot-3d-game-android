import bpy
import json
import os
import sys

def arg_value(flag, default=None):
    args = sys.argv
    if flag not in args:
        return default
    i = args.index(flag) + 1
    return args[i] if i < len(args) else default

model_arg = arg_value("--model")
report_arg = arg_value("--report", "asset-audit.json")
if not model_arg:
    raise SystemExit("Usage: blender --background --python audit_glb.py -- --model file.glb --report report.json")
model_path = os.path.abspath(model_arg)
report_path = os.path.abspath(report_arg)
if not os.path.isfile(model_path):
    raise SystemExit("MODEL_NOT_FOUND: " + model_path)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=model_path)
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
materials = []
images = set()
mesh_report = []
issues = []
warnings = []

if not meshes:
    issues.append("No mesh objects found")

for obj in meshes:
    uv_names = [uv.name for uv in obj.data.uv_layers]
    assigned = [slot.material for slot in obj.material_slots if slot.material]
    if not uv_names:
        issues.append("Mesh has no UV map: " + obj.name)
    if not assigned:
        issues.append("Mesh has no assigned material: " + obj.name)
    mesh_report.append({
        "name": obj.name,
        "vertices": len(obj.data.vertices),
        "polygons": len(obj.data.polygons),
        "uv_maps": uv_names,
        "materials": [m.name for m in assigned]
    })

used_materials = {slot.material for obj in meshes for slot in obj.material_slots if slot.material}
for mat in used_materials:
    record = {"name": mat.name, "maps": {}, "images": []}
    if not mat.use_nodes or not mat.node_tree:
        issues.append("Material has no node graph: " + mat.name)
        materials.append(record)
        continue

    principled = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if principled is None:
        issues.append("Material has no Principled BSDF: " + mat.name)
    else:
        for socket_name, role in [
            ("Base Color", "base_color"),
            ("Roughness", "roughness"),
            ("Metallic", "metallic"),
            ("Normal", "normal")
        ]:
            socket = principled.inputs.get(socket_name)
            connected = False
            if socket:
                for link in socket.links:
                    source = link.from_node
                    if source.type == "TEX_IMAGE":
                        connected = True
                    elif source.type in {"NORMAL_MAP", "BUMP"}:
                        connected = any(
                            upstream.from_node.type == "TEX_IMAGE"
                            for upstream in source.inputs["Color"].links
                        )
            record["maps"][role] = connected

        if not record["maps"].get("base_color"):
            issues.append("Missing Base Color image connection: " + mat.name)
        if not record["maps"].get("normal"):
            issues.append("Missing Normal map connection: " + mat.name)
        if not record["maps"].get("roughness"):
            warnings.append("No Roughness texture connection; scalar value may be intentional: " + mat.name)
        if not record["maps"].get("metallic"):
            warnings.append("No Metallic texture connection; scalar value may be intentional: " + mat.name)

    for node in mat.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image:
            images.add(node.image)
            record["images"].append(node.image.name)
    materials.append(record)

image_report = []
for image in images:
    packed = image.packed_file is not None
    external = bool(image.filepath and os.path.exists(bpy.path.abspath(image.filepath)))
    image_report.append({
        "name": image.name,
        "width": image.size[0],
        "height": image.size[1],
        "packed": packed,
        "external_file_exists": external
    })
    if not packed and not external:
        issues.append("Texture is neither packed nor available: " + image.name)
    if image.size[0] > 2048 or image.size[1] > 2048:
        warnings.append("Texture exceeds 2K mobile target: " + image.name)

report = {
    "model": os.path.basename(model_path),
    "file_bytes": os.path.getsize(model_path),
    "mesh_count": len(meshes),
    "material_count": len(materials),
    "texture_count": len(images),
    "meshes": mesh_report,
    "materials": materials,
    "textures": image_report,
    "issues": issues,
    "warnings": warnings,
    "passed": len(issues) == 0
}
os.makedirs(os.path.dirname(report_path) or ".", exist_ok=True)
with open(report_path, "w", encoding="utf-8") as f:
    json.dump(report, f, indent=2, ensure_ascii=False)

print("[SET_TEXTURE] " + json.dumps({
    "model": report["model"],
    "meshes": report["mesh_count"],
    "materials": report["material_count"],
    "textures": report["texture_count"],
    "issues": len(issues),
    "warnings": len(warnings),
    "passed": report["passed"]
}, ensure_ascii=False))
for item in issues:
    print("ERROR: " + item)
for item in warnings:
    print("WARNING: " + item)
if issues:
    raise SystemExit(1)
