# ORDEN TECNICA 0.4 punto 4 — pasto 3D REAL (fin del "pasto pintado verde").
#
# Manojos de hierba como mallas reales con textura recortada (GLB de Quaternius
# "Stylized Nature", CC0: Grass_Common_Tall y Grass_Wispy_Tall, textura con
# canal alfa + alpha scissor en el shader), instanciados con MultiMesh:
#   - Densidad alta CERCA del jugador: region circular de 34 m alrededor del
#     jugador, re-sembrada cuando se aleja 9 m del centro anterior.
#   - Desvanecimiento a distancia: el shader de viento (foliage_wind.gdshader)
#     reduce el alfa entre fade_start y fade_distance y el recorte alfa elimina
#     las matas de forma progresiva.
#   - Viento: mismo shader de viento de la copa (desplazamiento por vertices).
#   - El suelo con su textura fotografica queda DEBAJO (splat shader intacto).
extends Node3D

const WindShader := preload("res://scripts/foliage_wind.gdshader")

const GRASS_RADIUS := 26.0
const GRASS_COUNT := 850
const RESCATTER_DISTANCE := 9.0
const FADE_START_RATIO := 0.55
const MIN_HEIGHT := 1.2   # no en la arena mojada ni bajo el agua
const MAX_SLOPE := 30.0
# ORDEN 0.7 punto 1: pasto 30 a 60 cm (medido sobre la malla nativa, la
# variación por instancia 0.85-1.15 mantiene el MÁXIMO en 0.598 m < 0.825 m
# = mitad de la altura de los ojos 1.65 m; la prueba validate_scale.py
# FALLA si el pasto supera esa mitad).
const SPECIES := [
        {"file": "grass_a.glb", "share": 0.60, "height": 0.52, "seed": 777001},
        {"file": "grass_b.glb", "share": 0.40, "height": 0.38, "seed": 777002},
]
const INSTANCE_SCALE_MIN := 0.85
const INSTANCE_SCALE_MAX := 1.15

var player: Node3D
var _world: Node3D
var _species_data: Array = []   # {mesh, height}
var _multimeshes: Array = []    # MultiMesh por especie
var _center := Vector3(INF, 0, INF)
var _rescatter_index := 0
var _built := false
var _check_timer := 0.0


func _ready() -> void:
        _world = get_parent()
        for species in SPECIES:
                var packed := load("res://assets/vegetation/%s" % species["file"]) as PackedScene
                if packed == null:
                        push_error("GLB de pasto no encontrado: " + species["file"])
                        continue
                var model := packed.instantiate() as Node3D
                var native_height := _measure_height(model)
                var final_scale: float = species["height"] / maxf(native_height, 0.1)
                model.scale = Vector3.ONE * final_scale
                var merged := _merge_species(model, species["height"])
                _species_data.append({"mesh": merged, "count": 0})


func _merge_species(model: Node3D, target_height: float) -> ArrayMesh:
        var merged := ArrayMesh.new()
        var stack: Array = [[model, Transform3D.IDENTITY]]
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
                                        arrays[Mesh.ARRAY_VERTEX] = _transform_vertices(arrays[Mesh.ARRAY_VERTEX], xform)
                                        if arrays[Mesh.ARRAY_NORMAL] != null:
                                                arrays[Mesh.ARRAY_NORMAL] = _transform_normals(arrays[Mesh.ARRAY_NORMAL], xform)
                                        var surface_index := merged.get_surface_count()
                                        merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
                                        if material != null:
                                                merged.surface_set_material(surface_index, material)
                for child in node.get_children():
                        stack.append([child, xform])
        # Viento + fade en TODAS las superficies del pasto (su material es foliage*).
        for s in range(merged.get_surface_count()):
                var material := merged.surface_get_material(s)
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
                smat.set_shader_parameter("tree_height", maxf(target_height, 0.5))
                smat.set_shader_parameter("wind_strength", 0.055)
                smat.set_shader_parameter("wind_speed", 2.3)
                smat.set_shader_parameter("wind_frequency", 0.9)
                smat.set_shader_parameter("fade_distance", GRASS_RADIUS * 1.02)
                smat.set_shader_parameter("fade_start", GRASS_RADIUS * FADE_START_RATIO)
                merged.surface_set_material(s, smat)
        return merged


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
                        var p_low := xform * aabb.position
                        var p_high := xform * (aabb.position + Vector3(0.0, aabb.size.y, 0.0))
                        low = minf(low, p_low.y)
                        high = maxf(high, p_high.y)
                for child in current.get_children():
                        stack.append([child, xform])
        if low == INF or high == -INF:
                return 1.0
        return maxf(high - low, 0.1)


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


