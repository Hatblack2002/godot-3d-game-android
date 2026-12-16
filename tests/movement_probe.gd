extends SceneTree
# Prueba headless de movimiento (orden 0.3.2, prioridad 1): simula el input
# del joystick escribiendo player.input_dir (lo mismo que hace TouchControls)
# y verifica que el CharacterBody3D cambia de posición sobre la colisión
# HeightMapShape3D del terreno. Imprime PLAYER_MOVE_TEST y termina 0 (ok) o 2.

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var packed := load("res://Main.tscn") as PackedScene
    if packed == null:
        print("PLAYER_MOVE_TEST fail=true reason=main_scene_missing")
        quit(2)
        return
    var world := packed.instantiate()
    root.add_child(world)
    for frame in range(20):
        await process_frame
    var player := world.get_node_or_null("Player") as CharacterBody3D
    if player == null:
        print("PLAYER_MOVE_TEST fail=true reason=player_missing")
        quit(2)
        return
    var start := player.global_position
    # Input simulado: adelante con un poco de deriva lateral (joystick ~0.94).
    player.set("input_dir", Vector2(0.3, 1.0))
    for frame in range(150):
        await physics_frame
    var end := player.global_position
    player.set("input_dir", Vector2.ZERO)
    for frame in range(10):
        await physics_frame
    var dist := start.distance_to(end)
    var on_floor := player.is_on_floor()
    var ok := dist > 2.0 and on_floor
    print("PLAYER_MOVE_TEST from=%.2f,%.2f,%.2f to=%.2f,%.2f,%.2f dist=%.2f on_floor=%s ok=%s" % [
        start.x, start.y, start.z, end.x, end.y, end.z, dist,
        "true" if on_floor else "false", "true" if ok else "false"])
    quit(0 if ok else 2)
