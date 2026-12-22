import bpy,json,os,sys
root=os.environ.get("VEHICLE_OUT","build/vehicles"); palette=json.load(open(os.path.join(root,"vehicle_palette.json"))); errors=[];warnings=[];report={"materials":[],"mesh_objects":0,"triangles":0}
for name,p in palette.items():
 m=bpy.data.materials.get(name)
 if not m:errors.append("missing material "+name);continue
 bs=next((n for n in m.node_tree.nodes if n.type=="BSDF_PRINCIPLED"),None) if m.use_nodes else None
 if not bs:errors.append("missing Principled BSDF "+name);continue
 rgb=list(bs.inputs["Base Color"].default_value[:3]);delta=max(abs(a-b) for a,b in zip(rgb,p["rgb"]))
 if delta>.002:errors.append("color mismatch "+name+" "+str(rgb))
 for sock,key in [("Metallic","metallic"),("Roughness","roughness")]:
  if abs(float(bs.inputs[sock].default_value)-float(p[key]))>.005:errors.append(sock+" mismatch "+name)
 report["materials"].append({"name":name,"hex":p["hex"],"rgb_linear":rgb,"metallic":float(bs.inputs["Metallic"].default_value),"roughness":float(bs.inputs["Roughness"].default_value),"status":"PASS" if delta<=.002 else "FAIL"})
for o in bpy.data.objects:
 if o.type!="MESH" or o.name=="Studio_floor":continue
 report["mesh_objects"]+=1
 if not o.data.polygons:errors.append("empty mesh "+o.name)
 if not o.data.materials:errors.append("mesh without material "+o.name)
 if not o.data.uv_layers:warnings.append("no UV map; procedural material "+o.name)
 report["triangles"]+=sum(max(0,len(p.vertices)-2) for p in o.data.polygons)
report["checks"]={"material_colors_exact":not any("color mismatch" in e for e in errors),"principled_pbr":not any("Principled" in e for e in errors),"mesh_objects":report["mesh_objects"],"triangles":report["triangles"],"warnings":warnings,"errors":errors}
report["status"]="PASS" if not errors else "FAIL";json.dump(report,open(os.path.join(root,"qa_report.json"),"w"),indent=2);print(json.dumps(report,indent=2))
if errors:sys.exit(1)
