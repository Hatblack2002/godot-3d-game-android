# ORDEN 0.7 punto 10 — animales terrestres (ciervo CC0 Quaternius, 13 clips).
#
# Comportamiento simple y barato:
# - Pool de POOL_SIZE ciervos activos (<= MAX_PER_ZONE por zona de 120 m).
# - Estados: PASTAR (Eating), DEAMBULAR (Walk hacia un punto cercano),
#   HUIR (Gallop alejándose) cuando el jugador entra en 8 m, IDLE (Idle).
# - Los ciervos lejos del jugador (> 140 m) se recolocan cerca (pooling, sin
#   instanciar nada en caliente). Animaciones por AnimationPlayer del GLB.
extends Node

const DEER_SCENE := "res://assets/animals/deer.glb"
const POOL_SIZE := 3
const MAX_PER_ZONE := 2          # entidades activas por zona de ZONE_SIZE
const ZONE_SIZE := 120.0
const FLEE_RADIUS := 8.0
const RECYCLE_RADIUS := 140.0
const SPEED_WALK := 1.5
const SPEED_GALLOP := 7.0

var _deer: Array = []   # {node, anim, state, target, zone}


func _ready() -> void:
        var packed := load(DEER_SCENE) as PackedScene
        if packed == null:
                push_error("No se pudo cargar " + DEER_SCENE)
                return
        for index in range(POOL_SIZE):
                var deer := packed.instantiate() as Node3D
                deer.name = "Deer%d" % index
                add_child(deer)
                var entry := {"node": deer, "anim": "", "state": "idle",
                              "target": Vector3.ZERO, "zone": -1, "timer": 0.0}
                _deer.append(entry)
        print("ANIMALS_SETUP pool=%d max_per_zone=%d zone=%.0f asset=deer_cc0" % [
                        POOL_SIZE, MAX_PER_ZONE, ZONE_SIZE])


func _physics_process(delta: float) -> void:
        var player := get_tree().get_first_node_in_group("player") as Node3D
        if player == null:
                return
        var world := get_tree().get_first_node_in_group("world")
        for entry in _deer:
                var deer := entry["node"] as Node3D
                var distance := deer.global_position.distance_to(player.global_position)
                # Pooling: recoloca los ciervos lejanos cerca del jugador.
                if distance > RECYCLE_RADIUS:
                        _respawn_near(entry, player, world)
                        continue
                var state: String = entry["state"]
                if distance < FLEE_RADIUS and state != "flee":
                        entry["state"] = "flee"
                        var away := (deer.global_position - player.global_position)
                        away.y = 0.0
                        away = away.normalized()
                        entry["target"] = deer.global_position + away * 40.0
                        _play(entry, "Gallop")
                        print("DEER_STATE flee pos=%.1f,%.1f dist=%.1f" % [
                                        deer.global_position.x, deer.global_position.z, distance])
                match state:
                        "idle":
                                entry["timer"] -= delta
                                if entry["timer"] <= 0.0:
                                        var roll := randf()
                                        if roll < 0.45:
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
                                entry["timer"] -= delta
                                if deer.global_position.distance_to(entry["target"]) < 2.0 \
                                                or entry["timer"] <= 0.0:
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
        deer.rotation.y = atan2(direction.x, direction.z)
        var next := deer.global_position + direction * speed * delta
        if world != null and world.has_method("height_at"):
                next.y = float(world.call("height_at", next.x, next.z))
        deer.global_position = next


func _play(entry: Dictionary, anim_name: String) -> void:
        var deer := entry["node"] as Node3D
        var anim_player := _find_anim_player(deer)
        if anim_player != null and anim_player.has_animation(anim_name):
                anim_player.play(anim_name)
                entry["anim"] = anim_name


func _find_anim_player(node: Node) -> AnimationPlayer:
        if node is AnimationPlayer:
                return node
        for child in node.get_children():
                var found := _find_anim_player(child)
                if found != null:
                        return found
        return null


func _respawn_near(entry: Dictionary, player: Node3D, world: Node) -> void:
        # Recolocación en el anillo 25-60 m, sobre pasto, con límite por zona.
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
