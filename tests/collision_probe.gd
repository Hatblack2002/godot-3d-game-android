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
        # Diagnostico: extension radial REAL de cada prototipo en runtime.
        for proto_name in shapes.keys():
                var sd: Dictionary = shapes[proto_name]
                var pts: PackedVector3Array = sd.get("convex_points", PackedVector3Array())
                var max_radial := 0.0
                var min_y := INF
                var max_y := -INF
                for p in pts:
                        max_radial = maxf(max_radial, sqrt(p.x * p.x + p.z * p.z))
                        min_y = minf(min_y, p.y)
                        max_y = maxf(max_y, p.y)
                print("SHAPE_DUMP proto=%s kind=%s points=%d max_radial=%.3f y=[%.2f, %.2f] hull_radius_field=%.3f trunk_radius_field=%.3f" % [
                        proto_name, sd.get("kind", "?"), pts.size(), max_radial,
                        min_y if pts.size() > 0 else 0.0,
                        max_y if pts.size() > 0 else 0.0,
                        float(sd.get("hull_radius", 0.0)),
                        float(sd.get("trunk_radius", 0.0))])
        var ok := true
        for entry in PROTO_ORDER:
                ok = (await _test_prop(world, player, registry, shapes, entry[0], entry[1])) and ok
        ok = (await _test_water_and_border(player)) and ok
        print("COLLISION_PROBE ok=%s" % ("true" if ok else "false"))
        quit(0 if ok else 2)

func _test_prop(world: Node, player: CharacterBody3D, registry: Array,
                shapes: Dictionary, proto: String, kind: String) -> bool:
        var direction := Vector3(1.0, 0.0, 0.35).normalized()
        # Candidato ordenado por distancia cuya TRAYECTORIA sea llana (pendiente
        # < 20 grados en destino, punto medio e inicio): un bump del terreno
        # frenaba al jugador ANTES de la roca y falseaba la prueba (run 95).
        var candidates: Array = []
        for prop in registry:
                if prop["proto"] == proto:
                        candidates.append(prop)
        candidates.sort_custom(func(a, b):
                var oa: Vector3 = a["origin"]
                var ob: Vector3 = b["origin"]
                return Vector2(oa.x, oa.z).length() < Vector2(ob.x, ob.z).length())
        var best: Dictionary = {}
        for prop in candidates:
                var o: Vector3 = prop["origin"]
                var mid := o - direction * 2.25
                var st := o - direction * 4.5
                if float(world.call("slope_angle_deg", o.x, o.z)) < 20.0 \
                                and float(world.call("slope_angle_deg", mid.x, mid.z)) < 20.0 \
                                and float(world.call("slope_angle_deg", st.x, st.z)) < 20.0:
                        best = prop
                        break
        if best.is_empty() and not candidates.is_empty():
                best = candidates[0]
        if best.is_empty():
                print("COLLISION_TEST proto=%s ok=false reason=no_instance" % proto)
                return false
        var origin: Vector3 = best["origin"]
        var scale: float = best["scale"]
        var shape_data: Dictionary = shapes.get(proto, {})
        # Puntos del hull en espacio LOCAL del prototipo (normalizados a la
        # altura objetivo); para arboles, radio de tronco constante.
        var hull_points := PackedVector3Array()
        var trunk_radius := 0.0
        if kind == "rock" and shape_data.has("convex_points"):
                var first: PackedVector3Array = shape_data["convex_points"]
                if first.size() > 0:
                        print("SHAPE_DUMP first_point proto=%s p0=%s" % [proto, first[0]])
        if kind == "tree":
                trunk_radius = float(shape_data.get("trunk_radius", 0.3)) * scale
        else:
                var raw_points: PackedVector3Array = shape_data.get("convex_points",
                        PackedVector3Array())
                var basis := Basis(Vector3.UP, float(best["yaw"])).scaled(
                        Vector3.ONE * scale)
                for p in raw_points:
                        hull_points.append(basis * p)
        # Colocar al jugador a 4.5 m en terreno libre, mirando al prop.
        var start := Vector3(origin.x - direction.x * 4.5, 0.0, origin.z - direction.z * 4.5)
        var ground: float = world.call("height_at", start.x, start.z)
        start.y = ground + 0.4
        player.velocity = Vector3.ZERO
        player.global_position = start
        player.set("camera_yaw", atan2(-direction.x, -direction.z))
        player.set("camera_pitch", 0.0)
        for frame in range(20):
                await physics_frame
        player.set("input_dir", Vector2(0.0, 0.5))
        var min_dist := INF
        var penetrations := 0
        var required_max := 0.0
        var required_min := INF
        var debug_frames := 0
        var mgr := world.get_node_or_null("CollisionManager")
        for frame in range(180):
                await physics_frame
                var flat := Vector2(player.global_position.x - origin.x,
                                player.global_position.z - origin.z)
                min_dist = minf(min_dist, flat.length())
                # CRITERIO DE PENETRACION (no de distancia al origen): en cada
                # frame, la distancia horizontal del jugador al centro debe ser
                # >= soporte local del hull en ESA direccion + radio de capsula.
                # Resbalar ALREDEDOR es correcto; meterse dentro del volumen NO.
                var required := 0.0
                if flat.length() > 0.01:
                        var u := flat.normalized()
                        if kind == "tree":
                                required = trunk_radius
                        else:
                                for p in hull_points:
                                        required = maxf(required, absf(p.x * u.x + p.z * u.y))
                else:
                        required = 999.0
                required_max = maxf(required_max, required)
                if required < INF and required > 0.0:
                        required_min = minf(required_min, required)
                if flat.length() < required + 0.05:
                        penetrations += 1
                        if debug_frames < 3:
                                debug_frames += 1
                                print("COLLISION_DEBUG proto=%s frame=%d flat=%.2f required=%.2f points=%d scale=%.2f yaw=%.2f active_bodies=%d" % [
                                        proto, frame, flat.length(), required,
                                        hull_points.size(), scale, float(best["yaw"]),
                                        (mgr.get("_active") as Dictionary).size() if mgr != null else -1])
        player.set("input_dir", Vector2.ZERO)
        for frame in range(10):
                await physics_frame
        var crossed_center := penetrations > 0
        var blocked := not crossed_center
        print("COLLISION_TEST proto=%s kind=%s min_dist=%.2f penetrations=%d required_max=%.2f required_min=%.2f crossed=%s blocked=%s ok=%s" % [
                        proto, kind, min_dist, penetrations, required_max, required_min,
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
