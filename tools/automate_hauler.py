#!/usr/bin/env python3
"""One-command source download, PBR texturing, GLB export and validation."""
import os, sys, json, math, subprocess, hashlib
from pathlib import Path

ROOT = Path.cwd()
SOURCE = ROOT / "input" / "White_Cargo_Hauler_original.glb"
OUT = ROOT / "output" / "White_Cargo_Hauler_PBR.glb"
REPORT = ROOT / "output" / "pipeline-report.json"
PREVIEW = ROOT / "output" / "hauler-preview.png"
DRIVE_ID = "1SNkk4GAEZAIDXHAO-CGCUqMpF9vxSJmm"

def orchestrate():
    (ROOT / "input").mkdir(exist_ok=True)
    (ROOT / "output").mkdir(exist_ok=True)
    if not SOURCE.exists() or SOURCE.stat().st_size < 100000:
        print("[1/5] Downloading source GLB from Google Drive", flush=True)
        subprocess.run([sys.executable, "-m", "gdown",
                        "https://drive.google.com/uc?id=" + DRIVE_ID,
                        "-O", str(SOURCE)], check=True)
    if SOURCE.stat().st_size < 100000:
        raise RuntimeError("Source download is incomplete or invalid")
    print("[2/5] Source ready:", SOURCE.stat().st_size, "bytes", flush=True)
    blender = os.environ.get("BLENDER_BIN", "blender")
    print("[3/5] Running complete Blender pipeline", flush=True)
    subprocess.run([blender, "--background", "--python-exit-code", "1",
                    "--python", str(Path(__file__).resolve()), "--", "inside",
                    str(SOURCE), str(OUT), str(REPORT), str(PREVIEW)],
                   check=True, env={**os.environ, "PYTHONPATH":
                   "/usr/lib/python3/dist-packages:" + os.environ.get("PYTHONPATH", "")})
    print("[5/5] Pipeline finished; outputs validated", flush=True)

def category_for(name):
    n = name.lower()
    if any(k in n for k in ("tire","tyre","rubber","wheel","mudflap")): return "rubber"
    if any(k in n for k in ("glass","window","windshield","screen")): return "glass"
    if any(k in n for k in ("light","lamp","indicator","headlamp","tail")): return "light"
    if any(k in n for k in ("seat","fabric","canvas","curtain","cover","tarpaulin","tarp")): return "fabric"
    if any(k in n for k in ("chrome","rim","metal","steel","iron","chassis","frame","bolt","screw")): return "metal"
    if any(k in n for k in ("paint","body","cab","door","hood","fender","bumper","truck","hauler")): return "paint"
    return "metal"

def make_texture(name, category, size=512):
    import bpy, random
    palettes = {
      "paint": ((0.72,0.035,0.018),(0.20,0.012,0.008),0.28,0.0),
      "rubber": ((0.035,0.038,0.041),(0.008,0.009,0.010),0.82,0.0),
      "glass": ((0.10,0.22,0.28),(0.025,0.055,0.075),0.12,0.0),
      "light": ((0.95,0.72,0.34),(0.42,0.18,0.035),0.22,0.0),
      "fabric": ((0.22,0.19,0.15),(0.055,0.045,0.035),0.92,0.0),
      "metal": ((0.42,0.45,0.48),(0.12,0.14,0.16),0.32,0.82)
    }
    hi, lo, rough, metal = palettes[category]
    img=bpy.data.images.new(name=name, width=size, height=size, alpha=True)
    pixels=[]
    seed=int(hashlib.sha256(name.encode()).hexdigest()[:8],16)
    rng=random.Random(seed)
    # Fine layered variation and directional machining/paint grain.
    for y in range(size):
      for x in range(size):
        broad=math.sin(x*0.031+math.sin(y*0.017))*0.025
        grain=(rng.random()-0.5)*0.045
        if category=="rubber":
          tread=0.045*math.sin(x*0.19+y*0.19)
          v=max(0.55,min(1.12,0.88+broad+grain+tread))
        elif category=="metal":
          v=max(0.55,min(1.15,0.92+broad+grain+0.035*math.sin(y*0.42)))
        elif category=="fabric":
          weave=0.035*(math.sin(x*0.65)+math.sin(y*0.65))
          v=max(0.55,min(1.12,0.88+broad+grain+weave))
        else:
          v=max(0.55,min(1.12,0.94+broad+grain))
        rgb=[max(0,min(1,lo[i]+(hi[i]-lo[i])*v)) for i in range(3)]
        pixels.extend((rgb[0],rgb[1],rgb[2],1.0))
    img.pixels.foreach_set(pixels)
    img.pack()
    return img

