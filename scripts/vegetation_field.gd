# ORDEN TECNICA 0.4 — vegetacion determinista sobre el mapa de 1 km.
#
# Sustituye el instanciado con ProtonScatter por un scatter determinista propio:
#   - La colocacion usa height_at()/slope de la rejilla del mundo (sin raycasts
#     fisicos), con reglas por campo: banda de altura, pendiente maxima y zona
#     de exclusión en el spawn.
#   - Cada campo se instancia en MultiMeshes POR SECTOR (4x4 sectores de 250 m):
#     los sectores lejanos se ocultan y solo se dibujan los cercanos al jugador
#     (presupuesto de triangulos para 30 FPS en el telefono).
#   - REGISTRO DE COLISIONES (orden 0.4 punto 1): arboles y rocas quedan en
#     props_registry con su transformacion; CollisionManager genera colisiones
#     solo cerca del jugador (radio ~40 m) y las libera al alejarse.
#   - Los prototipos siguen siendo GLB reales (Quaternius CC0, ver
#     tools/download_vegetation.py y ASSETS_MANIFEST.md); flores y matas siguen
#     siendo prototipos propios. Los GLB se fusionan en un ArrayMesh por
#     prototipo (multi-superficie: trunk*/foliage*) para MultiMesh.
extends Node3D

const PrototypesScript := preload("res://scripts/vegetation_prototypes.gd")
const WindShader := preload("res://scripts/foliage_wind.gdshader")

const SECTOR_SIZE := 250.0
const SECTORS_PER_SIDE := 4  # 4x4 sectores de 250 m = 1000 m
const HALF_WORLD := 500.0
const SPAWN_EXCLUSION := 12.0
const SECTOR_VIS_DIST := 260.0
const WIND_STRENGTH := 0.16 # Más recorrido visible en copa; el tronco conserva su material estático.
# ORDEN 0.7 punto 4: LOS ARBOLES usan una rejilla FINA de 8x8 (125 m) con
# impostores: real < 110 m, impostor 110-240 m, oculto > 240 m.
const TREE_SECTOR_SIZE := 125.0
const TREE_SECTORS_PER_SIDE := 8
const TREE_REAL_DIST := 110.0
const TREE_IMPOSTOR_DIST := 240.0
const IMPOSTOR_TEX_SIZE := 256

# campo, proto, cantidad, altura_min, altura_max, pendiente_max, var_escala,
# semilla, sombras, altura_objetivo_m, registro_de_colision, impostor.
# ORDEN 0.7 punto 1 (tabla de escalas objetivo):
#   pinos 10-20 m -> 14.0 con var 0.30 (9.8-18.2) | frondosos 6-12 -> 9.0 (6.3-11.7)
#   arbustos 0.8-1.5 -> 1.15/1.12 var 0.30 | rocas 0.4-2.0 -> 1.2 var 1.28 (0.43-1.97)
#   flores ~0.41 m nativas (sin cambio). Orden 0.7 punto 4: MAS árboles y
#   arbustos (el mundo debe verse vivo); el coste lo absorben los impostores.
const FIELDS := [
        ["Pines", "glb:tree_b", 500, 2.8, 34.0, 30.0, 0.30, 12345, true, 14.0, "tree", true],
        ["BroadleafTrees", "glb:tree_a", 400, 1.6, 14.0, 26.0, 0.30, 23456, true, 9.0, "tree", true],
        ["ShrubsA", "glb:shrub_a", 600, 1.2, 28.0, 34.0, 0.30, 34567, false, 1.15, "", false],
        ["ShrubsB", "glb:shrub_b", 550, 1.2, 26.0, 30.0, 0.30, 45678, false, 1.12, "", false],
        ["RocksA", "glb:rock_a", 180, 0.7, 40.0, 85.0, 1.28, 54321, true, 1.2, "rock", false],
        ["RocksB", "glb:rock_b", 180, 0.7, 40.0, 85.0, 1.28, 65432, true, 1.2, "rock", false],
        ["RocksC", "glb:rock_c", 180, 0.7, 40.0, 80.0, 1.28, 76543, true, 1.2, "rock", false],
        ["FlowersWhite", "proto:FlowerWhite", 500, 1.2, 9.0, 18.0, 0.40, 87654, false, 1.0, "", false],
        ["FlowersYellow", "proto:FlowerYellow", 400, 1.2, 9.0, 18.0, 0.40, 97654, false, 1.0, "", false],
        ["FlowersRed", "proto:FlowerRed", 350, 1.2, 9.0, 18.0, 0.40, 98765, false, 1.0, "", false],
]

