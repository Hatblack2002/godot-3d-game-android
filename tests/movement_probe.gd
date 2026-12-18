extends SceneTree
# Prueba real de la ruta tactil: eventos de dedo -> joystick -> input_dir
# -> CharacterBody3D -> colision del terreno. Tambien exige minimapa de la
# rejilla topografica real.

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
    for frame in range(30):
        await process_frame
    var player := world.get_node_or_null("Player") as CharacterBody3D
    if player == null:
        print("PLAYER_MOVE_TEST fail=true reason=player_missing")
        quit(2)
        return
    var controls := player.get_node_or_null("TouchControls")
    if controls == null:
        print("PLAYER_MOVE_TEST fail=true reason=touch_controls_missing")
        quit(2)
        return

    # Espera a que el mapa se construya desde height_grid (401x401).
    for frame in range(240):
        if controls.get("_map_texture") != null:
            break
        await process_frame
    var map_ready := controls.get("_map_texture") != null

    # Recalcula los rectángulos tras inicializar el viewport headless.
    # La CI no garantiza 1280x720; las coordenadas fijas hacían que el toque
    # no alcanzara el botón CORRER aunque el movimiento sí funcionara.
    var buttons: Array = controls.get("_buttons")
    for button in buttons:
        button["rect"] = controls.call("_btn_rect", String(button["id"]))

    # Verifica que correr sea mantener y que se desactive al levantar el dedo.
    var run_down := InputEventScreenTouch.new()
    run_down.index = 2
    run_down.pressed = true
    var run_rect: Rect2 = controls.call("_btn_rect", "run")
    run_down.position = run_rect.get_center()
    controls.call("_handle_touch", run_down)
    var run_pressed := bool(player.get("force_run"))
    var run_up := InputEventScreenTouch.new()
    run_up.index = 2
    run_up.pressed = false
    run_up.position = run_down.position
    controls.call("_handle_touch", run_up)
    var run_released := not bool(player.get("force_run"))

    # El minimapa se puede ampliar y cerrar tocando la pantalla.
    var map_down := InputEventScreenTouch.new()
    map_down.index = 3
    map_down.pressed = true
    var map_rect: Rect2 = controls.call("_btn_rect", "map")
    map_down.position = map_rect.get_center()
    controls.call("_handle_touch", map_down)
    var map_expanded := bool(controls.get("_map_expanded"))
    var map_close := InputEventScreenTouch.new()
    map_close.index = 4
    map_close.pressed = true
    map_close.position = Vector2(640.0, 360.0)
    controls.call("_handle_touch", map_close)
    var map_closed := not bool(controls.get("_map_expanded"))

    var start := player.global_position
    var down := InputEventScreenTouch.new()
    down.index = 0
    down.pressed = true
    down.position = Vector2(220.0, 500.0)
    controls.call("_handle_touch", down)

    var drag := InputEventScreenDrag.new()
    drag.index = 0
    drag.position = Vector2(220.0, 420.0)
    controls.call("_handle_drag", drag)
    var joystick_input: Vector2 = player.get("input_dir")
    var joystick_ok := joystick_input.y > 0.75

    for frame in range(150):
        await physics_frame

    var up := InputEventScreenTouch.new()
    up.index = 0
    up.pressed = false
    up.position = drag.position
    controls.call("_handle_touch", up)
    var released_input: Vector2 = player.get("input_dir")
    var released := released_input.length() < 0.01
    for frame in range(10):
        await physics_frame

    var end := player.global_position
    var dist := start.distance_to(end)
    var on_floor := player.is_on_floor()
    var ok := dist > 2.0 and on_floor and joystick_ok and released and map_ready \
        and run_pressed and run_released and map_expanded and map_closed
    print("PLAYER_MOVE_TEST from=%.2f,%.2f,%.2f to=%.2f,%.2f,%.2f dist=%.2f on_floor=%s joystick=%s released=%s run_pressed=%s run_released=%s map_ready=%s map_expanded=%s map_closed=%s ok=%s" % [
        start.x, start.y, start.z, end.x, end.y, end.z, dist,
        "true" if on_floor else "false", "true" if joystick_ok else "false",
        "true" if released else "false", "true" if run_pressed else "false",
        "true" if run_released else "false", "true" if map_ready else "false",
        "true" if map_expanded else "false", "true" if map_closed else "false",
        "true" if ok else "false"])
    quit(0 if ok else 2)
