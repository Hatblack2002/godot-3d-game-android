# Fauna compartida — controlador de ciervos para Valle Abierto.
# Usa el rig CC0 de Quaternius y sus clips originales (Idle, Eating, Walk, Gallop).
# La capa de comportamiento añade alerta, respuesta de manada, pastoreo y huida
# prolongada sin sustituir el modelo ni inventar clips incompatibles con su rig.
extends Node

const DEER_SCENE := "res://assets/animals/deer.glb"
const POOL_SIZE := 3
const MAX_PER_ZONE := 2
const ZONE_SIZE := 120.0
const ALERT_RADIUS := 22.0
const FLEE_RADIUS := 8.0
const HERD_PANIC_RADIUS := 24.0
const RECYCLE_RADIUS := 140.0
const ISLAND_LIMIT := 470.0
const SPEED_WALK := 1.5
const SPEED_GALLOP := 7.0
const WANDER_MIN := 5.0
const WANDER_MAX := 12.0
const FLEE_MIN := 38.0
const FLEE_MAX := 58.0

var _deer: Array = []


func _ready() -> void:
        var packed := load(DEER_SCENE) as PackedScene
        if packed == null:
                push_error("No se pudo cargar " + DEER_SCENE)
                return
        for index in range(POOL_SIZE):
                var deer := packed.instantiate() as Node3D
                deer.name = "Deer%d" % index
                add_child(deer)
                var player := get_tree().get_first_node_in_group("player") as Node3D
                var world := get_tree().get_first_node_in_group("world")
                deer.global_position = _sample_initial_position(player, world)
                deer.rotation.y = randf() * TAU
                var anim := _find_anim_player(deer)
                if anim == null:
                        push_error("Ciervo sin AnimationPlayer")
                else:
                        print("DEER_RIG name=%s clips=%s" % [deer.name, ",".join(anim.get_animation_list())])
                var entry := {
                        "node": deer,
                        "anim_player": anim,
                        "anim": "",
                        "state": "idle",
                        "target": Vector3.ZERO,
                        "timer": randf_range(0.8, 2.0),
                        "look_phase": randf() * TAU,
                        "look_origin": deer.rotation.y,
                        "alert_cooldown": 0.0,
                        "zone": -1,
                }
                _deer.append(entry)
                _initialize_deer_behavior(entry, index, world)
        print("ANIMALS_SETUP pool=%d max_per_zone=%d zone=%.0f asset=deer_cc0_rigged" % [
                        POOL_SIZE, MAX_PER_ZONE, ZONE_SIZE])
        print("DEER_BEHAVIOR_SETUP alert=%.0fm flee=%.0fm herd_panic=%.0fm graze=Eating rest=Idle_Headlow idle_variant=Idle_2 locomotion=Walk|Gallop" % [
                        ALERT_RADIUS, FLEE_RADIUS, HERD_PANIC_RADIUS])


func _physics_process(delta: float) -> void:
        var player := get_tree().get_first_node_in_group("player") as Node3D
        if player == null:
                return
        var world := get_tree().get_first_node_in_group("world")
        for entry in _deer:
                var deer := entry["node"] as Node3D
                var distance := deer.global_position.distance_to(player.global_position)
                if distance > RECYCLE_RADIUS:
                        _respawn_near(entry, player, world)
                        continue

                entry["alert_cooldown"] = maxf(0.0, float(entry["alert_cooldown"]) - delta)
                var state: String = entry["state"]
                if state != "flee" and (distance < FLEE_RADIUS or _near_fleeing_herd(deer)):
                        _start_flee(entry, player)
                        state = "flee"
                elif state in ["idle", "graze", "wander", "look", "rest"] and distance < ALERT_RADIUS and float(entry["alert_cooldown"]) <= 0.0:
                        entry["state"] = "alert"
                        entry["timer"] = randf_range(0.65, 1.35)
                        entry["look_origin"] = deer.rotation.y
                        _play(entry, "Idle")
                        print("DEER_STATE name=%s state=alert distance=%.1f" % [deer.name, distance])
                        state = "alert"

                match state:
                        "idle":
                                entry["timer"] = float(entry["timer"]) - delta
                                if float(entry["timer"]) <= 0.0:
                                        _choose_idle_activity(entry, world)
                        "graze":
                                entry["timer"] = float(entry["timer"]) - delta
                                if float(entry["timer"]) <= 0.0:
                                        _set_idle(entry, randf_range(1.0, 2.8))
                        "look":
                                _update_look(entry, delta)
                        "rest":
                                entry["timer"] = float(entry["timer"]) - delta
                                if float(entry["timer"]) <= 0.0:
                                        _set_idle(entry, randf_range(1.2, 2.8))
                        "alert":
                                _update_alert(entry, player, delta)
                        "wander":
                                _move_towards(entry, SPEED_WALK, delta, world)
                                if deer.global_position.distance_to(entry["target"] as Vector3) < 1.1:
                                        _set_idle(entry, randf_range(1.4, 3.2))
                        "flee":
                                _move_towards(entry, SPEED_GALLOP, delta, world)
                                entry["timer"] = float(entry["timer"]) + delta
                                if deer.global_position.distance_to(entry["target"] as Vector3) < 2.0 or float(entry["timer"]) >= 6.5:
                                        if deer.global_position.distance_to(player.global_position) < ALERT_RADIUS:
                                                _set_flee_target(entry, player)
                                        else:
                                                _set_idle(entry, randf_range(2.0, 4.0))


