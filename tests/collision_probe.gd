extends SceneTree
# ORDEN TECNICA 0.4 punto 1 y 2 — prueba headless de colisiones y limites.
#
# 1) CONTRA UN ARBOL Y UNA ROCA DE CADA TIPO: el jugador se coloca a 4.5 m del
#    prop mas cercano de cada prototipo (tree_a, tree_b, rock_a, rock_b,
#    rock_c), corre hacia el y NO PUEDE ATRAVESARLO:
#    - arbol: cilindro del tronco -> min_dist >= trunk_radius*scale + 0.35 - 0.12
#    - roca: hull convexo -> min_dist >= 0.45 * radius*scale (no cruza el centro)
# 2) MURO INVISIBLE: el jugador nada hacia +X desde x=530 y el muro a 560 lo
#    bloquea; su Y nunca baja de -17 (el plano mundial evita la caida al vacio).
# 3) NADO: en agua profunda el estado swim=true y la velocidad < 3.5 m/s
#    (mas lento que correr, orden 0.4 punto 2).
# Imprime COLLISION_TEST x5, WATER_TEST y BORDER_TEST; termina 0 (ok) o 2.

const PROTO_ORDER := [
        ["tree_a", "tree"], ["tree_b", "tree"],
        ["rock_a", "rock"], ["rock_b", "rock"], ["rock_c", "rock"],
]


func _initialize() -> void:
        call_deferred("_run")

func _run() -> void:
        var packed := load("res://Main.tscn") as PackedScene
        if packed == null:
                print("COLLISION_PROBE fail=true reason=main_scene_missing")
                quit(2)
                return
        var world := packed.instantiate()
        root.add_child(world)
        for frame in range(30):
                await process_frame
        var player := world.get_node_or_null("Player") as CharacterBody3D
        var field := world.get_node_or_null("VegetationField")
        if player == null or field == null:
                print("COLLISION_PROBE fail=true reason=missing_nodes")
                quit(2)
                return
        var registry: Array = field.get("props_registry")
        var shapes: Dictionary = field.get("proto_shapes")
        if registry == null or registry.is_empty() or shapes.is_empty():
                print("COLLISION_PROBE fail=true reason=empty_registry")
                quit(2)
                return
        var ok := true
        for entry in PROTO_ORDER:
                ok = (await _test_prop(world, player, registry, shapes, entry[0], entry[1])) and ok
        ok = (await _test_water_and_border(player)) and ok
        print("COLLISION_PROBE ok=%s" % ("true" if ok else "false"))
        quit(0 if ok else 2)

