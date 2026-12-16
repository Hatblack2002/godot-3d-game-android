# Campo de vegetación colocado con el plugin ProtonScatter 4.2.0 (MIT,
# HungryProton) en modo MultiMesh de instanciado, con reglas por parámetros:
# densidad (amount), pendiente máxima (max_slope del proyector a colisiones),
# variación de escala y giro por instancia. Todo determinista por semilla
# para reproducibilidad en CI.
#
# Orden técnica del propietario: los prototipos de árboles, arbustos y rocas son
# GLB reales descargados en CI (Poly Haven, CC0, simplificados con
# gltf-transform a <= 6000/2000/1500 tris; ver tools/download_vegetation.py y
# ASSETS_MANIFEST.md). Solo flores y matas siguen siendo mallas procedurales
# propias (no se consideran árboles/arbustos/rocas). Las superficies de copa
# (foliage*) reciben foliage_wind.gdshader; el tronco conserva el material
# original y no se mueve.
extends Node3D

const ScatterScript := preload("res://addons/proton_scatter/src/scatter.gd")
const ItemScript := preload("res://addons/proton_scatter/src/scatter_item.gd")
const ShapeScript := preload("res://addons/proton_scatter/src/scatter_shape.gd")
const BoxScript := preload("res://addons/proton_scatter/src/shapes/box_shape.gd")
const StackScript := preload("res://addons/proton_scatter/src/stack/modifier_stack.gd")
const CreateRandom := preload("res://addons/proton_scatter/src/modifiers/create_inside_random.gd")
const ProjectOnColliders := preload("res://addons/proton_scatter/src/modifiers/project_on_geometry.gd")
const RandomizeTransforms := preload("res://addons/proton_scatter/src/modifiers/randomize_transforms.gd")
const PrototypesScript := preload("res://scripts/vegetation_prototypes.gd")
const WindShader := preload("res://scripts/foliage_wind.gdshader")

const AREA := 360.0
const BUILD_TIMEOUT_FRAMES := 1500
# Los puntos se crean en una losa POR ENCIMA de la cumbre más alta (y ~ 13..21):
# un punto bajo tierra hace que el rayo descendente nazca dentro del trimesh y
# falle, lo que redujo a la mitad los conteos en el build #46.
const SPAWN_CENTER := Vector3(0, 17, 0)
const SPAWN_SIZE_Y := 8.0

var _factory: Node
var _scatters: Array = []
var _counts: Dictionary = {}
var _wind_surfaces: Dictionary = {}
var _wind_fields: Array = []
var _stats: Dictionary = {}
var _all_done := false
var _stats_line := "VEGETATION_STATS pending=1"


func _ready() -> void:
        _factory = PrototypesScript.new()
        _factory.name = "PrototypeFactory"
        add_child(_factory)
        _stats = _load_stats()
        # campo, prototipo, cantidad, pendiente_max, var_escala, semilla, sombras,
        # inclinacion aleatoria, alinear_a_normal, altura_objetivo_en_metros.
        # Orden 0.3.2: la escala del prototipo se NORMALIZA por altura real del
        # GLB (medida al instanciar) para que ninguna instancia crezca hasta
        # cúpulas gigantes (defecto del build #68: RocksB base_scale=6.0).
        _add_field("Pines", "glb:tree_b", 75, 32.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.40, 12345, true,
                        Vector3(0, 360, 0), false, 8.5)
        _add_field("BroadleafTrees", "glb:tree_a", 65, 28.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.40, 23456, true,
                        Vector3(0, 360, 0), false, 7.0)
        _add_field("ShrubsA", "glb:shrub_a", 80, 36.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.40, 34567, false,
                        Vector3(0, 360, 0), false, 1.4)
        _add_field("ShrubsB", "glb:shrub_b", 80, 30.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.40, 45678, false,
                        Vector3(0, 360, 0), false, 1.3)
        _add_field("RocksA", "glb:rock_a", 40, 85.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.35, 54321, true,
                        Vector3(12, 360, 12), true, 1.5)
        _add_field("RocksB", "glb:rock_b", 40, 85.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.35, 65432, true,
                        Vector3(12, 360, 12), true, 1.4)
        _add_field("RocksC", "glb:rock_c", 40, 80.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.35, 76543, true,
                        Vector3(12, 360, 12), true, 1.6)
        _add_field("FlowersWhite", "proto:FlowerWhite", 480, 20.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.45, 87654, false,
                        Vector3(0, 360, 0), false, 1.0)
        _add_field("FlowersYellow", "proto:FlowerYellow", 380, 20.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.45, 97654, false,
                        Vector3(0, 360, 0), false, 1.0)
        _add_field("FlowersRed", "proto:FlowerRed", 300, 20.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.45, 98765, false,
                        Vector3(0, 360, 0), false, 1.0)
        _add_field("GrassTufts", "proto:GrassTuft", 1400, 42.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.50, 43210, false,
                        Vector3(0, 360, 0), false, 1.0)