var world: Node3D
var _factory: Node
var _stats: Dictionary = {}
var _counts: Dictionary = {}
var _wind_surfaces: Dictionary = {}
var _wind_fields: Array = []
var _all_done := true
var _sector_nodes: Dictionary = {}      # "Campo|sx|sz" -> Array[MultiMeshInstance3D]
var _sector_centers: Dictionary = {}    # "sx|sz" -> Vector3
var _vis_log := ""
var _vis_timer := 0.0
# Registro para el gestor de colisiones de proximidad (orden 0.4 punto 1).
var props_registry: Array = []
var proto_shapes: Dictionary = {}       # proto -> {trunk_radius, trunk_height, convex_points, radius}
var spawn_clearance_center := Vector3.ZERO
var _rock_hulls: Dictionary = {}
const SPAWN_CLEARANCE := 12.0
# Impostores por campo de árboles (orden 0.7 punto 4).
var _tree_fields: Array[String] = []
var _tree_sector_nodes: Dictionary = {}   # "Campo|sx|sz" -> {real: MMI, impostor: MMI}
var _tree_impostor_mesh: QuadMesh
var _tree_impostor_materials: Dictionary = {}  # field -> ShaderMaterial/StandardMaterial
var _impostor_ready := false
var _tree_vis_log := ""


func _ready() -> void:
        world = get_parent()
        _factory = PrototypesScript.new()
        _factory.name = "PrototypeFactory"
        add_child(_factory)
        _stats = _load_stats()
        # Spawn del mundo (zona libre de props para capturas y movimiento).
        if world != null and world.get("spawn_position") != null:
                spawn_clearance_center = world.get("spawn_position")
        # El QuadMesh de impostores debe existir ANTES de construir los campos
        # (los sectores de árboles lo referencian); las texturas se hornean luego.
        _tree_impostor_mesh = QuadMesh.new()
        _tree_impostor_mesh.size = Vector2(1.0, 1.0)
        _build_all_fields()
        _print_stats()
        _prepare_impostors()


func _load_stats() -> Dictionary:
        var path := "res://assets/vegetation/vegetation_stats.json"
        if not FileAccess.file_exists(path):
                return {}
        var text := FileAccess.get_file_as_string(path)
        var data: Variant = JSON.parse_string(text)
        return data if data is Dictionary else {}


func world_height(x: float, z: float) -> float:
        if world != null and world.has_method("height_at"):
                return world.call("height_at", x, z)
        return 0.0


func world_slope(x: float, z: float) -> float:
        if world != null and world.has_method("slope_angle_deg"):
                return world.call("slope_angle_deg", x, z)
        return 0.0


# ------------------------------------------------------------ prototipos

func _build_prototype(spec: String, target_height_m: float, field_name: String) -> Dictionary:
        # Devuelve {"mesh": ArrayMesh fusionado, "aabb": AABB} con el GLB/prototipo
        # normalizado a target_height_m y el viento aplicado a las copas.
        var root := Node3D.new()
        if spec.begins_with("glb:"):
                var glb_name := spec.trim_prefix("glb:")
                var packed := load("res://assets/vegetation/%s.glb" % glb_name) as PackedScene
                if packed == null:
                        push_error("GLB de vegetación no encontrado: " + glb_name)
                        return {"mesh": null, "aabb": AABB()}
                var model := packed.instantiate() as Node3D
                root.add_child(model)
                var height := _measure_height(model)
                var final_scale := 1.0
                if height > 0.1:
                        final_scale = target_height_m / height
                        root.scale = Vector3.ONE * final_scale
                print("PROTO_HEIGHT field=%s native=%.2fm target=%.2fm scale=%.2f" % [
                                field_name.to_lower(), height, target_height_m, final_scale])
        else:
                var proto := _factory.call("build_prototype", spec.trim_prefix("proto:")) as Node3D
                root.add_child(proto)
                root.scale = Vector3.ONE * target_height_m
        var merged := _merge_prototype(root, field_name)
        return merged


