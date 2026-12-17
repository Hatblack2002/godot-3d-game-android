# ORDEN 0.7 punto 8 — capas de ambiente + pasos por superficie.
#
# - Buses de audio creados por codigo (AudioServer.add_bus): "Ambient" y
#   "SFX"; cada reproductor se enruta a su bus (volumen por bus).
# - Capas: viento (2D, siempre), aves de dia, grillos de noche (ciclo de
#   480 s: fase dia/noche con fundido), agua de orilla (3D en el punto de
#   playa mas cercano, atenuacion por distancia).
# - La superficie bajo el jugador la calcula player.gd (SURFACE_TYPE); aqui
#   solo se exponen los streams por superficie para los pasos.
extends Node

const DAY_LENGTH := 480.0   # ciclo dia/noche completo (segundos)

const STREAMS := {
    "wind": "res://assets/audio_ambient/wind_loop.ogg",
    "birds": "res://assets/audio_ambient/birds_day.ogg",
    "crickets": "res://assets/audio_ambient/crickets_night.ogg",
    "shore": "res://assets/audio_ambient/water_shore.ogg",
}

var world_time := 60.0   # empieza de dia
var _wind: AudioStreamPlayer
var _birds: AudioStreamPlayer
var _crickets: AudioStreamPlayer
var _shore: AudioStreamPlayer3D
var _is_day := true


func _ready() -> void:
        _setup_buses()
        _wind = _make_player(STREAMS["wind"], "Ambient", -14.0, true)
        _birds = _make_player(STREAMS["birds"], "Ambient", -12.0, true)
        _crickets = _make_player(STREAMS["crickets"], "Ambient", -10.0, true)
        _wind.play()
        _birds.play()
        # Agua de orilla: emisora 3D en el punto de playa del mundo.
        var world := get_tree().get_first_node_in_group("world")
        var shore_position := Vector3.ZERO
        if world != null and world.has_method("shore_point"):
                var shore: Dictionary = world.call("shore_point")
                shore_position = shore["position"]
        _shore = AudioStreamPlayer3D.new()
        _shore.bus = "Ambient"
        _shore.stream = load(STREAMS["shore"])
        _shore.unit_size = 26.0
        _shore.max_db = 3.0
        _shore.volume_db = -6.0
        _shore.position = shore_position
        add_child(_shore)
        _shore.play()
        print("AMBIENT_SETUP buses=Ambient|SFX wind=true birds=true crickets=true shore=true day_length=%.0f" % DAY_LENGTH)


func _setup_buses() -> void:
        # Buses "Ambient" y "SFX" colgados del Master (volumen por bus, punto 8).
        for bus_name in ["Ambient", "SFX"]:
                if AudioServer.get_bus_index(bus_name) == -1:
                        var index := AudioServer.bus_count
                        AudioServer.add_bus(index)
                        AudioServer.set_bus_name(index, bus_name)
                        AudioServer.set_bus_send(index, "Master")


func _make_player(stream_path: String, bus: String, volume_db: float, loop: bool) -> AudioStreamPlayer:
        var player := AudioStreamPlayer.new()
        player.bus = bus
        player.volume_db = volume_db
        var stream := load(stream_path)
        if stream is AudioStreamOggVorbis:
                (stream as AudioStreamOggVorbis).loop = loop
        player.stream = stream
        add_child(player)
        return player


func _process(delta: float) -> void:
        world_time = fmod(world_time + delta, DAY_LENGTH)
        var day := world_time < DAY_LENGTH * 0.6   # 60% dia, 40% noche
        if day != _is_day:
                _is_day = day
                print("DAY_PHASE day=%s t=%.0f" % ["true" if day else "false", world_time])
        var target_birds := 0.0 if not day else -12.0
        var target_crickets := -10.0 if not day else -34.0
        _birds.volume_db = lerpf(_birds.volume_db, target_birds, clampf(delta * 0.8, 0.0, 1.0))
        _crickets.volume_db = lerpf(_crickets.volume_db, target_crickets, clampf(delta * 0.8, 0.0, 1.0))
        # La emisora de orilla sigue al jugador para que se oiga cerca del agua.
        var player := get_tree().get_first_node_in_group("player") as Node3D
        if player != null and _shore != null:
                var shore_flat := Vector2(_shore.position.x, _shore.position.z)
                var player_flat := Vector2(player.global_position.x, player.global_position.z)
                var distance := shore_flat.distance_to(player_flat)
                _shore.volume_db = lerpf(_shore.volume_db, clampf(-4.0 - distance * 0.09, -34.0, -4.0), clampf(delta * 2.0, 0.0, 1.0))