func _sample_initial_position(player: Node3D, world: Node) -> Vector3:
        var origin := player.global_position if player != null else Vector3.ZERO
        for attempt in range(32):
                var angle := randf() * TAU
                var radius := randf_range(24.0, 52.0)
                var x := clampf(origin.x + cos(angle) * radius, -ISLAND_LIMIT, ISLAND_LIMIT)
                var z := clampf(origin.z + sin(angle) * radius, -ISLAND_LIMIT, ISLAND_LIMIT)
                var ground := _ground_height(world, x, z)
                if ground < 1.5:
                        continue
                var candidate := Vector3(x, ground, z)
                var separated := true
                var zone := _zone_of(candidate)
                var zone_count := 0
                for other in _deer:
                        var other_position := (other["node"] as Node3D).global_position
                        if candidate.distance_to(other_position) < 14.0:
                                separated = false
                                break
                        if _zone_of(other_position) == zone:
                                zone_count += 1
                if separated and zone_count < MAX_PER_ZONE:
                        print("DEER_SPAWN name=Deer%d distance=%.1f ground=%.2f zone=%d" % [
                                        _deer.size(), candidate.distance_to(origin), ground, zone])
                        return candidate
        var fallback_x := clampf(origin.x + 32.0, -ISLAND_LIMIT, ISLAND_LIMIT)
        var fallback_z := clampf(origin.z + 24.0, -ISLAND_LIMIT, ISLAND_LIMIT)
        return Vector3(fallback_x, _ground_height(world, fallback_x, fallback_z), fallback_z)


func _initialize_deer_behavior(entry: Dictionary, index: int, world: Node) -> void:
        # Arranque variado y reproducible: caminar, pastar y descansar a la vez.
        if index == 0:
                var target := _sample_ground_target(entry["node"] as Node3D, world, WANDER_MIN, WANDER_MAX)
                if target != Vector3.INF:
                        entry["state"] = "wander"
                        entry["target"] = target
                        _play(entry, "Walk")
                else:
                        _play(entry, "Idle")
        elif index == 1:
                entry["state"] = "graze"
                entry["timer"] = randf_range(4.0, 6.0)
                _play(entry, "Eating")
        elif index == 2:
                entry["state"] = "rest"
                entry["timer"] = randf_range(3.0, 5.0)
                _play(entry, "Idle_Headlow")
        else:
                _play(entry, "Idle")


func _choose_idle_activity(entry: Dictionary, world: Node) -> void:
        var roll := randf()
        if roll < 0.48:
                entry["state"] = "graze"
                entry["timer"] = randf_range(3.0, 7.0)
                _play(entry, "Eating")
                print("DEER_STATE name=%s state=graze" % (entry["node"] as Node).name)
        elif roll < 0.80:
                var target := _sample_ground_target(entry["node"] as Node3D, world, WANDER_MIN, WANDER_MAX)
                if target != Vector3.INF:
                        entry["target"] = target
                        entry["state"] = "wander"
                        _play(entry, "Walk")
                        print("DEER_STATE name=%s state=wander" % (entry["node"] as Node).name)
                else:
                        _set_idle(entry, randf_range(1.5, 3.0))
        elif roll < 0.92:
                entry["state"] = "look"
                entry["timer"] = randf_range(1.2, 2.6)
                entry["look_phase"] = randf() * TAU
                entry["look_origin"] = (entry["node"] as Node3D).rotation.y
                _play(entry, "Idle_2")
                print("DEER_STATE name=%s state=look" % (entry["node"] as Node).name)
        else:
                entry["state"] = "rest"
                entry["timer"] = randf_range(2.5, 5.0)
                _play(entry, "Idle_Headlow")
                print("DEER_STATE name=%s state=rest" % (entry["node"] as Node).name)