func _load_stats() -> Dictionary:
        var path := "res://assets/vegetation/vegetation_stats.json"
        if not FileAccess.file_exists(path):
                return {}
        var text := FileAccess.get_file_as_string(path)
        var data: Variant = JSON.parse_string(text)
        return data if data is Dictionary else {}


func _build_prototype(field_name: String, spec: String, target_height_m: float) -> Node3D:
        var root := Node3D.new()
        root.name = "Prototype"
        if spec.begins_with("glb:"):
                var glb_name := spec.trim_prefix("glb:")
                var packed := load("res://assets/vegetation/%s.glb" % glb_name) as PackedScene
                if packed == null:
                        push_error("GLB de vegetación no encontrado: " + glb_name)
                        return root
                var model := packed.instantiate() as Node3D
                root.add_child(model)
                var height := _measure_height(model)
                # Normaliza: la instancia final mide target_height_m sin importar
                # la escala nativa del GLB (orden 0.3.2, anti "cúpula gigante").
                var final_scale := 1.0
                if height > 0.1:
                        final_scale = target_height_m / height
                        root.scale = Vector3.ONE * final_scale
                print("PROTO_HEIGHT field=%s native=%.2fm target=%.2fm scale=%.2f" % [
                        field_name.to_lower(), height, target_height_m, final_scale])
                # La máscara del shader de viento divide VERTEX.y por la altura
                # del modelo en espacio LOCAL (glTF viene en metros), por eso
                # se pasa la altura nativa, no la escalada.
                var foliage_surfaces := _apply_foliage_wind(model, height)
                if foliage_surfaces > 0:
                        _wind_surfaces[field_name] = foliage_surfaces
        else:
                var proto := _factory.call("build_prototype", spec.trim_prefix("proto:")) as Node3D
                root.add_child(proto)
                root.scale = Vector3.ONE * target_height_m
        return root