func _merge_prototype(root: Node3D, field_name: String) -> Dictionary:
        # Fusiona TODAS las MeshInstance3D del prototipo en un ArrayMesh
        # multi-superficie (MultiMesh exige un unico Mesh). Conserva materiales con
        # su nombre para separar trunk*/foliage*.
        var merged := ArrayMesh.new()
        var stack: Array = [[root, Transform3D.IDENTITY]]
        var surface_materials: Array[String] = []
        while not stack.is_empty():
                var entry: Array = stack.pop_back()
                var node: Node = entry[0]
                var xform: Transform3D = entry[1]
                if node is Node3D:
                        xform = xform * (node as Node3D).transform
                if node is MeshInstance3D:
                        var mi := node as MeshInstance3D
                        var mesh := mi.mesh
                        if mesh != null:
                                for s in range(mesh.get_surface_count()):
                                        var arrays := mesh.surface_get_arrays(s)
                                        if arrays[Mesh.ARRAY_VERTEX] == null:
                                                continue
                                        var material := mesh.surface_get_material(s)
                                        if material == null:
                                                material = mi.get_surface_override_material(s)
                                        var mat_name := ""
                                        if material is StandardMaterial3D:
                                                var std := material as StandardMaterial3D
                                                mat_name = std.resource_name.to_lower()
                                                if mat_name == "":
                                                        mat_name = _surface_name_of(mesh, s)
                                        arrays[Mesh.ARRAY_VERTEX] = _transform_vertices(
                                                        arrays[Mesh.ARRAY_VERTEX], xform)
                                        if arrays[Mesh.ARRAY_NORMAL] != null:
                                                arrays[Mesh.ARRAY_NORMAL] = _transform_normals(
                                                                arrays[Mesh.ARRAY_NORMAL], xform)
                                        var surface_index := merged.get_surface_count()
                                        merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
                                        if material != null:
                                                merged.surface_set_material(surface_index, material)
                                        surface_materials.append(mat_name)
                for child in node.get_children():
                        stack.append([child, xform])
        var aabb := merged.get_aabb()
        var applied := _apply_foliage_wind(merged, surface_materials, aabb.size.y)
        if applied > 0:
                _wind_surfaces[field_name] = applied
                if not field_name in _wind_fields:
                        _wind_fields.append(field_name)
        return {"mesh": merged, "aabb": aabb, "materials": surface_materials}


func _surface_name_of(mesh: Mesh, surface: int) -> String:
        var material := mesh.surface_get_material(surface)
        if material != null and material.resource_name != "":
                return material.resource_name.to_lower()
        var meta: Variant = mesh.get("surface_%d/name" % surface)
        return String(meta).to_lower() if meta != null else ""


func _transform_vertices(vertices: PackedVector3Array, xform: Transform3D) -> PackedVector3Array:
        var out := PackedVector3Array()
        out.resize(vertices.size())
        for i in range(vertices.size()):
                out[i] = xform * vertices[i]
        return out


func _transform_normals(normals: PackedVector3Array, xform: Transform3D) -> PackedVector3Array:
        var basis := xform.basis
        var out := PackedVector3Array()
        out.resize(normals.size())
        for i in range(normals.size()):
                out[i] = (basis * normals[i]).normalized()
        return out


func _apply_foliage_wind(mesh: ArrayMesh, surface_names: Array[String], model_height: float) -> int:
        # Duplica las superficies foliage* como ShaderMaterial del viento copiando
        # albedo/normal/ORM del material original; el tronco queda con el suyo.
        var applied := 0
        for i in range(mesh.get_surface_count()):
                if not _is_foliage_name(surface_names[i]):
                        continue
                var material := mesh.surface_get_material(i)
                if not (material is StandardMaterial3D):
                        continue
                var std := material as StandardMaterial3D
                var smat := ShaderMaterial.new()
                smat.shader = WindShader
                smat.set_shader_parameter("albedo_tex", std.albedo_texture)
                smat.set_shader_parameter("normal_tex",
                                std.normal_texture if std.normal_texture != null
                                else _flat_texture(Color(0.5, 0.5, 1.0)))
                smat.set_shader_parameter("orm_tex",
                                std.roughness_texture if std.roughness_texture != null
                                else _flat_texture(Color.WHITE))
                smat.set_shader_parameter("uv_scale", 1.0)
                smat.set_shader_parameter("tree_height", maxf(model_height, 0.5))
                smat.set_shader_parameter("wind_strength", WIND_STRENGTH)
                smat.set_shader_parameter("wind_speed", 1.8)
                smat.set_shader_parameter("wind_frequency", 0.35)
                mesh.surface_set_material(i, smat)
                applied += 1
        return applied


func _is_foliage_name(surface_name: String) -> bool:
        return surface_name.begins_with("foliage") or "leaf" in surface_name \
                        or "crown" in surface_name


func _flat_texture(color: Color) -> ImageTexture:
        var image := Image.create(1, 1, false, Image.FORMAT_RGB8)
        image.fill(color)
        return ImageTexture.create_from_image(image)


func _measure_height(node: Node3D) -> float:
        var low := INF
        var high := -INF
        var stack: Array = [[node, Transform3D()]]
        while not stack.is_empty():
                var entry: Array = stack.pop_back()
                var current: Node = entry[0]
                var xform: Transform3D = entry[1]
                if current is Node3D:
                        xform = xform * (current as Node3D).transform
                if current is MeshInstance3D and (current as MeshInstance3D).mesh != null:
                        var aabb := (current as MeshInstance3D).mesh.get_aabb()
                        for corner in 8:
                                var offset := Vector3(
                                                float(corner & 1) * aabb.size.x,
                                                float((corner >> 1) & 1) * aabb.size.y,
                                                float((corner >> 2) & 1) * aabb.size.z)
                                var p := xform * (aabb.position + offset)
                                low = minf(low, p.y)
                                high = maxf(high, p.y)
                for child in current.get_children():
                        stack.append([child, xform])
        if low == INF or high == -INF:
                return 3.0
        return maxf(high - low, 0.1)


