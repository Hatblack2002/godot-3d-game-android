# ORDEN 0.7 punto 9 — comportamiento de aves silvestres.
# GLB riggeados: Godot anima alas/cuerpo; este gestor dirige vuelos largos,
# aterrizajes, pausas con picoteo y huida al acercarse el jugador.
extends Node

const BIRD_SCENES := ["res://assets/birds/crow.glb", "res://assets/birds/house_sparrow.glb"]
const POOL_SIZE := 6
const FLEE_RADIUS := 16.0
const WING_SOUND := "res://assets/audio_ambient/jump.ogg"
const CRY_SOUND := "res://assets/audio_ambient/birds_day.ogg"

# El mundo jugable es una isla de 1 km. Los destinos se muestrean dentro de
# la zona terrestre para evitar que las aves aterricen en el océano.
const ISLAND_FLIGHT_RADIUS := 300.0
const FLIGHT_DISTANCE_MIN := 75.0
const FLIGHT_DISTANCE_MAX := 210.0
const FLIGHT_HEIGHT_MIN := 9.0
const FLIGHT_HEIGHT_MAX := 17.0
const FLIGHT_SPEED_MIN := 9.0
const FLIGHT_SPEED_MAX := 14.0
const LANDING_SPEED := 7.0
const PERCH_TIME_MIN := 9.0
const PERCH_TIME_MAX := 19.0
const PECK_TIME_MIN := 1.0
const PECK_TIME_MAX := 2.2

var _birds: Array = []
var _wing_audio: AudioStreamPlayer3D
var _cry_audio: AudioStreamPlayer3D


func _ready() -> void:
        var player := get_tree().get_first_node_in_group("player") as Node3D
        var world := get_tree().get_first_node_in_group("world")
        var origin := player.global_position if player != null else Vector3.ZERO
        for index in range(POOL_SIZE):
                var scene_path: String = BIRD_SCENES[index % BIRD_SCENES.size()]
                var packed := load(scene_path) as PackedScene
                if packed == null:
                        push_error("No se pudo cargar ave: " + scene_path)
                        continue
                var bird := packed.instantiate() as Node3D
                bird.name = "Bird%d" % index
                add_child(bird)
                var anim := _find_anim_player(bird)
                if anim == null:
                        push_error("Ave sin AnimationPlayer: " + scene_path)
                else:
                        print("BIRD_RIG name=%s clips=%s" % [bird.name, ",".join(anim.get_animation_list())])
                var start := _ground_position(origin, world)
                start.y += randf_range(FLIGHT_HEIGHT_MIN, FLIGHT_HEIGHT_MAX)
                bird.global_position = start
                var entry := {
                        "node": bird,
                        "anim": anim,
                        "state": "cruise",
                        "target": start,
                        "speed": randf_range(FLIGHT_SPEED_MIN, FLIGHT_SPEED_MAX),
                        "perch_timer": 0.0,
                        "peck_timer": 0.0,
                        "pecking": false,
                        "bank": 0.0,
                }
                _birds.append(entry)
                _choose_flight_destination(entry, world, true)
                _play(entry, "Fly")
        _wing_audio = AudioStreamPlayer3D.new()
        _wing_audio.bus = "SFX"
        _wing_audio.stream = load(WING_SOUND)
        _wing_audio.volume_db = -6.0
        _wing_audio.unit_size = 14.0
        add_child(_wing_audio)
        _cry_audio = AudioStreamPlayer3D.new()
        _cry_audio.bus = "SFX"
        _cry_audio.stream = load(CRY_SOUND)
        _cry_audio.volume_db = -4.0
        _cry_audio.unit_size = 16.0
        add_child(_cry_audio)
        print("BIRDS_SETUP pool=%d asset=vinish_rigged_animated flee_radius=%.0f flight_range=%.0f-%.0fm" % [
                        _birds.size(), FLEE_RADIUS, FLIGHT_DISTANCE_MIN, FLIGHT_DISTANCE_MAX])


func _physics_process(delta: float) -> void:
        var player := get_tree().get_first_node_in_group("player") as Node3D
        if player == null:
                return
        var world := get_tree().get_first_node_in_group("world")
        for entry in _birds:
                var bird := entry["node"] as Node3D
                var distance := bird.global_position.distance_to(player.global_position)
                var state: String = entry["state"]

                # La proximidad del jugador provoca despegue inmediato tanto
                # si el ave está comiendo en el suelo como si ya está volando.
                if distance < FLEE_RADIUS and state != "flee":
                        _start_flee(entry, player, world)
                        state = "flee"

                match state:
                        "cruise":
                                _fly_towards(entry, delta, world)
                                if _reached_target(bird, entry):
                                        _start_landing(entry, world)
                        "landing":
                                _move_to_target(entry, LANDING_SPEED, delta)
                                if _reached_target(bird, entry):
                                        _begin_perch(entry)
                        "perch":
                                _update_perch(entry, delta)
                        "flee":
                                _fly_towards(entry, delta, world)
                                if _reached_target(bird, entry):
                                        _set_state(entry, "cruise")
                                        _choose_flight_destination(entry, world, false)
                                        _play(entry, "Glide")