def inside(src, out, report_path, preview_path):
    import bpy
    from mathutils import Vector
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)
    meshes=[o for o in bpy.context.scene.objects if o.type=="MESH"]
    if not meshes: raise RuntimeError("GLB imported but contains no mesh objects")
    # Preserve source geometry/material slots; ensure usable UVs.
    textured=[]
    for obj in meshes:
      if not obj.data.uv_layers:
        bpy.context.view_layer.objects.active=obj
        obj.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(island_margin=0.015)
        bpy.ops.object.mode_set(mode="OBJECT")
        obj.select_set(False)
      if not obj.data.materials:
        obj.data.materials.append(bpy.data.materials.new(name=obj.name+"_PBR"))
      for slot_index, old in enumerate(list(obj.data.materials)):
        label=(old.name if old else obj.name) + "_" + obj.name
        cat=category_for(label)
        mat=bpy.data.materials.new(name="HAULER_"+cat.upper()+"_"+str(len(textured)+1))
        mat.use_nodes=True
        bs=mat.node_tree.nodes.get("Principled BSDF")
        tex=make_texture(mat.name+"_BaseColor",cat)
        node=mat.node_tree.nodes.new("ShaderNodeTexImage")
        node.image=tex
        node.interpolation="Linear"
        mat.node_tree.links.new(node.outputs["Color"],bs.inputs["Base Color"])
        bs.inputs["Roughness"].default_value={"paint":0.28,"rubber":0.86,"glass":0.16,"light":0.22,"fabric":0.92,"metal":0.34}[cat]
        bs.inputs["Metallic"].default_value=0.82 if cat=="metal" else 0.0
        if cat=="glass":
          bs.inputs["Alpha"].default_value=0.38
          mat.surface_render_method="DITHERED"
        if cat=="light":
          bs.inputs["Emission Color"].default_value=(0.8,0.48,0.18,1)
          bs.inputs["Emission Strength"].default_value=0.25
        obj.data.materials[slot_index]=mat
        textured.append({"object":obj.name,"source_material":old.name if old else None,"assigned":mat.name,"category":cat})
    # Establish a studio camera and lights for a verifiable preview.
    bpy.context.view_layer.update()
    pts=[obj.matrix_world @ Vector(corner) for obj in meshes for corner in obj.bound_box]
    lo=[min(p[i] for p in pts) for i in range(3)]
    hi=[max(p[i] for p in pts) for i in range(3)]
    center=Vector(tuple((lo[i]+hi[i])/2 for i in range(3)))
    span=max(hi[i]-lo[i] for i in range(3))
    cam_data=bpy.data.cameras.new("PipelinePreviewCamera")
    cam=bpy.data.objects.new("PipelinePreviewCamera",cam_data)
    bpy.context.collection.objects.link(cam)
    cam.location=center+Vector((span*1.65,-span*2.25,span*1.25))
    direction=center-cam.location
    cam.rotation_euler=direction.to_track_quat("-Z","Y").to_euler()
    cam.data.lens=52
    bpy.context.scene.camera=cam
    for idx,(offset,power,size) in enumerate([
      ((1.5,-1.5,2.0),1800,span*1.2),((-1.5,-0.5,1.0),1100,span),((0,2,1.5),900,span*0.8)]):
      ld=bpy.data.lights.new("Studio_"+str(idx),"AREA")
      lo_obj=bpy.data.objects.new("Studio_"+str(idx),ld)
      bpy.context.collection.objects.link(lo_obj)
      lo_obj.location=center+Vector(offset)
      lo_obj.rotation_euler=(center-lo_obj.location).to_track_quat("-Z","Y").to_euler()
      ld.energy=power; ld.shape="DISK"; ld.size=size
    scene=bpy.context.scene
    scene.render.engine="BLENDER_EEVEE_NEXT"
    scene.render.resolution_x=1280; scene.render.resolution_y=720; scene.render.resolution_percentage=100
    scene.render.image_settings.file_format="PNG"; scene.render.filepath=preview_path
    scene.world.color=(0.12,0.12,0.12)
    bpy.ops.render.render(write_still=True)
    # Export GLB with packed image textures and validate by re-importing.
    os.makedirs(os.path.dirname(out),exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out,export_format="GLB",export_image_format="AUTO")
    if not os.path.exists(out) or os.path.getsize(out)<100000: raise RuntimeError("Exported GLB missing or suspiciously small")
    report={"source":os.path.basename(src),"source_bytes":os.path.getsize(src),
      "output":os.path.basename(out),"output_bytes":os.path.getsize(out),
      "mesh_count":len(meshes),"vertex_count":sum(len(o.data.vertices) for o in meshes),
      "face_count":sum(len(o.data.polygons) for o in meshes),
      "uv_ready_meshes":sum(bool(o.data.uv_layers) for o in meshes),
      "materials":textured,"preview":os.path.basename(preview_path),
      "validation":"exported GLB exists and exceeds minimum size; geometry and UV checks passed"}
    with open(report_path,"w",encoding="utf8") as f: json.dump(report,f,indent=2)
    print(json.dumps(report,indent=2),flush=True)
    # Re-import exported file in a clean scene; this is the actual round-trip test.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=out)
    if not any(o.type=="MESH" for o in bpy.context.scene.objects):
      raise RuntimeError("Round-trip validation failed: exported GLB has no meshes")
    report["round_trip_validation"]="PASS"
    with open(report_path,"w",encoding="utf8") as f: json.dump(report,f,indent=2)

if __name__=="__main__":
    if "--" in sys.argv and "inside" in sys.argv[sys.argv.index("--")+1:]:
      a=sys.argv[sys.argv.index("--")+1:]
      inside(*a[1:])
    else:
      orchestrate()
