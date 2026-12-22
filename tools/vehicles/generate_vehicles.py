import bpy, math, json, os
from mathutils import Vector
OUT=os.environ.get("VEHICLE_OUT","build/vehicles"); os.makedirs(OUT,exist_ok=True)
bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete(use_global=False)
PALETTE={
"paint_suv":{"hex":"#66734B","rgb":[0.133,0.172,0.070],"metallic":0.62,"roughness":0.28},
"paint_sport":{"hex":"#D62E2E","rgb":[0.672,0.027,0.027],"metallic":0.72,"roughness":0.22},
"paint_pickup":{"hex":"#2568A8","rgb":[0.018,0.138,0.392],"metallic":0.62,"roughness":0.27},
"paint_truck":{"hex":"#D7D4C8","rgb":[0.672,0.640,0.578],"metallic":0.38,"roughness":0.32},
"paint_buggy":{"hex":"#F2A51A","rgb":[0.888,0.381,0.009],"metallic":0.55,"roughness":0.25},
"rubber":{"hex":"#17191C","rgb":[0.008,0.010,0.013],"metallic":0.02,"roughness":0.82},
"trim":{"hex":"#252A30","rgb":[0.019,0.023,0.029],"metallic":0.25,"roughness":0.48},
"glass":{"hex":"#294553","rgb":[0.021,0.061,0.083],"metallic":0.32,"roughness":0.16},
"metal":{"hex":"#8A9298","rgb":[0.254,0.284,0.305],"metallic":0.88,"roughness":0.24},
"light":{"hex":"#FFF0C2","rgb":[1.0,0.871,0.533],"metallic":0.12,"roughness":0.18},
"seat":{"hex":"#39332D","rgb":[0.040,0.033,0.026],"metallic":0.0,"roughness":0.72}}
M={}
for n,p in PALETTE.items():
 m=bpy.data.materials.new(n); m.diffuse_color=(*p["rgb"],1); m.use_nodes=True
 nt=m.node_tree; nt.nodes.clear(); out=nt.nodes.new("ShaderNodeOutputMaterial"); bs=nt.nodes.new("ShaderNodeBsdfPrincipled")
 bs.inputs["Base Color"].default_value=(*p["rgb"],1); bs.inputs["Metallic"].default_value=p["metallic"]; bs.inputs["Roughness"].default_value=p["roughness"]; nt.links.new(bs.outputs["BSDF"],out.inputs["Surface"]); M[n]=m
def cube(n,loc,dim,mat,bev=.06):
 bpy.ops.mesh.primitive_cube_add(size=1,location=loc); o=bpy.context.object; o.name=n; o.dimensions=dim; bpy.ops.object.transform_apply(location=False,rotation=False,scale=True); o.data.materials.append(M[mat])
 if bev:
  b=o.modifiers.new("Precision edge radii","BEVEL"); b.width=bev; b.segments=3; o.modifiers.new("Weighted corner normals","WEIGHTED_NORMAL")
 return o
def cyl(n,loc,r,d,mat,verts=32):
 bpy.ops.mesh.primitive_cylinder_add(vertices=verts,radius=r,depth=d,location=loc); o=bpy.context.object; o.name=n; o.rotation_euler[1]=math.pi/2; o.data.materials.append(M[mat])
 for p in o.data.polygons:p.use_smooth=True
 b=o.modifiers.new("Wheel edge bevel","BEVEL"); b.width=.025; b.segments=2; o.modifiers.new("Wheel normals","WEIGHTED_NORMAL"); return o
def wheels(tag,cx,w,l,r,z):
 for x in (-w*.43,w*.43):
  for y in (-l*.31,l*.31):
   cyl(tag+"_tire",(cx+x,y,z),r,.30,"rubber",40); cyl(tag+"_rim",(cx+x,y,z),r*.61,.315,"metal")
   cyl(tag+"_hub",(cx+x,y,z),r*.22,.33,"trim",24)
   for a in range(5):
    q=a*math.tau/5; cyl(tag+"_lug",(cx+x+math.cos(q)*r*.39,y,z+math.sin(q)*r*.39),r*.045,.34,"light",8)
def glass(n,loc,dim):return cube(n,loc,dim,"glass",.035)
def base(tag,cx,w,l,h,paint,z):
 cube(tag+"_chassis",(cx,0,z),(w*.94,l*.94,h*.22),"trim",.08); cube(tag+"_body",(cx,0,z+h*.20),(w,l,h*.42),paint,.12)
 cube(tag+"_front_bumper",(cx,-l*.49,z+h*.08),(w*1.04,.16,h*.15),"metal",.035); cube(tag+"_rear_bumper",(cx,l*.49,z+h*.08),(w*1.02,.14,h*.13),"trim",.03)
 cube(tag+"_grille",(cx,-l*.505,z+h*.22),(w*.34,.035,h*.15),"trim",.015)
 for x in (-w*.34,w*.34):cube(tag+"_headlamp",(cx+x,-l*.512,z+h*.30),(w*.17,.045,h*.10),"light",.02)
 wheels(tag,cx,w,l,.34 if h<1.5 else .48,z-h*.04)