func _flat_texture(color: Color) -> ImageTexture:
        var image := Image.create(1, 1, false, Image.FORMAT_RGB8)
        image.fill(color)
        return ImageTexture.create_from_image(image)


func _process(delta: float) -> void:
        if player == null:
                player = get_tree().get_first_node_in_group("player")
        if player == null or _species_data.is_empty():
                return
        _check_timer += delta
        if not _built:
                _rescatter(player.global_position)
                return
        if _check_timer < 0.5:
                return
        _check_timer = 0.0
        var flat := Vector2(player.global_position.x, player.global_position.z)
        var center_flat := Vector2(_center.x, _center.z)
        if flat.distance_to(center_flat) > RESCATTER_DISTANCE:
                _rescatter(player.global_position)


func _rescatter(center: Vector3) -> void:
        _center = center
        _rescatter_index += 1
        var rng := RandomNumberGenerator.new()
        # Semilla cuantizada: volver a una zona reproduce el mismo pasto.
        rng.seed = 777000 + int(center.x / RESCATTER_DISTANCE) * 31 + int(center.z / RESCATTER_DISTANCE) * 17
        var per_species := 0
        for index in range(_species_data.size()):
                var data: Dictionary = _species_data[index]
                var species: Dictionary = SPECIES[index]
                var count := int(round(float(GRASS_COUNT) * float(species["share"])))
                var multimesh: MultiMesh
                if index >= _multimeshes.size():
                        multimesh = MultiMesh.new()
                        multimesh.transform_format = MultiMesh.TRANSFORM_3D
                        multimesh.mesh = data["mesh"]
                        multimesh.instance_count = count
                        var mmi := MultiMeshInstance3D.new()
                        mmi.name = "GrassMultimesh%d" % index
                        mmi.multimesh = multimesh
                        mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                        mmi.extra_cull_margin = 6.0
                        add_child(mmi)
                        _multimeshes.append(multimesh)
                else:
                        multimesh = _multimeshes[index]
                var hidden := Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0.0, -1000.0, 0.0))
                var placed := 0
                for i in range(count):
                        var angle := rng.randf_range(0.0, TAU)
                        var radius := GRASS_RADIUS * sqrt(rng.randf())
                        var px := center.x + cos(angle) * radius
                        var pz := center.z + sin(angle) * radius
                        var h := _height_at(px, pz)
                        var ok := h > MIN_HEIGHT and _slope_ok(px, pz)
                        if not ok:
                                multimesh.set_instance_transform(i, hidden)
                                continue
                        var scale := rng.randf_range(INSTANCE_SCALE_MIN, INSTANCE_SCALE_MAX)
                        var yaw := rng.randf_range(0.0, TAU)
                        multimesh.set_instance_transform(i, Transform3D(
                                        Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale),
                                        Vector3(px, h, pz)))
                        placed += 1
                data["count"] = placed
                per_species += placed
        if not _built:
                _built = true
                print("GRASS_3D active=true instances=%d radius=%.0f rescatter=%.0f species=%d wind=true fade=%.0f asset=quaternius_grass" % [
                                per_species, GRASS_RADIUS, RESCATTER_DISTANCE, _species_data.size(),
                                GRASS_RADIUS * 1.02])
                # Auditoría de escala (orden 0.7 punto 1): rango REAL de altura
                # del pasto instanciado (malla nativa × escala por instancia).
                var g_min := INF
                var g_max := 0.0
                for index in range(_species_data.size()):
                        var species: Dictionary = SPECIES[index]
                        g_min = minf(g_min, float(species["height"]) * INSTANCE_SCALE_MIN)
                        g_max = maxf(g_max, float(species["height"]) * INSTANCE_SCALE_MAX)
                print("SCALE_AUDIT kind=grass min=%.3f max=%.3f limit=%.3f" % [
                                g_min, g_max, 0.825])
        else:
                print("GRASS_RESCATTER index=%d center=%.1f,%.1f instances=%d" % [
                                _rescatter_index, center.x, center.z, per_species])


func _height_at(x: float, z: float) -> float:
        if _world != null and _world.has_method("height_at"):
                return _world.call("height_at", x, z)
        return 0.0


func _slope_ok(x: float, z: float) -> bool:
        if _world != null and _world.has_method("slope_angle_deg"):
                return float(_world.call("slope_angle_deg", x, z)) <= MAX_SLOPE
        return true