func _update_look(entry: Dictionary, delta: float) -> void:
        var deer := entry["node"] as Node3D
        entry["timer"] = float(entry["timer"]) - delta
        entry["look_phase"] = float(entry["look_phase"]) + delta * 1.7
        var yaw_offset := sin(float(entry["look_phase"])) * 0.22
        deer.rotation.y = lerp_angle(deer.rotation.y, float(entry["look_origin"]) + yaw_offset,
                        clampf(delta * 2.0, 0.0, 1.0))
        if float(entry["timer"]) <= 0.0:
                _set_idle(entry, randf_range(1.0, 2.5))


func _update_alert(entry: Dictionary, player: Node3D, delta: float) -> void:
        var deer := entry["node"] as Node3D
        var to_player := player.global_position - deer.global_position
        to_player.y = 0.0
        if to_player.length_squared() > 0.01:
                var desired := atan2(to_player.x, to_player.z)
                deer.rotation.y = lerp_angle(deer.rotation.y, desired, clampf(delta * 5.0, 0.0, 1.0))
        entry["timer"] = float(entry["timer"]) - delta
        if deer.global_position.distance_to(player.global_position) < FLEE_RADIUS:
                _start_flee(entry, player)
        elif float(entry["timer"]) <= 0.0:
                entry["alert_cooldown"] = randf_range(3.0, 5.0)
                _set_idle(entry, randf_range(1.0, 2.0))


func _start_flee(entry: Dictionary, player: Node3D) -> void:
        var deer := entry["node"] as Node3D
        _set_flee_target(entry, player)
        entry["state"] = "flee"
        entry["timer"] = 0.0
        _play(entry, "Gallop")
        print("DEER_STATE name=%s state=flee distance=%.1f" % [
                        deer.name, deer.global_position.distance_to(player.global_position)])


func _set_flee_target(entry: Dictionary, player: Node3D) -> void:
        var deer := entry["node"] as Node3D
        var away := deer.global_position - player.global_position
        away.y = 0.0
        if away.length_squared() < 0.001:
                away = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
        var base_angle := atan2(away.x, away.z)
        var world := get_tree().get_first_node_in_group("world")
        var best := deer.global_position
        var best_score := -INF
        for attempt in range(12):
                var angle := base_angle + randf_range(-0.75, 0.75)
                var distance := randf_range(FLEE_MIN, FLEE_MAX)
                var candidate := deer.global_position + Vector3(sin(angle) * distance, 0.0, cos(angle) * distance)
                candidate.x = clampf(candidate.x, -ISLAND_LIMIT, ISLAND_LIMIT)
                candidate.z = clampf(candidate.z, -ISLAND_LIMIT, ISLAND_LIMIT)
                var ground := _ground_height(world, candidate.x, candidate.z)
                if ground < 1.5:
                        continue
                var score := distance - absf(ground - deer.global_position.y) * 3.0
                if score > best_score:
                        best_score = score
                        best = Vector3(candidate.x, ground, candidate.z)
        entry["target"] = best


func _near_fleeing_herd(deer: Node3D) -> bool:
        for other in _deer:
                if other["node"] == deer or String(other["state"]) != "flee":
                        continue
                var other_deer := other["node"] as Node3D
                if deer.global_position.distance_to(other_deer.global_position) <= HERD_PANIC_RADIUS:
                        return true
        return false