# ------------------------------------------------------------ colocacion

func _build_all_fields() -> void:
        var prototypes: Dictionary = {}
        for field in FIELDS:
                var field_name: String = field[0]
                var spec: String = field[1]
                var target_height: float = field[9]
                var prototype := _build_prototype(spec, target_height, field_name)
                prototypes[field_name] = prototype
                if prototype["mesh"] != null and field[10] != "":
                        _collect_proto_shapes(field[10], spec.trim_prefix("glb:"), prototype)
                _build_field(field, prototype)
                # Auditoría de escala REAL por campo (orden 0.7 punto 1):
                # la ALTURA del prototipo construido (aabb, ya normalizado al
                # objetivo o multiplicador para protos) × variación por instancia.
                var variation: float = field[6]
                var proto_height: float = (prototype["aabb"] as AABB).size.y
                print("SCALE_AUDIT kind=%s min=%.3f max=%.3f target=%.3f" % [
                                field_name.to_lower(),
                                proto_height * (1.0 - variation * 0.5),
                                proto_height * (1.0 + variation * 0.5),
                                proto_height])


func _load_rock_hulls() -> Dictionary:
        # Hull convexo PRECALCULADO en CI (tools/download_vegetation.py, quickhull
        # determinista) porque Geometry3D.convex_hull fue eliminada en Godot 4.8.
        var path := "res://assets/vegetation/rock_hulls.json"
        if not FileAccess.file_exists(path):
                push_error("Falta assets/vegetation/rock_hulls.json (hulls de rocas)")
                return {}
        var text := FileAccess.get_file_as_string(path)
        var data: Variant = JSON.parse_string(text)
        return data if data is Dictionary else {}


func _collect_proto_shapes(kind: String, proto_name: String, prototype: Dictionary) -> void:
        # Por prototipo: tronco (cilindro ajustado) para arboles y hull convexo
        # simplificado para rocas (orden 0.4 punto 1: NO una caja).
        var mesh: ArrayMesh = prototype["mesh"]
        var materials: Array[String] = prototype["materials"]
        var aabb: AABB = prototype["aabb"]
        var entry := {"radius": maxf(aabb.size.x, aabb.size.z) * 0.5}
        if kind == "tree":
                var trunk_min := Vector3(INF, INF, INF)
                var trunk_max := Vector3(-INF, -INF, -INF)
                var has_trunk := false
                for s in range(mesh.get_surface_count()):
                        if not materials[s].begins_with("trunk"):
                                continue
                        has_trunk = true
                        var arrays := mesh.surface_get_arrays(s)
                        var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
                        for v in verts:
                                trunk_min = trunk_min.min(v)
                                trunk_max = trunk_max.max(v)
                if has_trunk:
                        var size := trunk_max - trunk_min
                        entry["trunk_radius"] = maxf(size.x, size.z) * 0.5 * 0.85
                        entry["trunk_height"] = size.y
                else:
                        entry["trunk_radius"] = maxf(aabb.size.x, aabb.size.z) * 0.12
                        entry["trunk_height"] = aabb.size.y
        elif kind == "rock":
                if _rock_hulls.is_empty():
                        _rock_hulls = _load_rock_hulls()
                var hull_data: Dictionary = _rock_hulls.get(proto_name, {})
                var raw_points: Array = hull_data.get("points", [])
                if raw_points.is_empty():
                        push_error("rock_hulls.json sin hull para " + proto_name)
                        return
                # Los puntos del JSON estan normalizados a altura 1.0; se escalan con
                # la altura del prototipo fusionado (el mismo aabb del GLB en el juego).
                var scale_factor: float = aabb.size.y
                var points := PackedVector3Array()
                for v in raw_points:
                        var arr: Array = v
                        points.append(Vector3(
                                        float(arr[0]) * scale_factor,
                                        float(arr[1]) * scale_factor,
                                        float(arr[2]) * scale_factor))
                entry["convex_points"] = points
                # Radio REAL del hull (umbral exacto para la prueba de colisiones).
                entry["hull_radius"] = float(hull_data.get("radius", 0.0)) * scale_factor
                # Esferas de colision (compuesto): el solver de GodotPhysics 4.8
                # ignora el radio de la capsula contra ConvexPolygonShape3D
                # (runs 93-98), asi que la colision fisica usa esferas encajadas.
                var spheres: Array = []
                for sphere in hull_data.get("spheres", []):
                        var c: Array = sphere["c"]
                        spheres.append({
                                "center": Vector3(
                                                float(c[0]) * scale_factor,
                                                float(c[1]) * scale_factor,
                                                float(c[2]) * scale_factor),
                                "radius": float(sphere["r"]) * scale_factor,
                        })
                entry["spheres"] = spheres
        proto_shapes[proto_name] = entry


