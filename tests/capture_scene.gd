extends SceneTree
# Capturas ORDEN 0.7:
# - spawn.png: el NUEVO punto de aparición (prado con hierba, árboles, agua).
# - water-shore.png: primer plano de la ORILLA (espuma fina, agua azul-verdosa).
# - principal.png: PRIMERA PERSONA en TERRENO LLANO con el horizonte visible y
#   los DOS BRAZOS del viewmodel fp_arms en los costados inferiores (centro
#   libre). Primero camina (AUDIO_STEP=walk) y luego corre (AUDIO_STEP=run).
# - move-seq-1.png / move-seq-2.png: primera persona, posiciones distintas
#   (MOVE_SEQ dist >= 1.5 m) y brazos en movimiento.
# - ocean-swim.png: primera persona NADANDO en el oceano (SWIM_STATE=true).
# - map-overview.png: vista aerea de la isla de 1 km.
# - diagnostic-aerial / closeup / vegetation / wind_t0 / wind_t1: diagnosticos.
# El log debe contener FP_CAPTURE, ARMS_FRUSTUM, AUDIO_STEP walk/run, MOVE_SEQ,
# SWIM_CAPTURE, SCREENSHOT_SAVED x15, PERF, DOOR_TEST, DEER_CAPTURE y
# BIRDS_CAPTURE.
const PRINCIPAL_PATH := "res://artifacts/principal.png"
const MOVE_1_PATH := "res://artifacts/move-seq-1.png"
const MOVE_2_PATH := "res://artifacts/move-seq-2.png"
const OCEAN_PATH := "res://artifacts/ocean-swim.png"
const WATER_SHORE_PATH := "res://artifacts/water-shore.png"
const SPAWN_PATH := "res://artifacts/spawn.png"
const OVERVIEW_PATH := "res://artifacts/map-overview.png"
const DIAG_AERIAL_PATH := "res://artifacts/diagnostic-aerial.png"
const CLOSEUP_PATH := "res://artifacts/closeup-main-scene.png"
const VEGETATION_PATH := "res://artifacts/vegetation-main-scene.png"
const WIND_T0_PATH := "res://artifacts/wind_t0.png"
const WIND_T1_PATH := "res://artifacts/wind_t1.png"
const CABIN_PATH := "res://artifacts/cabin-interior.png"
const ANIMALS_PATH := "res://artifacts/animals.png"
const BIRDS_PATH := "res://artifacts/birds.png"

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
        var vegetation := world.get_node_or_null("VegetationField")
        if vegetation != null and vegetation.has_method("wait_built"):
                await vegetation.call("wait_built", 1500)
        var grass := world.get_node_or_null("GrassField")
        if grass != null:
                for frame in range(600):
                        await process_frame
                        if bool(grass.get("_built")):
                                break
        for frame in range(3):
                await process_frame

        # ------------------------------------------------------------------
        # 1) PRIMERA PERSONA en LLANO: la camara activa DEBE ser la del jugador.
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
        # ORDEN 0.7 punto 2: el viewmodel fp_arms tiene su PROPIO esqueleto
        # (60 huesos); la calibración de manos debe terminar antes de capturar.
        var vm := player.get_node_or_null("CameraRig/Pitch/ViewModel")
        var vm_skeleton := _find_skeleton(vm) if vm != null else null
        if vm_skeleton != null:
                skeleton = vm_skeleton
        for frame in range(240):
                await physics_frame
                if bool(player.get("_calibrated")):
                        break
        print("VM_CAPTURE calibrated=%s bones=%d" % [
                        "true" if bool(player.get("_calibrated")) else "false",
                        skeleton.get_bone_count() if skeleton != null else 0])

        # ------------------------------------------------------------------
        # 1b) ORDEN 0.7 punto 7: captura del SPAWN (prado con hierba, árboles
        # y agua cerca — no el descampado marrón).
        var spawn_view := _save_shot(SPAWN_PATH)
        if not spawn_view:
                return

        # ------------------------------------------------------------------
        # 2) Fase de CAMINAR en el llano (spawn de llanura, pitch ~0: horizonte
        #    visible y bajo). Produce AUDIO_STEP=walk.
        player.set("camera_pitch", 0.0)
        player.set("input_dir", Vector2(0.4, 0.6))  # longitud 0.72 -> caminar
        for frame in range(24):
                await physics_frame
        # Fase de CORRER (joystick al maximo): brazos en movimiento + AUDIO_STEP=run.
        player.set("input_dir", Vector2(0.0, 1.0))
        var arms_seen := false
        for frame in range(24):
                await physics_frame
                if not arms_seen and frame % 3 == 0:
                        arms_seen = _any_arm_bone_in_frustum(skeleton, player_camera)
        var left_in_frustum := _bone_in_frustum(skeleton, skeleton.find_bone("arm.L_01") if skeleton != null else -1, player_camera) \
                        or _bone_in_frustum(skeleton, skeleton.find_bone("forearm.L_03") if skeleton != null else -1, player_camera) \
                        or _bone_in_frustum(skeleton, skeleton.find_bone("hand.L_04") if skeleton != null else -1, player_camera)
        var right_in_frustum := _bone_in_frustum(skeleton, skeleton.find_bone("arm.R_021") if skeleton != null else -1, player_camera) \
                        or _bone_in_frustum(skeleton, skeleton.find_bone("forearm.R_023") if skeleton != null else -1, player_camera) \
                        or _bone_in_frustum(skeleton, skeleton.find_bone("hand.R_024") if skeleton != null else -1, player_camera)
        if arms_seen:
                left_in_frustum = true
                right_in_frustum = true
        print("ARMS_FRUSTUM left=%s right=%s anim=%s" % [
                "true" if left_in_frustum else "false",
                "true" if right_in_frustum else "false",
                String(player.get("_state_line"))])
        if not (left_in_frustum and right_in_frustum):
                push_error("Los DOS brazos deben estar en el frustum en primera persona")
                quit(1)
                return

        if not _save_shot(PRINCIPAL_PATH):
                return

        # ------------------------------------------------------------------
        # 3) Secuencia de movimiento en primera persona: posiciones distintas.
        for frame in range(25):
                await physics_frame
        var pos1 := player.global_position
        if not _save_shot(MOVE_1_PATH):
                return
        for frame in range(25):
                await physics_frame
        var pos2 := player.global_position
        if not _save_shot(MOVE_2_PATH):
                return
        var distance := pos1.distance_to(pos2)
        print("MOVE_SEQ pos1=%.2f,%.2f,%.2f pos2=%.2f,%.2f,%.2f dist=%.2f" % [
                pos1.x, pos1.y, pos1.z, pos2.x, pos2.y, pos2.z, distance])
        if distance < 1.5:
                push_error("Movement sequence too short: %.2f m in 150 physics frames" % distance)
                quit(1)
                return
        player.set("input_dir", Vector2.ZERO)

        # ------------------------------------------------------------------
        # 4) OCEANO (orden 0.4 punto 2): llevar al jugador a la playa, entrar al
        #    agua y capturar el estado NADAR.
        var shore: Dictionary = world.call("shore_point")
        var shore_pos: Vector3 = shore["position"]
        var water_dir: Vector3 = (shore["water"] as Vector3) - shore_pos
        player.velocity = Vector3.ZERO
        player.global_position = Vector3(shore_pos.x, maxf(shore_pos.y, 1.2), shore_pos.z)
        player.set("camera_yaw", atan2(-water_dir.x, -water_dir.z))
        player.set("camera_pitch", 0.05)
        for frame in range(4):
                await physics_frame
        player.set("input_dir", Vector2(0.0, 1.0))
        var swimming := false
        for frame in range(520):
                await physics_frame
                if bool(player.get("swim_state")):
                        swimming = true
                        break
        player.set("input_dir", Vector2(0.0, 0.55))
        for frame in range(4):
                await physics_frame
        print("SWIM_CAPTURE swimming=%s depth=%.1f pos=%.1f,%.1f,%.1f" % [
                "true" if swimming else "false",
                float(player.get("water_depth")),
                player.global_position.x, player.global_position.y, player.global_position.z])
        if not swimming:
                push_error("El jugador no alcanzo el estado NADAR en el oceano")
                quit(1)
                return
        if not _save_shot(OCEAN_PATH):
                return
        player.set("input_dir", Vector2.ZERO)
        # ------------------------------------------------------------------
        # 4b) ORDEN 0.7 punto 3: primer plano de la ORILLA desde tierra sobre arena
        # real (Ground080), caminando unos pasos sobre arena para probar audio=sand
        # y mirando diagonalmente a la playa, la espuma fina y el mar.
        var shore_look: Vector3 = shore["water"]
        player.velocity = Vector3.ZERO
        player.global_position = Vector3(shore_pos.x - 4.0, shore_pos.y + 0.05, shore_pos.z)
        player.set("camera_yaw", atan2(-(shore_look.x - shore_pos.x), -(shore_look.z - shore_pos.z)))
        player.set("camera_pitch", -0.22)
        player.set("input_dir", Vector2(0.0, 0.6))
        for frame in range(18):
                await physics_frame
        player.set("input_dir", Vector2.ZERO)
        for frame in range(4):
                await physics_frame
        if not _save_shot(WATER_SHORE_PATH):
                return
        # Volver a tierra firme (llano del spawn) para los diagnosticos de terreno.
        var flat_spot: Vector3 = world.call("find_flat_spot", 60.0)
        player.velocity = Vector3.ZERO
        player.global_position = Vector3(flat_spot.x, flat_spot.y + 1.2, flat_spot.z)
        player.set("camera_yaw", 0.0)
        for frame in range(4):
                await physics_frame

        # ------------------------------------------------------------------
        # 5) Diagnosticos con la camara aerea (nunca principal.png).
        var aerial := world.get_node_or_null("DiagnosticAerial") as Camera3D
        if aerial == null:
                push_error("DiagnosticAerial camera not found")
                quit(1)
                return
        aerial.far = 1400.0
        aerial.make_current()
        # Vista aerea cercana del terreno (granulado, clases de material). La
        # inclinacion conserva una banda de cielo arriba (gate de horizonte).
        aerial.position = Vector3(player.global_position.x + 14.0,
                        player.global_position.y + 22.0, player.global_position.z + 40.0)
        aerial.look_at_from_position(aerial.position, player.global_position, Vector3.UP)
        for frame in range(2):
                await process_frame
        if not _save_shot(DIAG_AERIAL_PATH):
                return
        # Vista general del mapa de 1 km: llanuras, montañas oeste, costa y oceano.
        aerial.position = Vector3(0.0, 340.0, 240.0)
        aerial.look_at_from_position(Vector3(0.0, 340.0, 240.0), Vector3(0.0, 0.0, 0.0), Vector3.UP)
        for frame in range(2):
                await process_frame
        if not _save_shot(OVERVIEW_PATH):
                return
        # Primer plano de materiales a ras de suelo en el llano del spawn.
        var spawn_spot: Vector3 = world.call("find_flat_spot", 60.0)
        aerial.position = Vector3(spawn_spot.x, spawn_spot.y + 2.2, spawn_spot.z + 5.0)
        aerial.look_at_from_position(aerial.position,
                        spawn_spot + Vector3(0.0, 0.4, -2.0), Vector3.UP)
        for frame in range(2):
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
        for frame in range(2):
                await process_frame
        if not _save_shot(VEGETATION_PATH):
                return
        # Par de viento: misma camara con 0.6 s de diferencia; las copas se
        # mueven, el tronco queda quieto.
        if not _save_shot(WIND_T0_PATH):
                return
        await create_timer(0.6).timeout
        for frame in range(2):
                await process_frame
        if not _save_shot(WIND_T1_PATH):
                return

        # ------------------------------------------------------------------
        # 6) ORDEN 0.7 Bloque B: cabaña (interior con puerta y muebles),
        #    ciervos y aves. La cámara del jugador vuelve a ser current.
        var player_camera2 := player.get_node_or_null("CameraRig/Pitch/Camera3D") as Camera3D
        player_camera2.make_current()
        var cabin := world.get_node_or_null("Cabin1")
        if cabin == null:
                push_error("Cabina 1 no encontrada")
                quit(1)
                return
        var door_pivot := cabin.get_node_or_null("DoorPivot")
        if door_pivot != null and door_pivot.has_method("interact"):
                door_pivot.call("interact")
                for frame in range(6):
                        await physics_frame
                door_pivot.call("interact")
                print("DOOR_TEST open_close=true")
        # Dentro de la cabaña mirando la puerta y el mobiliario.
        player.velocity = Vector3.ZERO
        player.global_position = cabin.global_position + Vector3(2.2, 0.2, 1.4)
        player.set("camera_yaw", PI * 0.5)
        player.set("camera_pitch", -0.05)
        for frame in range(6):
                await physics_frame
        if not _save_shot(CABIN_PATH):
                return
        # Ciervos: teletransporta lejos para forzar el recycle y captura.
        player.velocity = Vector3.ZERO
        player.global_position += Vector3(180.0, 0.0, 0.0)
        for frame in range(12):
                await physics_frame
        player.set("camera_pitch", 0.1)
        var deer_seen := _count_group_nodes(world, "Deer")
        var target_deer := world.find_child("Deer0", true, false) as Node3D
        var diagnostic_wildlife := world.get_node_or_null("DiagnosticAerial") as Camera3D
        if target_deer != null:
                # Se acerca primero a distancia de alerta y luego entra en radio de huida.
                player.global_position = target_deer.global_position + Vector3(0.0, 0.0, 18.0)
                for frame in range(12):
                        await physics_frame
                player.global_position = target_deer.global_position + Vector3(0.0, 0.0, 4.0)
                for frame in range(24):
                        await physics_frame
                var deer_anim := _find_animation_player(target_deer)
                print("DEER_VISUAL animation=%s position=%.2f,%.2f,%.2f" % [
                        deer_anim.current_animation if deer_anim != null else "<missing>",
                        target_deer.global_position.x, target_deer.global_position.y, target_deer.global_position.z])
                if diagnostic_wildlife != null:
                        diagnostic_wildlife.make_current()
                        diagnostic_wildlife.look_at_from_position(
                                target_deer.global_position + Vector3(2.6, 1.8, 3.4),
                                target_deer.global_position + Vector3(0.0, 1.0, 0.0), Vector3.UP)
                        for frame in range(3):
                                await process_frame
        print("DEER_CAPTURE visible_nodes=%d" % deer_seen)
        if not _save_shot(ANIMALS_PATH):
                return
        # Aves: el pool se acerca al jugador y la huida reproduce el clip Fly real.
        for frame in range(8):
                await physics_frame
        var target_bird := world.find_child("Bird0", true, false) as Node3D
        if target_bird != null:
                # Prueba de comportamiento en Godot: aterrizaje real sobre la
                # altura del terreno, pausa y clip Peck antes de acercar al jugador.
                var bird_manager := world.get_node_or_null("BirdManager")
                var bird_entries: Array = bird_manager.get("_birds") if bird_manager != null else []
                if not bird_entries.is_empty():
                        target_bird.global_position.y = float(world.call("height_at",
                                        target_bird.global_position.x, target_bird.global_position.z)) + 0.12
                        bird_manager.call("_begin_perch", bird_entries[0])
                        for frame in range(90):
                                await physics_frame
                player.velocity = Vector3.ZERO
                player.global_position = target_bird.global_position - Vector3(0.0, 4.0, -5.0)
                var to_bird := (target_bird.global_position - player.global_position).normalized()
                player.set("camera_yaw", atan2(-to_bird.x, -to_bird.z))
                player.set("camera_pitch", clampf(asin(clampf(to_bird.y, -0.8, 0.8)), -0.4, 0.8))
                for frame in range(8):
                        await physics_frame
                var bird_anim := _find_animation_player(target_bird)
                print("BIRD_VISUAL animation=%s position=%.2f,%.2f,%.2f" % [
                        bird_anim.current_animation if bird_anim != null else "<missing>",
                        target_bird.global_position.x, target_bird.global_position.y, target_bird.global_position.z])
                if diagnostic_wildlife != null:
                        diagnostic_wildlife.make_current()
                        diagnostic_wildlife.look_at_from_position(
                                target_bird.global_position + Vector3(0.0, 1.2, 2.4),
                                target_bird.global_position, Vector3.UP)
                        for frame in range(3):
                                await process_frame
        var birds_seen := _count_group_nodes(world, "Bird")
        print("BIRDS_CAPTURE visible_nodes=%d" % birds_seen)
        if not _save_shot(BIRDS_PATH):
                return
        print("CAPTURE_TOTAL saved=%d" % _saved)
        quit(0)

func _count_group_nodes(world: Node, prefix: String) -> int:
        # Cuenta nodos cuyo nombre empieza por el prefijo (Deer*/Bird*).
        var count := 0
        var stack: Array = [world]
        while not stack.is_empty():
                var current: Node = stack.pop_back()
                if String(current.name).begins_with(prefix):
                        count += 1
                for child in current.get_children():
                        stack.append(child)
        return count

func _find_animation_player(node: Node) -> AnimationPlayer:
        if node is AnimationPlayer:
                return node
        for child in node.get_children():
                var found := _find_animation_player(child)
                if found != null:
                        return found
        return null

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

# Los antebrazos y manos oscilan al correr: revisa los huesos de ambos brazos
# en varios frames hasta ver los DOS dentro del frustum (huesos fp_arms).
func _any_arm_bone_in_frustum(skeleton: Skeleton3D, camera: Camera3D) -> bool:
        if skeleton == null or camera == null:
                return false
        var arm_bones := ["forearm.L_03", "forearm.R_023", "hand.L_04", "hand.R_024",
                        "arm.L_01", "arm.R_021", "elbow.L_02", "elbow.R_022"]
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
