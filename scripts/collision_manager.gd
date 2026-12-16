# ORDEN TECNICA 0.4 punto 1 — colisiones REALES en TODO, con presupuesto movil.
#
# El terreno ya tenia HeightMapShape3D; los MultiMesh NO traen colision, asi que
# este gestor genera colisiones SOLO para los objetos cercanos al jugador y las
# libera al alejarse:
#   - Arboles (por tipo): cilindro ajustado al tronco (radio y altura medidos
#     de las superficies trunk* del GLB por vegetation_field.gd).
#   - Rocas (por tipo): hull CONVEXO simplificado de su malla (NO una caja):
#     puntos del prototipo -> Geometry3D.convex_hull, transformados por
#     instancia (yaw + escala).
#   - Arbustos, flores y pasto: SIN colision (orden explicita).
# Radio de creacion 40 m; liberacion a 52 m (histéresis); tope de 90 cuerpos.
extends Node3D

const CREATE_RADIUS := 40.0
const RELEASE_RADIUS := 52.0
const MAX_ACTIVE := 90
const SCAN_INTERVAL := 0.25

var field: Node3D   # VegetationField con props_registry y proto_shapes
var _active: Dictionary = {}   # indice de prop -> StaticBody3D
var _timer := 0.0
var _logged_ready := false
var _last_log := ""


func _ready() -> void:
        field = get_parent().get_node_or_null("VegetationField")
        if field == null:
                push_error("CollisionManager sin VegetationField (registro de props)")
        add_to_group("collision_manager")


func _physics_process(delta: float) -> void:
        if field == null:
                return
        var registry: Array = field.get("props_registry")
        if registry == null or registry.is_empty():
                return
        if not _logged_ready:
                _logged_ready = true
                var trees := 0
                var rocks := 0
                for prop in registry:
                        if prop["kind"] == "tree":
                                trees += 1
                        elif prop["kind"] == "rock":
                                rocks += 1
                print("COLLISION_REGISTRY props=%d trees=%d rocks=%d create_radius=%.0f release_radius=%.0f" % [
                                registry.size(), trees, rocks, CREATE_RADIUS, RELEASE_RADIUS])
        _timer += delta
        if _timer < SCAN_INTERVAL:
                return
        _timer = 0.0
        var player := get_tree().get_first_node_in_group("player") as Node3D
        if player == null:
                return
        var p := player.global_position
        var created := 0
        var released := 0
        for index in range(registry.size()):
                var prop: Dictionary = registry[index]
                var origin: Vector3 = prop["origin"]
                var flat := Vector2(origin.x - p.x, origin.z - p.z)
                var inside := flat.length() <= CREATE_RADIUS
                var exists := _active.has(index)
                if inside and not exists and _active.size() < MAX_ACTIVE:
                        var body := _create_body(prop)
                        if body != null:
                                add_child(body)
                                _active[index] = body
                                created += 1
                elif (not inside) and exists and flat.length() > RELEASE_RADIUS:
                        (_active[index] as StaticBody3D).queue_free()
                        _active.erase(index)
                        released += 1
        if created > 0 or released > 0 or _last_log == "":
                var line := "PROXIMITY_COLLISION active=%d created=%d released=%d" % [
                                _active.size(), created, released]
                if line != _last_log:
                        _last_log = line
                        print(line)


func _create_body(prop: Dictionary) -> StaticBody3D:
        var proto: String = prop["proto"]
        var shapes: Dictionary = field.get("proto_shapes")
        if not shapes.has(proto):
                return null
        var shape_data: Dictionary = shapes[proto]
        var origin: Vector3 = prop["origin"]
        var scale: float = prop["scale"]
        var body := StaticBody3D.new()
        body.name = "PropCollision"
        body.collision_layer = 1
        body.collision_mask = 0
        var collision_shape := CollisionShape3D.new()
        body.add_child(collision_shape)
        if prop["kind"] == "tree":
                var trunk_radius: float = float(shape_data.get("trunk_radius", 0.35)) * scale
                var trunk_height: float = float(shape_data.get("trunk_height", 4.0)) * scale
                var cylinder := CylinderShape3D.new()
                cylinder.radius = maxf(trunk_radius, 0.18)
                cylinder.height = maxf(trunk_height, 1.0)
                collision_shape.shape = cylinder
                body.position = origin + Vector3(0.0, cylinder.height * 0.5, 0.0)
        elif prop["kind"] == "rock":
                # Compuesto de esferas encajadas al hull de la malla: el solver
                # de GodotPhysics 4.8 ignora el radio de la capsula contra
                # ConvexPolygonShape3D (runs 93-98) y el jugador atravesaba la
                # roca. SphereShape3D colisiona correctamente.
                var spheres: Array = shape_data.get("spheres", [])
                if spheres.is_empty():
                        return null
                var basis := Basis(Vector3.UP, float(prop["yaw"]))
                var fitted := false
                for sphere in spheres:
                        var center: Vector3 = sphere["center"]
                        var radius: float = float(sphere["radius"]) * scale
                        if radius < 0.12:
                                continue
                        if not fitted:
                                collision_shape.shape = SphereShape3D.new()
                                (collision_shape.shape as SphereShape3D).radius = radius
                                collision_shape.position = basis * (center * scale)
                                fitted = true
                        else:
                                var extra := CollisionShape3D.new()
                                var extra_sphere := SphereShape3D.new()
                                extra_sphere.radius = radius
                                extra.shape = extra_sphere
                                extra.position = basis * (center * scale)
                                body.add_child(extra)
                if not fitted:
                        return null
                body.position = origin
        else:
                return null
        return body