def cabin(tag,cx,w,l,z,front,roof,paint):
 clen=l*.48; cube(tag+"_roof",(cx,front+clen*.44,roof),(w*.78,clen*.88,.13),paint,.07)
 glass(tag+"_windshield",(cx,front,(z+roof)/2),(w*.73,.045,roof-z)); glass(tag+"_rear_glass",(cx,front+clen*.83,(z+roof)/2),(w*.69,.04,roof-z))
 for x in (-w*.37,w*.37):
  for y in (front+clen*.10,front+clen*.78):cube(tag+"_pillar",(cx+x,y,(z+roof)/2),(.09,.11,roof-z),"trim",.025)
 for x in (-w*.27,w*.27):cube(tag+"_seat",(cx+x,front+clen*.49,z+.06),(w*.20,.27,.48),"seat",.07)
# AURORA 4x4
cx=-8;base("AURORA_4X4",cx,2.15,4.35,2.05,"paint_suv",1.05);cabin("AURORA_4X4",cx,2.15,4.35,1.55,-.55,2.72,"paint_suv")
for x in (-.82,.82):cube("AURORA_roof_rail",(cx+x,.15,2.82),(.07,2.45,.08),"metal",.025)
cube("AURORA_roof_rack",(cx,0,2.91),(1.45,1.05,.08),"trim",.04)
# VANTA GT coupe
cx=-4;base("VANTA_GT",cx,1.92,4.55,1.20,"paint_sport",.78);cabin("VANTA_GT",cx,1.92,4.55,1.05,-.85,1.78,"paint_sport")
cube("VANTA_hood",(cx,-1.52,1.20),(1.75,1.05,.18),"paint_sport",.12);cube("VANTA_rear_spoiler",(cx,2.02,1.55),(1.65,.18,.08),"trim",.035)
# ROVER pickup
cx=0;base("ROVER_PICKUP",cx,2.05,4.75,1.55,"paint_pickup",.92);cabin("ROVER_PICKUP",cx,2.05,4.75,1.30,-.82,2.18,"paint_pickup")
cube("ROVER_bed_floor",(cx,1.48,1.18),(1.72,1.42,.10),"trim",.04)
for x in (-.88,.88):cube("ROVER_bed_wall",(cx+x,1.48,1.48),(.12,1.48,.55),"paint_pickup",.04)
cube("ROVER_tailgate",(cx,2.20,1.45),(1.82,.12,.55),"paint_pickup",.04)
# TITAN cargo truck
cx=4;base("TITAN_CARGO",cx,2.35,6.35,2.35,"paint_truck",1.22);cube("TITAN_cab",(cx,-2.15,2.35),(2.15,1.65,2.05),"paint_truck",.15)
glass("TITAN_windshield",(cx,-2.99,2.78),(1.75,.045,.75))
for x in (-.78,.78):glass("TITAN_door_window",(cx+x,-2.18,2.85),(.045,1.10,.68))
cube("TITAN_cargo_box",(cx,.95,2.48),(2.25,3.55,2.45),"metal",.08)
for y in (-.7,0,.7,1.4,2):cube("TITAN_panel_seam",(cx,-.84+y,2.48),(2.27,.035,2.30),"trim",.008)
# EMBER open-frame buggy
cx=8;base("EMBER_BUGGY",cx,1.78,3.35,1.15,"paint_buggy",.78);cube("EMBER_floor",(cx,.12,1.03),(1.35,2.15,.16),"trim",.05)
for x in (-.65,.65):
 for y in (-.82,.85):cube("EMBER_roll_cage",(cx+x,y,1.72),(.075,.075,1.45),"metal",.025)
cube("EMBER_roof_bar",(cx,0,2.45),(1.42,1.45,.08),"trim",.03)
for x in (-.43,.43):cube("EMBER_seat",(cx+x,.05,1.40),(.48,.56,.65),"seat",.08)
wheels("EMBER_BUGGY",cx,1.78,3.35,.49,.67)
for x in (-.55,.55):cube("EMBER_front_guard",(cx+x,-1.60,1.20),(.12,.16,.55),"metal",.035)
cube("Studio_floor",(0,0,-.10),(24,12,.15),"trim",.01)
def aim(o,p):o.rotation_euler=(Vector(p)-o.location).to_track_quat("-Z","Y").to_euler()
bpy.ops.object.camera_add(location=(0,-20,13));cam=bpy.context.object;aim(cam,(0,0,1.2));cam.data.lens=48;bpy.context.scene.camera=cam
for loc,power,size in [((-7,-8,12),2600,8),((8,-2,10),1900,7),((0,7,9),2300,6)]:
 bpy.ops.object.light_add(type="AREA",location=loc);l=bpy.context.object;l.data.energy=power;l.data.shape="DISK";l.data.size=size;aim(l,(0,0,1))
s=bpy.context.scene;s.render.engine="BLENDER_EEVEE_NEXT";s.eevee.taa_render_samples=48;s.render.resolution_x=1920;s.render.resolution_y=1080;s.render.resolution_percentage=70;s.view_settings.view_transform="AgX";s.render.image_settings.file_format="PNG";s.render.filepath=os.path.join(OUT,"vehicles_contact_sheet.png")
bpy.ops.render.render(write_still=True)
objs=[o for o in s.objects if o.type=="MESH" and o.name!="Studio_floor"];bpy.ops.object.select_all(action="DESELECT")
for o in objs:o.select_set(True)
bpy.context.view_layer.objects.active=objs[0]
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT,"vehicles_source.glb"),export_format="GLB",use_selection=True,export_apply=True,export_materials="EXPORT")
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT,"vehicles_source.blend"));json.dump(PALETTE,open(os.path.join(OUT,"vehicle_palette.json"),"w"),indent=2);print("VEHICLE_BUILD_OK",len(objs))
