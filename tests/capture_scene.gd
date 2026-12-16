extends SceneTree
const MAIN_PATH := "res://artifacts/main-scene.png"
const CLOSEUP_PATH := "res://artifacts/closeup-main-scene.png"
const VEGETATION_PATH := "res://artifacts/vegetation-main-scene.png"
const WIND_T0_PATH := "res://artifacts/wind_t0.png"
const WIND_T1_PATH := "res://artifacts/wind_t1.png"
const PLAYER_PATH := "res://artifacts/player-view.png"
const MOVE_1_PATH := "res://artifacts/move-seq-1.png"
const MOVE_2_PATH := "res://artifacts/move-seq-2.png"

func _initialize() -> void:
    call_deferred("_capture_main_scene")

func _capture_main_scene() -> void:
    var packed_scene := load("res://Main.tscn") as PackedScene
    if packed_scene == null:
        push_error("Main.tscn could not be loaded")
        quit(1)
        return
    var world := packed_scene.instantiate()
    root.add_child(world)
    # Wait until every ProtonScatter field reports build_completed (with a
    # generous timeout) before shooting, so vegetation always appears.
    var vegetation := world.get_node_or_null("VegetationField")
    if vegetation != null and vegetation.has_method("wait_built"):
        await vegetation.call("wait_built", 1500)
    for frame in range(50):
        await process_frame
    if not _save_shot(MAIN_PATH):
        return
    # Second angle: low camera close to the ground to verify the three
    # photographic materials (grass, soil, rock) up close. Validation gates only
    # apply to the main capture; the closeup is for visual inspection.
    var camera := world.get_node_or_null("Camera3D") as Camera3D
    if camera == null:
        push_error("Camera3D not found for closeup capture")
        quit(1)
        return
    var ground_height := 0.0
    if world.has_method("_height"):
        ground_height = world.call("_height", 0.0, 6.0)
    camera.position = Vector3(0.0, ground_height + 2.4, 6.0)
    camera.rotation = Vector3(-0.32, 0.0, 0.0)
    for frame in range(40):
        await process_frame
    if not _save_shot(CLOSEUP_PATH):
        return
    # Third angle: eye-level shot framed on the nearest scattered tree, to
    # verify the real GLB vegetation (trunk, canopy with photo texture, rocks).
    var view := {}
    if vegetation != null and vegetation.has_method("nearest_tree_view"):
        view = vegetation.call("nearest_tree_view", Vector3.ZERO)
    if view.is_empty():
        push_error("No tree found for vegetation capture")
        quit(1)
        return
    camera.look_at_from_position(view["position"], view["target"], Vector3.UP)
    for frame in range(40):
        await process_frame
    if not _save_shot(VEGETATION_PATH):
        return
    # Wind pair (orden técnica punto 2): misma cámara con 0.6 s de diferencia;
    # las copas se mueven, el tronco queda quieto.
    if not _save_shot(WIND_T0_PATH):
        return
    await create_timer(0.6).timeout
    for frame in range(10):
        await process_frame
    if not _save_shot(WIND_T1_PATH):
        return
    # Fourth angle: third-person close view of the animated humanoid player
    # (orden 0.3.2, punto 5): el personaje con textura debe verse de cerca.
    var player_camera := world.get_node_or_null("Player/CameraRig/SpringArm3D/Camera3D") as Camera3D
    if player_camera == null:
        push_error("Player third-person camera not found")
        quit(1)
        return
    player_camera.make_current()
    for frame in range(40):
        await process_frame
    if not _save_shot(PLAYER_PATH):
        return
    # Secuencia de movimiento (orden 0.3.2, punto 5): dos capturas con la
    # posición distinta del jugador, escribiendo input_dir como el joystick.
    var player := world.get_node_or_null("Player")
    if player == null or not (player is CharacterBody3D):
        push_error("Player not found for movement sequence")
        quit(1)
        return
    var character := player as CharacterBody3D
    character.set("input_dir", Vector2(0.4, 1.0))
    for frame in range(75):
        await physics_frame
    var pos1 := (player as Node3D).global_position
    if not _save_shot(MOVE_1_PATH):
        return
    for frame in range(75):
        await physics_frame
    var pos2 := (player as Node3D).global_position
    if not _save_shot(MOVE_2_PATH):
        return
    character.set("input_dir", Vector2.ZERO)
    var distance := pos1.distance_to(pos2)
    print("MOVE_SEQ pos1=%.2f,%.2f,%.2f pos2=%.2f,%.2f,%.2f dist=%.2f" % [
        pos1.x, pos1.y, pos1.z, pos2.x, pos2.y, pos2.z, distance])
    if distance < 1.5:
        push_error("Movement sequence too short: %.2f m in 150 physics frames" % distance)
        quit(1)
        return
    quit(0)

func _save_shot(output_path: String) -> bool:
    var image := root.get_texture().get_image()
    if image.is_empty():
        push_error("Viewport image is empty for " + output_path)
        quit(1)
        return false
    var global_path := ProjectSettings.globalize_path(output_path)
    DirAccess.make_dir_recursive_absolute(global_path.get_base_dir())
    var error := image.save_png(global_path)
    if error != OK:
        push_error("Failed to save %s: %s" % [output_path, error])
        quit(1)
        return false
    print("SCREENSHOT_SAVED:", global_path, " SIZE:", image.get_size())
    return true