func _build_field(field: Array, prototype: Dictionary) -> void:
        var field_name: String = field[0]
        var amount: int = field[2]
        var min_h: float = field[3]
        var max_h: float = field[4]
        var max_slope: float = field[5]
        var scale_variation: float = field[6]
        var seed_value: int = field[7]
        var shadows: bool = field[8]
        var register_kind: String = field[10]
        var impostor: bool = field.size() > 11 and bool(field[11])
        var mesh: ArrayMesh = prototype["mesh"]
        if mesh == null:
                push_error("Prototipo sin malla fusionada: " + field_name)
                return
        # Malla de posiciones determinista: rejilla global con jitter (misma
        # semilla -> mismas instancias en cada build). Se aceptan TODOS los
        # candidatos que cumplen las reglas y luego se toma un subconjunto
        # UNIFORME (si hay mas que el objetivo): tomar los primeros N amontonaba
        # las instancias en la franja norte del barrido (defecto del run 90).
        var cells := int(ceil(sqrt(float(amount) * 1.6)))
        var spacing := _spacing_of(cells)
        var rng := RandomNumberGenerator.new()
        rng.seed = seed_value
        var accepted: Array = []
        for gz in range(cells):
                for gx in range(cells):
                        var px := -HALF_WORLD + (float(gx) + 0.5) * spacing + rng.randf_range(-0.45, 0.45) * spacing
                        var pz := -HALF_WORLD + (float(gz) + 0.5) * spacing + rng.randf_range(-0.45, 0.45) * spacing
                        var h := world_height(px, pz)
                        if h < min_h or h > max_h:
                                continue
                        if sqrt(px * px + pz * pz) < SPAWN_EXCLUSION:
                                continue
                        # Zona libre alrededor del spawn: sin props en la ruta de captura.
                        if Vector2(px - spawn_clearance_center.x,
                                        pz - spawn_clearance_center.z).length() < SPAWN_CLEARANCE:
                                continue
                        if world_slope(px, pz) > max_slope:
                                continue
                        accepted.append({
                                "px": px, "pz": pz, "h": h,
                                "scale": 1.0 + rng.randf_range(-0.5, 0.5) * scale_variation,
                                "yaw": rng.randf_range(0.0, TAU),
                        })
        var take := mini(accepted.size(), amount)
        var stride := maxf(1.0, float(accepted.size()) / float(take))
        var index_f := 0.0
        var per_sector_count: Dictionary = {}
        var placed := 0
        for k in range(take):
                var candidate: Dictionary = accepted[int(index_f)]
                index_f += stride
                var px: float = candidate["px"]
                var pz: float = candidate["pz"]
                var h: float = candidate["h"]
                var scale: float = candidate["scale"]
                var yaw: float = candidate["yaw"]
                var xform := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale),
                                Vector3(px, h, pz))
                # Los campos de ARBOLES usan la rejilla FINA de 125 m (impostores);
                # el resto, los sectores de 250 m.
                var sector_key := _tree_sector_key_of(px, pz) if impostor else _sector_key_of(px, pz)
                if not per_sector_count.has(sector_key):
                        per_sector_count[sector_key] = 0
                per_sector_count[sector_key] = int(per_sector_count[sector_key]) + 1
                # Transformaciones almacenadas por campo para crear los MultiMesh.
                if not _transforms.has(field_name):
                        _transforms[field_name] = {}
                if not _transforms[field_name].has(sector_key):
                        _transforms[field_name][sector_key] = []
                (_transforms[field_name][sector_key] as Array).append(xform)
                placed += 1
                if register_kind != "":
                        props_registry.append({
                                "kind": register_kind,
                                "proto": spec_of(field_name),
                                "origin": Vector3(px, h, pz),
                                "yaw": yaw,
                                "scale": scale,
                        })
        _counts[field_name] = placed
        if impostor:
                _tree_fields.append(field_name)
                _create_tree_sector_multimeshes(field_name, mesh, shadows,
                                prototype["aabb"])
        else:
                _create_sector_multimeshes(field_name, mesh, shadows)
        print("FIELD_BUILT field=%s placed=%d candidates=%d sectors=%d impostor=%s" % [
                        field_name.to_lower(), placed, accepted.size(),
                        per_sector_count.size(), "true" if impostor else "false"])


var _transforms: Dictionary = {}


func spec_of(field_name: String) -> String:
        for field in FIELDS:
                if field[0] == field_name:
                        return String(field[1]).trim_prefix("glb:")
        return ""