func _start_flee(entry: Dictionary, player: Node3D, world: Node) -> void:
        var bird := entry["node"] as Node3D
        var away := bird.global_position - player.global_position
        away.y = 0.0
        if away.length_squared() < 0.01:
                away = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
        away = away.normalized()
        # Añade variación lateral para que la bandada no escape en línea rígida.
        away = away.rotated(Vector3.UP, randf_range(-0.48, 0.48)).normalized()
        var destination := bird.global_position + away * randf_range(65.0, 105.0)
        destination = _ground_position(destination, world)
        destination.y += randf_range(FLIGHT_HEIGHT_MIN + 2.0, FLIGHT_HEIGHT_MAX + 3.0)
        entry["target"] = destination
        entry["speed"] = randf_range(FLIGHT_SPEED_MIN + 2.0, FLIGHT_SPEED_MAX + 3.0)
        entry["pecking"] = false
        entry["perch_timer"] = 0.0
        _set_state(entry, "flee")
        _play(entry, "Fly")
        if _wing_audio != null:
                _wing_audio.global_position = bird.global_position
                _wing_audio.play()
        if _cry_audio != null:
                _cry_audio.global_position = bird.global_position
                _cry_audio.play()
        print("BIRDS_FLEE name=%s distance=%.1f target_distance=%.1f" % [
                        bird.name, bird.global_position.distance_to(player.global_position),
                        bird.global_position.distance_to(destination)])


func _fly_towards(entry: Dictionary, delta: float, world: Node) -> void:
        var bird := entry["node"] as Node3D
        var target: Vector3 = entry["target"]
        var direction := target - bird.global_position
        if direction.length_squared() < 0.001:
                return
        _move_to_target(entry, float(entry["speed"]), delta)
        _face_flight_direction(bird, direction.normalized(), delta)


func _move_to_target(entry: Dictionary, speed: float, delta: float) -> void:
        var bird := entry["node"] as Node3D
        bird.global_position = bird.global_position.move_toward(
                        entry["target"] as Vector3, speed * delta)


func _face_flight_direction(bird: Node3D, direction: Vector3, delta: float) -> void:
        var flat := Vector3(direction.x, 0.0, direction.z)
        if flat.length_squared() < 0.0001:
                return
        var target_yaw := atan2(flat.x, flat.z)
        var yaw_delta := wrapf(target_yaw - bird.rotation.y, -PI, PI)
        bird.rotation.y = lerp_angle(bird.rotation.y, target_yaw, clampf(delta * 3.5, 0.0, 1.0))
        var target_bank := clampf(-yaw_delta * 0.22, -0.28, 0.28)
        bird.rotation.z = lerpf(bird.rotation.z, target_bank, clampf(delta * 2.5, 0.0, 1.0))
        bird.rotation.x = lerpf(bird.rotation.x, clampf(-direction.y * 0.16, -0.18, 0.18),
                        clampf(delta * 2.0, 0.0, 1.0))


func _start_landing(entry: Dictionary, world: Node) -> void:
        var bird := entry["node"] as Node3D
        var landing := _ground_position(bird.global_position, world)
        landing.y += 0.12
        entry["target"] = landing
        entry["speed"] = LANDING_SPEED
        _set_state(entry, "landing")
        _play(entry, "Glide")
        print("BIRDS_LANDING name=%s" % bird.name)


func _begin_perch(entry: Dictionary) -> void:
        var bird := entry["node"] as Node3D
        bird.rotation.x = 0.0
        bird.rotation.z = 0.0
        entry["perch_timer"] = randf_range(PERCH_TIME_MIN, PERCH_TIME_MAX)
        entry["peck_timer"] = randf_range(0.4, 1.2)
        entry["pecking"] = false
        _set_state(entry, "perch")
        _play(entry, "Idle")
        print("BIRDS_PERCH name=%s duration=%.1f" % [bird.name, entry["perch_timer"]])


