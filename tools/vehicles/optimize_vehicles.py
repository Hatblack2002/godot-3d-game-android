import sys
sys.path.append('/usr/lib/python3/dist-packages')
import bpy,os
src=os.environ.get("SOURCE_BLEND","build/vehicles/vehicles_source.blend");out=os.environ.get("VEHICLE_OUT","build/optimized");os.makedirs(out,exist_ok=True)
def export(path,mid=False):
 bpy.ops.wm.open_mainfile(filepath=src);meshes=[o for o in bpy.context.scene.objects if o.type=="MESH" and o.name!="Studio_floor"]
 if mid:
  for o in meshes:
   if len(o.data.polygons)>180:
    m=o.modifiers.new("Conservative mobile reduction","DECIMATE");m.ratio=.78;bpy.context.view_layer.objects.active=o;bpy.ops.object.modifier_apply(modifier=m.name)
 bpy.ops.object.select_all(action="DESELECT")
 for o in meshes:o.select_set(True)
 bpy.context.view_layer.objects.active=meshes[0]
 bpy.ops.export_scene.gltf(filepath=path,export_format="GLB",use_selection=True,export_apply=True,export_materials="EXPORT",export_tangents=True)
export(os.path.join(out,"unbound_vehicles_HIGH.glb"));export(os.path.join(out,"unbound_vehicles_MID.glb"),True);print("DUAL_EXPORT_OK")