const WORLD_SIZE := 1000.0


func _spacing_of(cells: int) -> float:
        return WORLD_SIZE / float(cells)


func _sector_key_of(px: float, pz: float) -> String:
        var sx := clampi(int((px + HALF_WORLD) / SECTOR_SIZE), 0, SECTORS_PER_SIDE - 1)
        var sz := clampi(int((pz + HALF_WORLD) / SECTOR_SIZE), 0, SECTORS_PER_SIDE - 1)
        return "%d_%d" % [sx, sz]


func _tree_sector_key_of(px: float, pz: float) -> String:
        var sx := clampi(int((px + HALF_WORLD) / TREE_SECTOR_SIZE), 0, TREE_SECTORS_PER_SIDE - 1)
        var sz := clampi(int((pz + HALF_WORLD) / TREE_SECTOR_SIZE), 0, TREE_SECTORS_PER_SIDE - 1)
        return "%d_%d" % [sx, sz]


# ------------------------------------------------------------ impostores
func _prepare_impostors() -> void:
        # Hornear UNA textura de impostor por campo de árboles: se renderiza el
        # prototipo real en un SubViewport transparente y se usa como billboard.
        # En headless (pruebas sin GPU) el horneado no funciona: los impostores
        # se quedan sin crear y los árboles lejanos se ocultan (> 110 m), igual
        # que en el build 107; con xvfb el horneado sí ocurre.
        if DisplayServer.get_name() == "headless":
                print("IMPOSTOR baked=0 reason=headless far_trees_hidden=true")
                return
        if _tree_fields.is_empty():
                return
        for field_name in _tree_fields:
                var texture := await _bake_tree_impostor(field_name)
                if texture == null:
                        continue
                var material := StandardMaterial3D.new()
                material.albedo_texture = texture
                material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
                material.alpha_scissor_threshold = 0.35
                material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
                material.billboard_keep_scale = true
                material.cull_mode = BaseMaterial3D.CULL_DISABLED
                material.roughness = 1.0
                material.metallic = 0.0
                material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
                _tree_impostor_materials[field_name] = material
                var mmi_list: Array = _tree_sector_nodes.get(field_name, [])
                for node_entry in mmi_list:
                        var impostor_mmi: MultiMeshInstance3D = node_entry["impostor"]
                        impostor_mmi.material_override = material
                        impostor_mmi.visible = false
        _impostor_ready = not _tree_impostor_materials.is_empty()
        print("IMPOSTOR baked=%d size=%d real_dist=%.0f far_dist=%.0f" % [
                        _tree_impostor_materials.size(), IMPOSTOR_TEX_SIZE,
                        TREE_REAL_DIST, TREE_IMPOSTOR_DIST])


func _bake_tree_impostor(field_name: String) -> ImageTexture:
        # Render del prototipo (multimesh no necesario: la textura es del modelo
        # base). Cámara frontal, fondo transparente, 2 frames y captura.
        var meshes: Array = []
        for child in get_children():
                if child is MultiMeshInstance3D and String(child.name).begins_with(field_name):
                        var mm: MultiMesh = (child as MultiMeshInstance3D).multimesh
                        if mm != null and mm.mesh != null:
                                meshes.append(mm.mesh)
        if meshes.is_empty():
                return null
        var viewport := SubViewport.new()
        viewport.size = Vector2i(IMPOSTOR_TEX_SIZE, IMPOSTOR_TEX_SIZE)
        viewport.transparent_bg = true
        viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
        var world := World3D.new()
        viewport.world_3d = world
        add_child(viewport)
        var mesh_instance := MeshInstance3D.new()
        mesh_instance.mesh = meshes[0]
        viewport.add_child(mesh_instance)
        var aabb := (meshes[0] as ArrayMesh).get_aabb()
        var height := maxf(aabb.size.y, 1.0)
        var light := DirectionalLight3D.new()
        light.rotation = Vector3(-0.9, 0.6, 0.0)
        light.light_energy = 1.2
        viewport.add_child(light)
        var camera := Camera3D.new()
        viewport.add_child(camera)
        camera.position = Vector3(0.0, aabb.position.y + height * 0.52,
                        height * 1.35 + aabb.size.z * 0.5)
        camera.fov = 42.0
        camera.near = 0.1
        camera.far = height * 8.0
        camera.look_at(Vector3(0.0, aabb.position.y + height * 0.5, 0.0), Vector3.UP)
        camera.make_current()
        var ambient := WorldEnvironment.new()
        var env := Environment.new()
        env.background_mode = Environment.BG_COLOR
        env.background_color = Color(0, 0, 0, 0)
        env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
        env.ambient_light_color = Color(1, 1, 1)
        env.ambient_light_energy = 1.0
        env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
        ambient.environment = env
        viewport.add_child(ambient)
        for frame in range(4):
                await get_tree().process_frame
        await RenderingServer.frame_post_draw
        var image := viewport.get_texture().get_image()
        viewport.queue_free()
        if image == null or image.is_empty():
                return null
        # Recorta el margen transparente para aprovechar la textura completa.
        var rect := image.get_used_rect()
        if rect.size.x > 4 and rect.size.y > 4:
                image = image.get_region(rect)
        var texture := ImageTexture.create_from_image(image)
        print("IMPOSTOR_TEX field=%s size=%dx%d" % [field_name.to_lower(),
                        texture.get_width(), texture.get_height()])
        return texture


