import bpy
import os
import sys

def report(message):
    print("[SET_TEXTURE] " + message)

args = sys.argv
try:
    output_index = args.index("--") + 1
    glb_path = os.path.abspath(args[output_index])
except (ValueError, IndexError):
    raise SystemExit("Usage: blender --background --python validate_glb.py -- path/to/model.glb")

if not os.path.isfile(glb_path):
    raise SystemExit("GLB not found: " + glb_path)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb_path)

meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
if not meshes:
    raise SystemExit("FAIL: no mesh objects found")

materials = set()
image_nodes = set()
uv_meshes = 0
for obj in meshes:
    if obj.data.uv_layers:
        uv_meshes += 1
    for slot in obj.material_slots:
        if slot.material:
            materials.add(slot.material)
            if slot.material.use_nodes and slot.material.node_tree:
                for node in slot.material.node_tree.nodes:
                    if node.type == "TEX_IMAGE" and node.image:
                        image_nodes.add(node.image)

report("Mesh objects: %d" % len(meshes))
report("Materials assigned: %d" % len(materials))
report("Meshes with UV maps: %d/%d" % (uv_meshes, len(meshes)))
report("Image textures referenced: %d" % len(image_nodes))
report("GLB bytes: %d" % os.path.getsize(glb_path))

if uv_meshes == 0:
    raise SystemExit("FAIL: no mesh has UV coordinates")
if not materials:
    raise SystemExit("FAIL: no materials are assigned")
if not image_nodes:
    report("WARNING: no image textures found; procedural or flat materials may still be present")

missing = [img.name for img in image_nodes if img.packed_file is None and not img.filepath]
if missing:
    raise SystemExit("FAIL: image textures have no embedded data or usable filepath: " + ", ".join(missing))

report("PASS: structural GLB validation completed")
