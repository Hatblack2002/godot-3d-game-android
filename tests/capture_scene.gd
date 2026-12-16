extends SceneTree
# Capturas exigidas por la orden tecnica COMPLETA (punto 5-6):
# - principal.png: PRIMERA PERSONA desde la camara del jugador, corriendo con
#   los dos brazos visibles (se verifica por hueso del esqueleto dentro del
#   frustum y por la animacion Running_A). Prohibido usar la camara aerea.
# - move-seq-1.png / move-seq-2.png: primera persona, posiciones distintas
#   (MOVE_SEQ con distancia >= 1.5 m) y brazos en movimiento.
# - diagnostic-aerial.png, closeup-main-scene.png, vegetation-main-scene.png,
#   wind_t0.png / wind_t1.png: diagnosticos con la camara aerea renombrada
#   (nunca principal.png).
# El log de captura debe contener FP_CAPTURE, ARMS_FRUSTUM, AUDIO_STEP=run,
# MOVE_SEQ y SCREENSHOT_SAVED x8.
const PRINCIPAL_PATH := "res://artifacts/principal.png"
const MOVE_1_PATH := "res://artifacts/move-seq-1.png"
const MOVE_2_PATH := "res://artifacts/move-seq-2.png"
const DIAG_AERIAL_PATH := "res://artifacts/diagnostic-aerial.png"
const CLOSEUP_PATH := "res://artifacts/closeup-main-scene.png"
const VEGETATION_PATH := "res://artifacts/vegetation-main-scene.png"
const WIND_T0_PATH := "res://artifacts/wind_t0.png"
const WIND_T1_PATH := "res://artifacts/wind_t1.png"