func _move_towards(entry: Dictionary, speed: float, delta: float, world: Node) -> void:
        var deer := entry["node"] as Node3D
        var target := entry["target"] as Vector3
        var flat := target - deer.global_position
        flat.y = 0.0
        if flat.length() < 0.1:
                return
        var direction := flat.normalized()
        deer.rotation.y = lerp_angle(deer.rotation.y, atan2(direction.x, direction.z),
                        clampf(delta * (8.0 if speed >= SPEED_GALLOP else 4.5), 0.0, 1.0))
        var next := deer.global_position.move_toward(Vector3(target.x, deer.global_position.y, target.z), speed * delta)
        next.y = _ground_height(world, next.x, next.z)
        deer.global_position = next
        var anim := entry["anim_player"] as AnimationPlayer
        if anim != null:
                anim.speed_scale = clampf(speed / SPEED_WALK, 0.85, 1.35) if speed < SPEED_GALLOP else clampf(speed / SPEED_GALLOP, 0.9, 1.2)


func _sample_ground_target(deer: Node3D, world: Node, min_distance: float, max_distance: float) -> Vector3:
        for attempt in range(16):
                var angle := randf() * TAU
                var distance := randf_range(min_distance, max_distance)
                var x := clampf(deer.global_position.x + cos(angle) * distance, -ISLAND_LIMIT, ISLAND_LIMIT)
                var z := clampf(deer.global_position.z + sin(angle) * distance, -ISLAND_LIMIT, ISLAND_LIMIT)
                var ground := _ground_height(world, x, z)
                if ground < 1.5 or absf(ground - deer.global_position.y) > 1.8:
                        continue
                return Vector3(x, ground, z)
        return Vector3.INF


func _ground_height(world: Node, x: float, z: float) -> float:
        if world != null and world.has_method("height_at"):
                return float(world.call("height_at", x, z))
        return 0.0


func _set_idle(entry: Dictionary, duration: float) -> void:
        entry["state"] = "idle"
        entry["timer"] = duration
        _play(entry, "Idle_2" if randf() < 0.25 else "Idle")


func _play(entry: Dictionary, requested: String) -> void:
        var anim := entry["anim_player"] as AnimationPlayer
        if anim == null:
                return
        var selected := ""
        for candidate in anim.get_animation_list():
                if String(candidate).to_lower() == requested.to_lower():
                        selected = candidate
                        break
        if selected == "":
                push_warning("Clip de ciervo no encontrado: %s; disponibles=%s" % [
                                requested, ",".join(anim.get_animation_list())])
                return
        if anim.current_animation != selected or not anim.is_playing():
                anim.play(selected, 0.16)
        anim.speed_scale = 1.0
        entry["anim"] = selected
        if not bool(entry.get("logged_" + selected, false)):
                entry["logged_" + selected] = true
                print("DEER_ANIMATION name=%s clip=%s length=%.3f" % [
                                (entry["node"] as Node).name, selected,
                                anim.get_animation(selected).length])


func _find_anim_player(node: Node) -> AnimationPlayer:
        if node is AnimationPlayer:
                return node
        for child in node.get_children():
                var found := _find_anim_player(child)
                if found != null:
                        return found
        return null


func _respawn_near(entry: Dictionary, player: Node3D, world: Node) -> void:
        var zones_used := {}
        for other in _deer:
                if other == entry:
                        continue
                var node := other["node"] as Node3D
                if node.global_position.distance_to(player.global_position) <= RECYCLE_RADIUS:
                        var zone := _zone_of(node.global_position)
                        zones_used[zone] = int(zones_used.get(zone, 0)) + 1
        for attempt in range(32):
                var angle := randf() * TAU
                var radius := randf_range(28.0, 48.0)
                var x := clampf(player.global_position.x + cos(angle) * radius, -ISLAND_LIMIT, ISLAND_LIMIT)
                var z := clampf(player.global_position.z + sin(angle) * radius, -ISLAND_LIMIT, ISLAND_LIMIT)
                var position := Vector3(x, 0.0, z)
                var zone := _zone_of(position)
                if int(zones_used.get(zone, 0)) >= MAX_PER_ZONE:
                        continue
                var ground := _ground_height(world, x, z)
                if ground < 1.5:
                        continue
                position.y = ground
                var deer := entry["node"] as Node3D
                deer.global_position = position
                entry["state"] = "idle"
                entry["timer"] = randf_range(1.0, 3.0)
                _play(entry, "Idle")
                print("DEER_RECYCLE zone=%d pos=%.1f,%.1f" % [zone, x, z])
                return


func _zone_of(position: Vector3) -> int:
        var zone_x := int(floor(position.x / ZONE_SIZE))
        var zone_z := int(floor(position.z / ZONE_SIZE))
        return zone_x * 8192 + zone_z