func _test_prop(world: Node, player: CharacterBody3D, registry: Array,
                shapes: Dictionary, proto: String, kind: String) -> bool:
        # Prop mas cercano al origen de ese prototipo.
        var best: Dictionary = {}
        var best_d := INF
        for prop in registry:
                if prop["proto"] != proto:
                        continue
                var origin: Vector3 = prop["origin"]
                var d := Vector2(origin.x, origin.z).length()
                if d < best_d:
                        best_d = d
                        best = prop
        if best.is_empty():
                print("COLLISION_TEST proto=%s ok=false reason=no_instance" % proto)
                return false
        var origin: Vector3 = best["origin"]
        var scale: float = best["scale"]
        var shape_data: Dictionary = shapes.get(proto, {})
        # Colocar al jugador a 4.5 m en terreno libre, mirando al prop.
        var direction := Vector3(1.0, 0.0, 0.35).normalized()
        # Umbral EXACTO por direccion: la distancia a la que se detiene la
        # capsula depende de la extension del hull EN LA DIRECCION de
        # aproximacion (no del radio maximo, que vale solo para el punto mas
        # ancho de la roca). Soporte = max(dot(punto_hull_rotado, direccion)).
        var support := 0.0
        if kind == "tree":
                support = float(shape_data.get("trunk_radius", 0.3)) * scale
        else:
                var points: PackedVector3Array = shape_data.get("convex_points",
                        PackedVector3Array())
                var basis := Basis(Vector3.UP, float(best["yaw"])).scaled(
                        Vector3.ONE * scale)
                for p in points:
                        var wp: Vector3 = basis * p
                        var d := wp.x * direction.x + wp.z * direction.z
                        support = maxf(support, d)
                if support <= 0.0:
                        support = float(shape_data.get("hull_radius", 0.5)) * scale
        var blocked_radius := support + 0.35
        var start := Vector3(origin.x - direction.x * 4.5, 0.0, origin.z - direction.z * 4.5)
        var ground: float = world.call("height_at", start.x, start.z)
        start.y = ground + 0.6
        player.velocity = Vector3.ZERO
        player.global_position = start
        player.set("camera_yaw", atan2(-direction.x, -direction.z))
        player.set("camera_pitch", 0.0)
        for frame in range(20):
                await physics_frame
        player.set("input_dir", Vector2(0.0, 1.0))
        var min_dist := INF
        for frame in range(120):
                await physics_frame
                var flat := Vector2(player.global_position.x - origin.x,
                                player.global_position.z - origin.z)
                min_dist = minf(min_dist, flat.length())
        player.set("input_dir", Vector2.ZERO)
        for frame in range(10):
                await physics_frame
        var min_dist_allowed := blocked_radius - 0.12
        var crossed_center := min_dist < blocked_radius * 0.45
        var blocked := min_dist >= min_dist_allowed and not crossed_center
        print("COLLISION_TEST proto=%s kind=%s min_dist=%.2f blocked_radius=%.2f crossed=%s blocked=%s ok=%s" % [
                        proto, kind, min_dist, blocked_radius,
                        "true" if crossed_center else "false",
                        "true" if blocked else "false",
                        "true" if blocked else "false"])
        return blocked

func _test_water_and_border(player: CharacterBody3D) -> bool:
        # NADO: agua profunda cerca de la costa (+X); estado y velocidad.
        player.velocity = Vector3.ZERO
        player.global_position = Vector3(500.0, -0.8, 40.0)
        player.set("camera_yaw", -PI / 2.0)
        player.set("camera_pitch", 0.0)
        for frame in range(50):
                await physics_frame
        var swimming := bool(player.get("swim_state"))
        player.set("input_dir", Vector2(0.0, 0.6))
        for frame in range(110):
                await physics_frame
        var hspeed := Vector2(player.velocity.x, player.velocity.z).length()
        var speed_ok := swimming and hspeed > 0.4 and hspeed < 3.5
        print("WATER_TEST swim=%s speed=%.2f speed_ok=%s" % [
                        "true" if swimming else "false", hspeed,
                        "true" if speed_ok else "false"])
        # MURO INVISIBLE: nadar hacia +X desde 10 m del muro (cara interna en 540):
        # el muro DEBE detener al jugador y nadie cae (suelo mundial a -18).
        player.velocity = Vector3.ZERO
        player.global_position = Vector3(530.0, -0.8, 40.0)
        player.set("camera_yaw", -PI / 2.0)
        for frame in range(20):
                await physics_frame
        player.set("input_dir", Vector2(0.0, 1.0))
        var min_y := INF
        var max_x := -INF
        for frame in range(300):
                await physics_frame
                min_y = minf(min_y, player.global_position.y)
                max_x = maxf(max_x, player.global_position.x)
        player.set("input_dir", Vector2.ZERO)
        # El jugador debe ALCANZAR el muro (max_x >= 535: contacto real) sin
        # cruzarlo (max_x < 558) y sin caer (min_y > -17).
        var contained := max_x < 558.0 and min_y > -17.0 and max_x >= 535.0
        print("BORDER_TEST max_x=%.2f (muro=560 cara=540) min_y=%.2f (suelo=-18) contained=%s" % [
                        max_x, min_y, "true" if contained else "false"])
        return speed_ok and contained