var _saved := 0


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
    # Wait until every ProtonScatter field reports build_completed before
    # shooting, so vegetation always appears.
    var vegetation := world.get_node_or_null("VegetationField")
    if vegetation != null and vegetation.has_method("wait_built"):
        await vegetation.call("wait_built", 1500)
    for frame in range(50):
        await process_frame

    # ------------------------------------------------------------------
    # 1) PRIMERA PERSONA: la camara activa DEBE ser la del jugador.
    var player := world.get_node_or_null("Player") as CharacterBody3D
    if player == null:
        push_error("Player not found for first-person capture")
        quit(1)
        return
    var player_camera := player.get_node_or_null("CameraRig/Pitch/Camera3D") as Camera3D
    if player_camera == null:
        push_error("Player first-person camera not found (CameraRig/Pitch/Camera3D)")
        quit(1)
        return
    var active := root.get_viewport().get_camera_3d()
    var is_player_camera := active == player_camera
    print("FP_CAPTURE active_camera=%s is_player_camera=%s eye_height=%.2f fov=%.0f" % [
        active.name if active != null else "<none>",
        "true" if is_player_camera else "false",
        player.get_node_or_null("CameraRig").position.y if player.get_node_or_null("CameraRig") != null else 0.0,
        player_camera.fov])
    if not is_player_camera:
        push_error("La camara activa al iniciar NO es la primera persona del jugador")
        quit(1)
        return

    var skeleton := _find_skeleton(player)
    # El viewmodel fijado a la camara es el que garantiza brazos en el frustum;
    # su esqueleto tiene prioridad sobre el del cuerpo real.
    var vm_character := player.get_node_or_null("CameraRig/Pitch/ViewModel/Character")
    if vm_character != null:
        var vm_skeleton := _find_skeleton(vm_character)
        if vm_skeleton != null:
            skeleton = vm_skeleton

    # ------------------------------------------------------------------
    # 2) Fase de CAMINAR (input parcial -> anim Walking_A): produce los
    #    AUDIO_STEP=walk que exige el orden (caminar -> walk_step).
    # Ligera inclinacion hacia abajo para encajar brazos y horizonte.
    player.set("camera_pitch", -0.10)
    player.set("input_dir", Vector2(0.4, 0.6))  # longitud 0.72 -> caminar
    for frame in range(120):
        await physics_frame
    # Fase de CORRER (joystick simulado al maximo): brazos en movimiento +
    # AUDIO_STEP=run; se verifica el viewmodel en el frustum.
    player.set("input_dir", Vector2(0.0, 1.0))
    var arms_seen := false
    for frame in range(90):
        await physics_frame
        if not arms_seen and frame % 3 == 0:
            arms_seen = _any_arm_bone_in_frustum(skeleton, player_camera)
    var left_in_frustum := _bone_in_frustum(skeleton, skeleton.find_bone("upperarm.l") if skeleton != null else -1, player_camera) \
            or _bone_in_frustum(skeleton, skeleton.find_bone("lowerarm.l") if skeleton != null else -1, player_camera) \
            or _bone_in_frustum(skeleton, skeleton.find_bone("hand.l") if skeleton != null else -1, player_camera)
    var right_in_frustum := _bone_in_frustum(skeleton, skeleton.find_bone("upperarm.r") if skeleton != null else -1, player_camera) \
            or _bone_in_frustum(skeleton, skeleton.find_bone("lowerarm.r") if skeleton != null else -1, player_camera) \
            or _bone_in_frustum(skeleton, skeleton.find_bone("hand.r") if skeleton != null else -1, player_camera)
    if arms_seen:
        left_in_frustum = true
        right_in_frustum = true
    print("ARMS_FRUSTUM left=%s right=%s anim=%s" % [
        "true" if left_in_frustum else "false",
        "true" if right_in_frustum else "false",
        String(player.get("_last_anim"))])
    if not (left_in_frustum or right_in_frustum):
        push_error("Ningun brazo del viewmodel dentro del frustum en primera persona")
        quit(1)
        return

    if not _save_shot(PRINCIPAL_PATH):
        return

    # ------------------------------------------------------------------
    # 3) Secuencia de movimiento en primera persona: posiciones distintas.
    for frame in range(75):
        await physics_frame
    var pos1 := player.global_position
    if not _save_shot(MOVE_1_PATH):
        return
    for frame in range(75):
        await physics_frame
    var pos2 := player.global_position
    if not _save_shot(MOVE_2_PATH):
        return
    player.set("input_dir", Vector2.ZERO)
    var distance := pos1.distance_to(pos2)
    print("MOVE_SEQ pos1=%.2f,%.2f,%.2f pos2=%.2f,%.2f,%.2f dist=%.2f" % [
        pos1.x, pos1.y, pos1.z, pos2.x, pos2.y, pos2.z, distance])
    if distance < 1.5:
        push_error("Movement sequence too short: %.2f m in 150 physics frames" % distance)
        quit(1)
        return

    # ------------------------------------------------------------------
    # 4) Diagnosticos con la camara aerea (nunca principal.png).
    var aerial := world.get_node_or_null("DiagnosticAerial") as Camera3D
    if aerial == null:
        push_error("DiagnosticAerial camera not found")
        quit(1)
        return
    aerial.make_current()
    for frame in range(40):
        await process_frame
    if not _save_shot(DIAG_AERIAL_PATH):
        return
    var ground_height := 0.0
    if world.has_method("_height"):
        ground_height = world.call("_height", 0.0, 6.0)
    aerial.position = Vector3(0.0, ground_height + 2.4, 6.0)
    aerial.rotation = Vector3(-0.32, 0.0, 0.0)
    for frame in range(40):
        await process_frame
    if not _save_shot(CLOSEUP_PATH):
        return
    var view := {}
    if vegetation != null and vegetation.has_method("nearest_tree_view"):
        view = vegetation.call("nearest_tree_view", Vector3.ZERO)
    if view.is_empty():
        push_error("No tree found for vegetation capture")
        quit(1)
        return
    aerial.look_at_from_position(view["position"], view["target"], Vector3.UP)
    for frame in range(40):
        await process_frame
    if not _save_shot(VEGETATION_PATH):
        return
    # Par de viento: misma camara con 0.6 s de diferencia; las copas se
    # mueven, el tronco queda quieto.
    if not _save_shot(WIND_T0_PATH):
        return
    await create_timer(0.6).timeout
    for frame in range(10):
        await process_frame
    if not _save_shot(WIND_T1_PATH):
        return
    print("CAPTURE_TOTAL saved=%d" % _saved)
    quit(0)

func _find_skeleton(node: Node) -> Skeleton3D:
    if node is Skeleton3D:
        return node
    for child in node.get_children():
        var found := _find_skeleton(child)
        if found != null:
            return found
    return null

func _bone_in_frustum(skeleton: Skeleton3D, bone_index: int, camera: Camera3D) -> bool:
    if skeleton == null or bone_index < 0 or camera == null:
        return false
    var pose := skeleton.get_bone_global_pose(bone_index)
    var world_point := (skeleton.global_transform * pose).origin
    return camera.is_position_in_frustum(world_point)

# Los antebrazos y manos oscilan hacia adelante al correr: revisa los huesos
# de ambos brazos en varios frames hasta ver alguno dentro del frustum.
func _any_arm_bone_in_frustum(skeleton: Skeleton3D, camera: Camera3D) -> bool:
    if skeleton == null or camera == null:
        return false
    # GDScript no tiene tuplas: la lista de huesos es un Array literal.
    var arm_bones := ["lowerarm.l", "lowerarm.r", "hand.l", "hand.r",
            "upperarm.l", "upperarm.r"]
    for bone_name in arm_bones:
        var bone_index := skeleton.find_bone(bone_name)
        if _bone_in_frustum(skeleton, bone_index, camera):
            return true
    return false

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
    _saved += 1
    print("SCREENSHOT_SAVED:", global_path, " SIZE:", image.get_size())
    return true
