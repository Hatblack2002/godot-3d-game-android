# ORDEN 0.7 punto 9 — aves reales, riggeadas y animadas (Vinish.Dev, CC BY 4.0).
# Los GLB incluyen clips reales Idle/Walk/Peck/Call/Fly/Glide y rig de alas.
# El movimiento espacial lo dirige este gestor; las alas y el cuerpo los anima Godot.
extends Node

const BIRD_SCENES := ["res://assets/birds/crow.glb", "res://assets/birds/house_sparrow.glb"]
const POOL_SIZE := 6
const FLEE_RADIUS := 9.0
const RECYCLE_RADIUS := 110.0
const WING_SOUND := "res://assets/audio_ambient/jump.ogg"
const CRY_SOUND := "res://assets/audio_ambient/birds_day.ogg"

var _birds: Array = []
var _wing_audio: AudioStreamPlayer3D
var _cry_audio: AudioStreamPlayer3D


func _ready() -> void:
        var player := get_tree().get_first_node_in_group("player") as Node3D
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
                var entry := {
                        "node": bird, "anim": anim, "state": "circle",
                        "center": origin + Vector3(randf_range(-18, 18), 0, randf_range(-18, 18)),
                        "angle": randf() * TAU, "height": randf_range(7.0, 13.0),
                        "timer": randf_range(8.0, 20.0), "speed": randf_range(0.7, 1.2),
                        "pecking": false,
                }
                _birds.append(entry)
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
        print("BIRDS_SETUP pool=%d asset=vinish_rigged_animated flee_radius=%.0f" % [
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
                        _play(entry, "Fly")
                        if _wing_audio != null:
                                _wing_audio.global_position = bird.global_position
                                _wing_audio.play()
                        if _cry_audio != null:
                                _cry_audio.global_position = bird.global_position
                                _cry_audio.play()
                        print("BIRDS_FLEE pos=%.1f,%.1f dist=%.1f" % [
                                        bird.global_position.x, bird.global_position.z, distance])
                        state = "flee"
                match state:
                        "circle":
                                entry["angle"] += float(entry["speed"]) * delta
                                var center := entry["center"] as Vector3
                                var target := center + Vector3(cos(entry["angle"]) * 9.0,
                                                0.0, sin(entry["angle"]) * 9.0)
                                if world != null and world.has_method("height_at"):
                                        target.y = float(world.call("height_at", target.x, target.z)) + float(entry["height"])
                                bird.global_position = bird.global_position.move_toward(target, 5.5 * delta)
                                var heading := Vector3(-sin(entry["angle"]), 0.0, cos(entry["angle"]))
                                _face_heading(bird, heading, delta)
                                bird.rotation.z = -sin(entry["angle"]) * 0.10
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        entry["state"] = "perch"
                                        entry["timer"] = randf_range(6.0, 12.0)
                                        _play(entry, "Idle")
                        "perch":
                                if world != null and world.has_method("height_at"):
                                        var ground := float(world.call("height_at", bird.global_position.x, bird.global_position.z))
                                        bird.global_position.y = move_toward(bird.global_position.y, ground + 0.15, 2.8 * delta)
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        entry["state"] = "circle"
                                        entry["timer"] = randf_range(10.0, 22.0)
                                        entry["height"] = randf_range(7.0, 13.0)
                                        _play(entry, "Fly")
                        "flee":
                                var away := bird.global_position - player.global_position
                                away.y = 5.0
                                away = away.normalized()
                                var flee_target := bird.global_position + away * 18.0
                                if world != null and world.has_method("height_at"):
                                        flee_target.y = float(world.call("height_at", flee_target.x, flee_target.z)) + 10.0
                                bird.global_position = bird.global_position.move_toward(flee_target, 12.0 * delta)
                                _face_heading(bird, away, delta)
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        entry["state"] = "circle"
                                        entry["timer"] = randf_range(10.0, 20.0)
                                        _play(entry, "Glide")


func _play(entry: Dictionary, requested: String) -> void:
        var anim := entry["anim"] as AnimationPlayer
        if anim == null:
                return
        var selected := ""
        for candidate in anim.get_animation_list():
                if String(candidate).to_lower() == requested.to_lower():
                        selected = candidate
                        break
        if selected != "":
                if anim.current_animation != selected:
                        anim.play(selected, 0.18)
                entry["playing"] = selected


func _face_heading(bird: Node3D, direction: Vector3, delta: float) -> void:
        if direction.length_squared() < 0.0001:
                return
        var target_yaw := atan2(direction.x, direction.z)
        bird.rotation.y = lerp_angle(bird.rotation.y, target_yaw, clampf(delta * 5.0, 0.0, 1.0))


func _find_anim_player(node: Node) -> AnimationPlayer:
        if node is AnimationPlayer:
                return node
        for child in node.get_children():
                var found := _find_anim_player(child)
                if found != null:
                        return found
        return null


func _respawn_near(entry: Dictionary, player: Node3D, world: Node) -> void:
        var bird := entry["node"] as Node3D
        var angle := randf() * TAU
        var radius := randf_range(20.0, 45.0)
        var center := player.global_position + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
        entry["center"] = center
        entry["state"] = "circle"
        entry["height"] = randf_range(7.0, 13.0)
        entry["timer"] = randf_range(10.0, 20.0)
        if world != null and world.has_method("height_at"):
                bird.global_position = center + Vector3(0.0,
                        float(world.call("height_at", center.x, center.z)) + float(entry["height"]), 0.0)
        _play(entry, "Fly")
