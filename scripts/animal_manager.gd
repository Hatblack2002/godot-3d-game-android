# ORDEN 0.7 punto 10 — ciervos CC0 Quaternius, rig y clips originales.
# El gestor controla el desplazamiento del animal; AnimationPlayer articula el rig.
extends Node

const DEER_SCENE := "res://assets/animals/deer.glb"
const POOL_SIZE := 3
const MAX_PER_ZONE := 2
const ZONE_SIZE := 120.0
const FLEE_RADIUS := 8.0
const RECYCLE_RADIUS := 140.0
const SPEED_WALK := 1.5
const SPEED_GALLOP := 7.0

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
                var anim := _find_anim_player(deer)
                if anim == null:
                        push_error("Ciervo sin AnimationPlayer")
                else:
                        print("DEER_RIG name=%s clips=%s" % [deer.name, ",".join(anim.get_animation_list())])
                var entry := {"node": deer, "anim_player": anim, "anim": "", "state": "idle",
                              "target": Vector3.ZERO, "zone": -1, "timer": 0.0}
                _deer.append(entry)
                _play(entry, "Idle")
        print("ANIMALS_SETUP pool=%d max_per_zone=%d zone=%.0f asset=deer_cc0_rigged" % [
                        POOL_SIZE, MAX_PER_ZONE, ZONE_SIZE])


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
                var state: String = entry["state"]
                if distance < FLEE_RADIUS and state != "flee":
                        entry["state"] = "flee"
                        var away := deer.global_position - player.global_position
                        away.y = 0.0
                        if away.length_squared() < 0.001:
                                away = Vector3.FORWARD
                        entry["target"] = deer.global_position + away.normalized() * 40.0
                        entry["timer"] = 0.0
                        _play(entry, "Gallop")
                        print("DEER_STATE flee pos=%.1f,%.1f dist=%.1f" % [
                                        deer.global_position.x, deer.global_position.z, distance])
                        state = "flee"
                match state:
                        "idle":
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        if randf() < 0.45:
                                                entry["state"] = "graze"
                                                _play(entry, "Eating")
                                                entry["timer"] = randf_range(3.0, 6.0)
                                        else:
                                                entry["state"] = "wander"
                                                var angle := randf() * TAU
                                                entry["target"] = deer.global_position + Vector3(cos(angle), 0, sin(angle)) * randf_range(4.0, 10.0)
                                                _play(entry, "Walk")
                                                entry["timer"] = randf_range(2.0, 4.0)
                        "graze":
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        entry["state"] = "idle"
                                        _play(entry, "Idle")
                                        entry["timer"] = randf_range(1.0, 3.0)
                        "wander":
                                _move_towards(entry, SPEED_WALK, delta, world)
                                if deer.global_position.distance_to(entry["target"]) < 1.0:
                                        entry["state"] = "idle"
                                        _play(entry, "Idle")
                                        entry["timer"] = randf_range(2.0, 5.0)
                        "flee":
                                _move_towards(entry, SPEED_GALLOP, delta, world)
                                entry["timer"] += delta
                                if deer.global_position.distance_to(entry["target"]) < 2.0 or entry["timer"] >= 5.5:
                                        entry["state"] = "idle"
                                        _play(entry, "Idle")
                                        entry["timer"] = randf_range(2.0, 4.0)


func _move_towards(entry: Dictionary, speed: float, delta: float, world: Node) -> void:
        var deer := entry["node"] as Node3D
        var target := entry["target"] as Vector3
        var flat := target - deer.global_position
        flat.y = 0.0
        if flat.length() < 0.1:
                return
        var direction := flat.normalized()
        deer.rotation.y = lerp_angle(deer.rotation.y, atan2(direction.x, direction.z), clampf(delta * 7.0, 0.0, 1.0))
        var next := deer.global_position.move_toward(Vector3(target.x, deer.global_position.y, target.z), speed * delta)
        if world != null and world.has_method("height_at"):
                next.y = float(world.call("height_at", next.x, next.z))
        deer.global_position = next
        var anim := entry["anim_player"] as AnimationPlayer
        if anim != null and anim.current_animation != "":
                # Sincroniza la cadencia del ciclo con la velocidad de locomoción.
                var base_speed := SPEED_GALLOP if speed >= SPEED_GALLOP else SPEED_WALK
                anim.speed_scale = clampf(speed / base_speed, 0.75, 1.25)


func _play(entry: Dictionary, requested: String) -> void:
        var anim := entry["anim_player"] as AnimationPlayer
        if anim == null:
                return
        var selected := ""
        for candidate in anim.get_animation_list():
                if String(candidate).to_lower() == requested.to_lower():
                        selected = candidate
                        break
        if selected != "":
                if anim.current_animation != selected:
                        anim.play(selected, 0.12)
                anim.speed_scale = 1.0
                entry["anim"] = selected
                if not bool(entry.get("logged_" + selected, false)):
                        entry["logged_" + selected] = true
                        print("DEER_ANIMATION name=%s clip=%s length=%.3f" % [
                                        (entry["node"] as Node).name, selected,
                                        anim.get_animation(selected).length])
        else:
                push_warning("Clip de ciervo no encontrado: %s; disponibles=%s" % [
                                requested, ",".join(anim.get_animation_list())])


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
        for attempt in range(24):
                var angle := randf() * TAU
                var radius := 25.0 + randf() * 35.0
                var position := player.global_position + Vector3(cos(angle) * radius, 0, sin(angle) * radius)
                var zone := _zone_of(position)
                if int(zones_used.get(zone, 0)) >= MAX_PER_ZONE:
                        continue
                if world != null and world.has_method("height_at"):
                        var ground := float(world.call("height_at", position.x, position.z))
                        if ground < 1.5:
                                continue
                        position.y = ground
                var deer := entry["node"] as Node3D
                deer.global_position = position
                entry["state"] = "idle"
                entry["timer"] = randf_range(1.0, 3.0)
                _play(entry, "Idle")
                print("DEER_RECYCLE zone=%d pos=%.1f,%.1f" % [zone, position.x, position.z])
                return


func _zone_of(position: Vector3) -> int:
        var zone_x := int(floor(position.x / ZONE_SIZE))
        var zone_z := int(floor(position.z / ZONE_SIZE))
        return zone_x * 8192 + zone_z