func _update_perch(entry: Dictionary, delta: float) -> void:
        entry["perch_timer"] = float(entry["perch_timer"]) - delta
        entry["peck_timer"] = float(entry["peck_timer"]) - delta
        var anim := entry["anim"] as AnimationPlayer
        if bool(entry["pecking"]):
                if float(entry["peck_timer"]) <= 0.0 or anim == null or not anim.is_playing() or anim.current_animation != _find_clip(anim, "Peck"):
                        entry["pecking"] = false
                        entry["peck_timer"] = randf_range(1.0, 2.5)
                        _play(entry, "Idle")
        elif float(entry["peck_timer"]) <= 0.0:
                if _play(entry, "Peck"):
                        entry["pecking"] = true
                        var clip := _find_clip(anim, "Peck")
                        var length := anim.get_animation(clip).length if clip != "" else 1.2
                        entry["peck_timer"] = clampf(length, PECK_TIME_MIN, PECK_TIME_MAX)
                        print("BIRDS_PECK name=%s clip=%s" % [
                                        (entry["node"] as Node).name, clip])
                else:
                        entry["peck_timer"] = randf_range(1.0, 2.5)
        if float(entry["perch_timer"]) <= 0.0:
                _takeoff(entry)


func _takeoff(entry: Dictionary) -> void:
        var bird := entry["node"] as Node3D
        var world := get_tree().get_first_node_in_group("world")
        var target := _ground_position(bird.global_position, world)
        target.y += randf_range(FLIGHT_HEIGHT_MIN, FLIGHT_HEIGHT_MAX)
        entry["target"] = target
        entry["speed"] = randf_range(FLIGHT_SPEED_MIN, FLIGHT_SPEED_MAX)
        entry["pecking"] = false
        _set_state(entry, "cruise")
        _play(entry, "Fly")
        _choose_flight_destination(entry, world, false)
        print("BIRDS_TAKEOFF name=%s" % bird.name)


func _choose_flight_destination(entry: Dictionary, world: Node, initial: bool) -> void:
        var bird := entry["node"] as Node3D
        var start := bird.global_position
        var center := Vector3.ZERO
        if world != null and world.get("spawn_position") != null:
                center = world.get("spawn_position") as Vector3
        var best := start
        var best_distance := 0.0
        for attempt in range(32):
                var angle := randf() * TAU
                var distance := randf_range(FLIGHT_DISTANCE_MIN, FLIGHT_DISTANCE_MAX)
                var candidate := start + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
                var offset := Vector2(candidate.x - center.x, candidate.z - center.z)
                if offset.length() > ISLAND_FLIGHT_RADIUS:
                        candidate = center + Vector3(cos(angle) * minf(ISLAND_FLIGHT_RADIUS - 8.0, distance), 0.0,
                                        sin(angle) * minf(ISLAND_FLIGHT_RADIUS - 8.0, distance))
                var ground := _ground_position(candidate, world)
                if ground.y > 1.5:
                        best = ground
                        best_distance = start.distance_to(ground)
                        break
                if ground.y > best.y:
                        best = ground
                        best_distance = start.distance_to(ground)
        best.y += randf_range(FLIGHT_HEIGHT_MIN, FLIGHT_HEIGHT_MAX)
        entry["target"] = best
        entry["speed"] = randf_range(FLIGHT_SPEED_MIN, FLIGHT_SPEED_MAX)
        if initial:
                bird.global_position = start
        print("BIRDS_LONG_FLIGHT name=%s distance=%.1f" % [
                        (entry["node"] as Node).name, best_distance])


func _ground_position(position: Vector3, world: Node) -> Vector3:
        var result := position
        result.x = clampf(result.x, -ISLAND_FLIGHT_RADIUS, ISLAND_FLIGHT_RADIUS)
        result.z = clampf(result.z, -ISLAND_FLIGHT_RADIUS, ISLAND_FLIGHT_RADIUS)
        if world != null and world.has_method("height_at"):
                result.y = float(world.call("height_at", result.x, result.z))
        else:
                result.y = 0.0
        return result


func _reached_target(bird: Node3D, entry: Dictionary) -> bool:
        return bird.global_position.distance_to(entry["target"] as Vector3) <= 1.2


func _set_state(entry: Dictionary, next_state: String) -> void:
        if String(entry["state"]) == next_state:
                return
        entry["state"] = next_state
        print("BIRDS_STATE name=%s state=%s" % [
                        (entry["node"] as Node).name, next_state])


func _play(entry: Dictionary, requested: String) -> bool:
        var anim := entry["anim"] as AnimationPlayer
        if anim == null:
                return false
        var selected := _find_clip(anim, requested)
        if selected == "":
                push_warning("Clip de ave no encontrado: %s; disponibles=%s" % [
                                requested, ",".join(anim.get_animation_list())])
                return false
        if anim.current_animation != selected or not anim.is_playing():
                anim.play(selected, 0.15)
        entry["playing"] = selected
        return true


func _find_clip(anim: AnimationPlayer, requested: String) -> String:
        if anim == null:
                return ""
        for candidate in anim.get_animation_list():
                if String(candidate).to_lower() == requested.to_lower():
                        return candidate
        return ""


func _find_anim_player(node: Node) -> AnimationPlayer:
        if node is AnimationPlayer:
                return node
        for child in node.get_children():
                var found := _find_anim_player(child)
                if found != null:
                        return found
        return null