func _apply_foliage_wind(model: Node3D, model_height: float) -> int:
        # Recorre las superficies del GLB; si el nombre del material contiene
        # leaf/foliage/crown (las herramientas de descarga normalizan a foliage*),
        # duplica como ShaderMaterial con el shader de viento copiando albedo,
        # normal y ORM del material original. El tronco queda con su material.
        var applied := 0
        var stack: Array = [[model, Transform3D()]]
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
                                for i in mesh.get_surface_count():
                                        var material := mi.get_surface_override_material(i)
                                        if material == null and mesh is ArrayMesh:
                                                material = mesh.surface_get_material(i)
                                        if material is StandardMaterial3D:
                                                var std := material as StandardMaterial3D
                                                var lower := std.resource_name.to_lower() if std.resource_name != "" else _material_name_of(mesh, i)
                                                if not _is_foliage_name(lower):
                                                        continue
                                                var smat := ShaderMaterial.new()
                                                smat.shader = WindShader
                                                smat.set_shader_parameter("albedo_tex", std.albedo_texture)
                                                # Los GLB de Quaternius traen solo albedo en
                                                # la copa (el tronco sí trae normal); sin
                                                # textura se asigna un plano 1x1 para no
                                                # depender del default del motor.
                                                smat.set_shader_parameter("normal_tex",
                                                        std.normal_texture if std.normal_texture != null
                                                        else _flat_texture(Color(0.5, 0.5, 1.0)))
                                                smat.set_shader_parameter("orm_tex",
                                                        std.roughness_texture if std.roughness_texture != null
                                                        else _flat_texture(Color.WHITE))
                                                smat.set_shader_parameter("uv_scale", 1.0)
                                                smat.set_shader_parameter("tree_height", max(model_height, 0.5))
                                                smat.set_shader_parameter("wind_strength", 0.10)
                                                smat.set_shader_parameter("wind_speed", 1.8)
                                                smat.set_shader_parameter("wind_frequency", 0.35)
                                                if mesh is ArrayMesh:
                                                        mesh.surface_set_material(i, smat)
                                                mi.set_surface_override_material(i, smat)
                                                applied += 1
                for child in node.get_children():
                        stack.append([child, xform])
        return applied


func _material_name_of(mesh: Mesh, surface: int) -> String:
        var material := mesh.surface_get_material(surface)
        return material.resource_name.to_lower() if material != null else ""


func _flat_texture(color: Color) -> ImageTexture:
        # Textura 1x1 para sustituir mapas ausentes (normal plano, ORM blanco):
        # determinista y sin depender del comportamiento de samplers sin bindear.
        var image := Image.create(1, 1, false, Image.FORMAT_RGB8)
        image.fill(color)
        return ImageTexture.create_from_image(image)


func _is_foliage_name(name: String) -> bool:
        return "leaf" in name or "foliage" in name or "crown" in name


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
                        var lp := xform * aabb.position
                        var lp2 := xform * (aabb.position + Vector3(aabb.size.x, 0, 0))
                        var lp3 := xform * (aabb.position + Vector3(0, aabb.size.y, 0))
                        var lp4 := xform * (aabb.position + Vector3(0, 0, aabb.size.z))
                        var lp5 := xform * (aabb.position + aabb.size)
                        for p in [lp, lp2, lp3, lp4, lp5]:
                                low = min(low, p.y)
                                high = max(high, p.y)
                for child in current.get_children():
                        stack.append([child, xform])
        if low == INF or high == -INF:
                return 3.0
        return max(high - low, 0.1)


func _add_field(field_name: String, proto_spec: String, amount: int,
                max_slope_deg: float, size: Vector3, scale_variation: float,
                seed_value: int, shadows: bool, rotation_amplitude: Vector3,
                align_normal := false, base_scale := 1.0) -> void:
        var scatter := ScatterScript.new()
        scatter.name = field_name
        scatter.render_mode = 0
        scatter.use_chunks = false
        scatter.global_seed = seed_value
        scatter.force_rebuild_on_load = true
        scatter.enable_updates_in_game = false
        scatter.dbg_disable_thread = true

        var shape_node := ShapeScript.new()
        shape_node.name = field_name + "Shape"
        var box := BoxScript.new()
        box.size = size
        shape_node.shape = box
        shape_node.position = SPAWN_CENTER
        scatter.add_child(shape_node)

        var item := ItemScript.new()
        item.name = field_name + "Item"
        item.source = 0
        item.lod_generate = false
        if not shadows:
                item.override_cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var prototype := _build_prototype(field_name, proto_spec, base_scale)
        prototype.name = "Prototype"
        prototype.visible = false
        item.add_child(prototype)
        item.path = "Prototype"
        scatter.add_child(item)

        var stack := StackScript.new()
        var create := CreateRandom.new()
        create.amount = amount
        stack.add(create)
        var project := ProjectOnColliders.new()
        project.ray_direction = Vector3.DOWN
        project.ray_length = 45.0
        project.ray_offset = 1.5
        project.remove_points_on_miss = true
        project.max_slope = max_slope_deg
        project.align_with_collision_normal = align_normal
        stack.add(project)
        var variation := RandomizeTransforms.new()
        variation.rotation = rotation_amplitude
        variation.scale = Vector3(scale_variation, scale_variation, scale_variation)
        stack.add(variation)
        scatter.modifier_stack = stack

        scatter.build_completed.connect(_on_field_built.bind(field_name), CONNECT_DEFERRED)
        add_child(scatter)
        _scatters.append(scatter)


