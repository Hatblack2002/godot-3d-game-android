# Campo de vegetación colocado con el plugin ProtonScatter 4.2.0 (MIT,
# HungryProton) en modo MultiMesh de instanciado, con reglas por parámetros:
# densidad (amount), pendiente máxima (max_slope del proyector a colisiones),
# variación de escala y giro por instancia. Todo determinista por semilla
# para reproducibilidad en CI.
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
var _all_done := false
var _stats_line := "VEGETATION_STATS pending=1"


func _ready() -> void:
        _factory = PrototypesScript.new()
        _factory.name = "PrototypeFactory"
        add_child(_factory)
        # campo, prototipo, cantidad, pendiente_max, var_escala, semilla, sombras,
        # inclinacion aleatoria. Cantidades dimensionadas para las pérdidas del
        # filtro de pendiente (medidas en CI con la captura del build #46).
        _add_field("Pines", "PineTree", 240, 32.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.55, 12345, true, Vector3(0, 360, 0))
        _add_field("BroadleafTrees", "BroadleafTree", 230, 28.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.5, 23456, true, Vector3(0, 360, 0))
        _add_field("Bushes", "Bush", 380, 36.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.6, 34567, true, Vector3(0, 360, 0))
        _add_field("FlowersWhite", "FlowerWhite", 480, 20.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.45, 45678, false, Vector3(0, 360, 0))
        _add_field("FlowersYellow", "FlowerYellow", 380, 20.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.45, 56789, false, Vector3(0, 360, 0))
        _add_field("FlowersRed", "FlowerRed", 300, 20.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.45, 67890, false, Vector3(0, 360, 0))
        _add_field("GrassTufts", "GrassTuft", 1400, 42.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.5, 78901, false, Vector3(0, 360, 0))
        _add_field("Rocks", "Rock", 200, 85.0,
                        Vector3(AREA, SPAWN_SIZE_Y, AREA), 0.6, 89012, true, Vector3(12, 360, 12),
                        true)


func _add_field(field_name: String, proto_name: String, amount: int,
                max_slope_deg: float, size: Vector3, scale_variation: float,
                seed_value: int, shadows: bool, rotation_amplitude: Vector3,
                align_normal := false) -> void:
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
        var prototype := _factory.call("build_prototype", proto_name) as Node3D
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
        var camera_position := best_position + direction * 5.5
        camera_position.y = best_position.y + 2.2
        var target := best_position + Vector3(0.0, 1.4, 0.0)
        return {
                "position": camera_position,
                "target": target,
        }
