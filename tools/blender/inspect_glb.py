import bpy, json, os, sys
src = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
meshes=[]
for o in bpy.context.scene.objects:
    if o.type != "MESH":
        continue
    corners=[o.matrix_world @ v.co for v in o.data.vertices]
    mins=[min((p[i] for p in corners), default=0.0) for i in range(3)]
    maxs=[max((p[i] for p in corners), default=0.0) for i in range(3)]
    meshes.append({
        "name":o.name,"vertices":len(o.data.vertices),"faces":len(o.data.polygons),
        "dimensions":[round(x,5) for x in o.dimensions],
        "bounds_min":[round(x,5) for x in mins],"bounds_max":[round(x,5) for x in maxs],
        "uv_layers":[u.name for u in o.data.uv_layers],
        "materials":[s.material.name if s.material else None for s in o.material_slots]
    })
report={"source":os.path.basename(src),"bytes":os.path.getsize(src),"objects":len(bpy.context.scene.objects),"meshes":meshes}
os.makedirs("build",exist_ok=True)
with open("build/source-model-inspection.json","w",encoding="utf-8") as f: json.dump(report,f,indent=2,ensure_ascii=False)
print(json.dumps(report,ensure_ascii=False))
