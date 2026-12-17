# ORDEN 0.7 punto 9 — aves CC0 (CodePawl Pixel Atlas, malla estática).
#
# Vuelo en círculos, aterrizaje y picoteo, huida con aleteo SONORO y
# graznido. El modelo no trae esqueleto: el aleteo visual se hace con balanceo
# del cuerpo (cabeceo) + sonido de aleteo real, y el picoteo con inclinación
# del cuerpo (documentado como limitación en el informe).
# Pooling: POOL_SIZE aves cerca del jugador, recolocadas si se alejan.
extends Node

const BIRD_SCENES := ["res://assets/birds/bluebird.glb", "res://assets/birds/cardinal_bird.glb"]
const POOL_SIZE := 6
const FLEE_RADIUS := 9.0
const RECYCLE_RADIUS := 110.0
const WING_SOUND := "res://assets/audio_ambient/jump.ogg"   # aleteo (woosh corto CC0)
const CRY_SOUND := "res://assets/audio_ambient/birds_day.ogg"  # graznido (clip CC0)

var _birds: Array = []   # {node, state, center, angle, height, timer, audio}
var _wing_audio: AudioStreamPlayer3D
var _cry_audio: AudioStreamPlayer3D


func _ready() -> void:
        var world := get_tree().get_first_node_in_group("world")
        var player := get_tree().get_first_node_in_group("player") as Node3D
        var origin := player.global_position if player != null else Vector3.ZERO
        for index in range(POOL_SIZE):
                var scene_path: String = BIRD_SCENES[index % BIRD_SCENES.size()]
                var packed := load(scene_path) as PackedScene
                if packed == null:
                        continue
                var bird := packed.instantiate() as Node3D
                bird.name = "Bird%d" % index
                bird.scale = Vector3.ONE * 1.4
                add_child(bird)
                var entry := {
                        "node": bird, "state": "circle",
                        "center": origin + Vector3(randf_range(-18, 18), 0, randf_range(-18, 18)),
                        "angle": randf() * TAU, "height": randf_range(7.0, 13.0),
                        "timer": randf_range(8.0, 20.0), "speed": randf_range(0.7, 1.2),
                }
                _birds.append(entry)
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
        print("BIRDS_SETUP pool=%d asset=codepawl_cc0 flee_radius=%.0f" % [
                        _birds.size(), FLEE_RADIUS])


func _physics_process(delta: float) -> void:
        var player := get_tree().get_first_node_in_group("player") as Node3D
        if player == null:
                return
        var world := get_tree().get_first_node_in_group("world")
        for entry in _birds:
                var bird := entry["node"] as Node3D
                var distance := bird.global_position.distance_to(player.global_position)
                if distance > RECYCLE_RADIUS:
                        _respawn_near(entry, player, world)
                        continue
                var state: String = entry["state"]
                if distance < FLEE_RADIUS and state != "flee":
                        entry["state"] = "flee"
                        entry["timer"] = randf_range(6.0, 10.0)
                        if _wing_audio != null:
                                _wing_audio.position = bird.global_position
                                _wing_audio.play()
                        if _cry_audio != null:
                                _cry_audio.position = bird.global_position
                                _cry_audio.play()
                        print("BIRDS_FLEE pos=%.1f,%.1f dist=%.1f" % [
                                        bird.global_position.x, bird.global_position.z, distance])
                match state:
                        "circle":
                                entry["angle"] += entry["speed"] * delta
                                var center := entry["center"] as Vector3
                                var radius := 9.0
                                var target := center + Vector3(cos(entry["angle"]) * radius,
                                                entry["height"], sin(entry["angle"]) * radius)
                                if world != null and world.has_method("height_at"):
                                        var ground := float(world.call("height_at", target.x, target.z))
                                        target.y = ground + float(entry["height"])
                                bird.global_position = bird.global_position.lerp(target, clampf(delta * 1.6, 0.0, 1.0))
                                var heading := Vector3(cos(entry["angle"] + PI * 0.5), 0,
                                                sin(entry["angle"] + PI * 0.5))
                                bird.rotation.y = atan2(heading.x, heading.z)
                                # Aleteo visual: cabeceo del cuerpo (sin esqueleto).
                                bird.rotation.z = sin(Time.get_ticks_msec() * 0.02) * 0.18
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        entry["state"] = "perch"
                                        entry["timer"] = randf_range(6.0, 12.0)
                        "perch":
                                if bird.global_position.y > (float(world.call("height_at", bird.global_position.x, bird.global_position.z)) + 0.12) \
                                                and world != null and world.has_method("height_at"):
                                        var ground := float(world.call("height_at", bird.global_position.x, bird.global_position.z))
                                        bird.global_position.y = lerpf(bird.global_position.y, ground + 0.12, clampf(delta * 2.0, 0.0, 1.0))
                                # Picoteo: inclinación del cuerpo hacia el suelo.
                                bird.rotation.x = (sin(Time.get_ticks_msec() * 0.008) * 0.5 + 0.5) * 0.6
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        entry["state"] = "circle"
                                        entry["timer"] = randf_range(10.0, 22.0)
                                        entry["height"] = randf_range(7.0, 13.0)
                        "flee":
                                var away := bird.global_position - player.global_position
                                away.y = 6.0
                                away = away.normalized()
                                var flee_target := bird.global_position + away * 18.0
                                if world != null and world.has_method("height_at"):
                                        flee_target.y = float(world.call("height_at", flee_target.x, flee_target.z)) + 10.0
                                bird.global_position = bird.global_position.lerp(flee_target, clampf(delta * 2.2, 0.0, 1.0))
                                bird.rotation.z = sin(Time.get_ticks_msec() * 0.03) * 0.25
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        entry["state"] = "circle"
                                        entry["timer"] = randf_range(10.0, 20.0)


func _respawn_near(entry: Dictionary, player: Node3D, world: Node) -> void:
        var bird := entry["node"] as Node3D
        var angle := randf() * TAU
        var radius := randf_range(20.0, 45.0)
        var center := player.global_position + Vector3(cos(angle) * radius, 0, sin(angle) * radius)
        entry["center"] = center
        entry["state"] = "circle"
        entry["height"] = randf_range(7.0, 13.0)
        entry["timer"] = randf_range(10.0, 20.0)
        if world != null and world.has_method("height_at"):
            bird.global_position = center + Vector3(0, float(world.call("height_at", center.x, center.z)) + float(entry["height"]), 0)