func _create_tree_sector_multimeshes(field_name: String, mesh: ArrayMesh,
                shadows: bool, aabb: AABB) -> void:
        var field_transforms: Dictionary = _transforms.get(field_name, {})
        var node_list: Array = []
        for sector_key in field_transforms.keys():
                var list: Array = field_transforms[sector_key]
                if list.is_empty():
                        continue
                var multimesh := MultiMesh.new()
                multimesh.transform_format = MultiMesh.TRANSFORM_3D
                multimesh.mesh = mesh
                multimesh.instance_count = list.size()
                for i in range(list.size()):
                        multimesh.set_instance_transform(i, list[i])
                var mmi := MultiMeshInstance3D.new()
                mmi.name = "%s_%s" % [field_name, sector_key]
                mmi.multimesh = multimesh
                if not shadows:
                        mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                mmi.extra_cull_margin = 8.0
                add_child(mmi)
                # Impostor del mismo sector: quad por árbol, tamaño = copa.
                var impostor := MultiMesh.new()
                impostor.transform_format = MultiMesh.TRANSFORM_3D
                impostor.mesh = _tree_impostor_mesh
                impostor.instance_count = list.size()
                var tree_height := maxf(aabb.size.y, 2.0)
                var tree_width := maxf(maxf(aabb.size.x, aabb.size.z),
                                tree_height * 0.5) * 1.18
                for i in range(list.size()):
                        var xf: Transform3D = list[i]
                        var base := xf.origin
                        impostor.set_instance_transform(i, Transform3D(
                                        Basis().scaled(Vector3(tree_width * xf.basis.get_scale().x,
                                                        tree_height * xf.basis.get_scale().y, 1.0)),
                                        base + Vector3(0.0, tree_height * xf.basis.get_scale().y * 0.50, 0.0)))
                var impostor_mmi := MultiMeshInstance3D.new()
                impostor_mmi.name = "%s_Impostor_%s" % [field_name, sector_key]
                impostor_mmi.multimesh = impostor
                impostor_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                impostor_mmi.visible = false
                add_child(impostor_mmi)
                node_list.append({"real": mmi, "impostor": impostor_mmi,
                                "center": Vector3(
                                        -HALF_WORLD + (float(int(sector_key.split("_")[0])) + 0.5) * TREE_SECTOR_SIZE,
                                        0.0,
                                        -HALF_WORLD + (float(int(sector_key.split("_")[1])) + 0.5) * TREE_SECTOR_SIZE)})
        _tree_sector_nodes[field_name] = node_list


func _create_sector_multimeshes(field_name: String, mesh: ArrayMesh, shadows: bool) -> void:
        var field_transforms: Dictionary = _transforms.get(field_name, {})
        var node_list: Array = []
        for sector_key in field_transforms.keys():
                var list: Array = field_transforms[sector_key]
                if list.is_empty():
                        continue
                var multimesh := MultiMesh.new()
                multimesh.transform_format = MultiMesh.TRANSFORM_3D
                multimesh.mesh = mesh
                multimesh.instance_count = list.size()
                for i in range(list.size()):
                        multimesh.set_instance_transform(i, list[i])
                var mmi := MultiMeshInstance3D.new()
                mmi.name = "%s_%s" % [field_name, sector_key]
                mmi.multimesh = multimesh
                if not shadows:
                        mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                mmi.extra_cull_margin = 8.0
                add_child(mmi)
                node_list.append(mmi)
        _sector_nodes[field_name] = node_list
        # Centros de sector para el apagado por distancia.
        for sz in range(SECTORS_PER_SIDE):
                for sx in range(SECTORS_PER_SIDE):
                        _sector_centers["%d_%d" % [sx, sz]] = Vector3(
                                        -HALF_WORLD + (float(sx) + 0.5) * SECTOR_SIZE, 0.0,
                                        -HALF_WORLD + (float(sz) + 0.5) * SECTOR_SIZE)