func _count_field_instances(scatter: Node3D) -> int:
        var total := 0
        var stack: Array = [scatter]
        while not stack.is_empty():
                var node: Node = stack.pop_back()
                stack.append_array(node.get_children())
                if node is MultiMeshInstance3D and node.multimesh != null:
                        total += node.multimesh.instance_count
        return total


func _on_field_built(field_name: String) -> void:
        var scatter := get_node_or_null(NodePath(field_name)) as Node3D
        if scatter == null:
                return
        _counts[field_name] = _count_field_instances(scatter)
        if _counts.size() == _scatters.size():
                _all_done = true
                _print_stats()


func _print_stats() -> void:
        var parts := PackedStringArray()
        var total := 0
        for key in _counts.keys():
                parts.append("%s=%d" % [key.to_lower(), _counts[key]])
                total += _counts[key]
        _stats_line = "VEGETATION_STATS " + " ".join(parts) + " total=%d" % total
        print(_stats_line)
        # Orden técnica: TREE_MODELS=real, conteo de instancias y triángulos.
        var stats_parts := PackedStringArray()
        if not _stats.is_empty():
                for file in _stats.get("triangles", {}).keys():
                        stats_parts.append("tri_%s=%d" % [file.get_basename(), _stats["triangles"][file]])
                stats_parts.append("tri_assets_total=%d" % _tri_total())
        print("TREE_MODELS=real trees=%d shrubs=%d rocks=%d %s" % [
                _stats.get("trees", 0), _stats.get("shrubs", 0), _stats.get("rocks", 0),
                " ".join(stats_parts)])
        # Orden técnica: viento activo en las copas, con superficies e instancias.
        var wind_instances := 0
        var wind_surface_count := 0
        var wind_field_names := PackedStringArray()
        for field_name in _wind_surfaces.keys():
                wind_field_names.append(field_name.to_lower())
                wind_surface_count += _wind_surfaces[field_name]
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
        var frames := 0
        while frames < max_frames and not _all_done:
                await get_tree().process_frame
                frames += 1


func _iter_multimeshes(scatter: Node3D) -> Array:
        var found: Array = []
        var stack: Array = [scatter]
        while not stack.is_empty():
                var node: Node = stack.pop_back()
                stack.append_array(node.get_children())
                if node is MultiMeshInstance3D and node.multimesh != null:
                        found.append(node.multimesh)
        return found


func nearest_tree_view(origin: Vector3) -> Dictionary:
        # Devuelve una posicion de camara mirando al arbol mas cercano al origen.
        # Determinista porque las semillas son fijas.
        var best_position := Vector3.ZERO
        var best_distance := INF
        for field_name in ["Pines", "BroadleafTrees"]:
                var scatter := get_node_or_null(NodePath(field_name)) as Node3D
                if scatter == null:
                        continue
                for multimesh in _iter_multimeshes(scatter):
                        var count: int = multimesh.instance_count
                        for i in count:
                                var t: Transform3D = multimesh.get_instance_transform(i)
                                var d: float = t.origin.distance_to(origin)
                                if d < best_distance:
                                        best_distance = d
                                        best_position = t.origin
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