func _physics_process(delta: float) -> void:
        # Streaming por sectores: real < 110 m, impostor 110-240 m (árboles con
        # textura horneada), oculto > 240 m; el resto de campos por sectores 250 m.
        _vis_timer += delta
        if _vis_timer < 0.4:
                return
        _vis_timer = 0.0
        var player := get_tree().get_first_node_in_group("player") as Node3D
        if player == null:
                return
        var p := player.global_position
        var visible_instances := 0
        var visible_sectors := 0
        for sector_key in _sector_centers.keys():
                var center: Vector3 = _sector_centers[sector_key]
                if Vector2(center.x - p.x, center.z - p.z).length() < SECTOR_VIS_DIST:
                        visible_sectors += 1
        for field_name in _sector_nodes.keys():
                for mmi in _sector_nodes[field_name]:
                        var sector_key := String(mmi.name).split("_", true, 1)[1]
                        var center: Vector3 = _sector_centers[sector_key]
                        var show := Vector2(center.x - p.x, center.z - p.z).length() < SECTOR_VIS_DIST
                        mmi.visible = show
                        if show:
                                var mm: MultiMesh = mmi.multimesh
                                visible_instances += mm.instance_count
        var impostor_instances := 0
        for field_name in _tree_fields:
                for node_entry in _tree_sector_nodes.get(field_name, []):
                        var center: Vector3 = node_entry["center"]
                        var distance := Vector2(center.x - p.x, center.z - p.z).length()
                        var real_mmi: MultiMeshInstance3D = node_entry["real"]
                        var impostor_mmi: MultiMeshInstance3D = node_entry["impostor"]
                        var show_real := distance < TREE_REAL_DIST
                        var show_impostor := _impostor_ready \
                                        and distance >= TREE_REAL_DIST \
                                        and distance < TREE_IMPOSTOR_DIST
                        real_mmi.visible = show_real
                        impostor_mmi.visible = show_impostor
                        if show_real:
                                visible_instances += real_mmi.multimesh.instance_count
                        if show_impostor:
                                impostor_instances += impostor_mmi.multimesh.instance_count
        var line := "VEGETATION_SECTORS visible=%d/16 instances=%d impostors=%d" % [
                        visible_sectors, visible_instances, impostor_instances]
        if line != _vis_log:
                _vis_log = line
                print(line)


# ------------------------------------------------------------ stats y pruebas

func _print_stats() -> void:
        var parts := PackedStringArray()
        var total := 0
        for key in _counts.keys():
                parts.append("%s=%d" % [key.to_lower(), _counts[key]])
                total += _counts[key]
        print("VEGETATION_STATS " + " ".join(parts) + " total=%d" % total)
        var stats_parts := PackedStringArray()
        if not _stats.is_empty():
                for file in _stats.get("triangles", {}).keys():
                        stats_parts.append("tri_%s=%d" % [file.get_basename(), _stats["triangles"][file]])
                stats_parts.append("tri_assets_total=%d" % _tri_total())
        print("TREE_MODELS=real trees=%d shrubs=%d rocks=%d grass=%d %s" % [
                        _stats.get("trees", 0), _stats.get("shrubs", 0), _stats.get("rocks", 0),
                        _stats.get("grass", 0), " ".join(stats_parts)])
        var wind_instances := 0
        var wind_surface_count := 0
        var wind_field_names := PackedStringArray()
        for field_name in _wind_fields:
                wind_field_names.append(field_name.to_lower())
                wind_surface_count += _wind_surfaces.get(field_name, 0)
                wind_instances += _counts.get(field_name, 0)
        if wind_surface_count > 0:
                print("WIND_SHADER_ACTIVE=true surface=%d fields=%s instances=%d" % [
                                wind_surface_count, ",".join(wind_field_names), wind_instances])


func _tri_total() -> int:
        var total := 0
        for value in _stats.get("triangles", {}).values():
                total += value
        return total


func wait_built(max_frames: int) -> void:
        # La construccion es sincronica: el metodo se conserva para la captura.
        var _frames := max_frames
        _all_done = true


func nearest_tree_view(origin: Vector3) -> Dictionary:
        var best_position := Vector3.ZERO
        var best_distance := INF
        for prop in props_registry:
                if prop["kind"] != "tree":
                        continue
                var d: float = (prop["origin"] as Vector3).distance_to(origin)
                if d < best_distance:
                        best_distance = d
                        best_position = prop["origin"]
        if best_distance == INF:
                return {}
        var direction := (Vector3(best_position.x * 0.4, 0.0, best_position.z * 0.4)
                        - Vector3(best_position.x, 0.0, best_position.z))
        if direction.length() < 0.5:
                direction = Vector3(1.0, 0.0, 0.6)
        direction = direction.normalized()
        var camera_position := best_position + direction * 6.5
        camera_position.y = best_position.y + 2.6
        var target := best_position + Vector3(0.0, 1.8, 0.0)
        return {
                "position": camera_position,
                "target": target,
        }
