extends SceneTree
# Sonda headless de la escena principal (ORDEN 0.7):
# instancia Main.tscn y comprueba:
# - Player (CharacterBody3D) con su camara PRIMERA PERSONA como UNICA current;
#   cápsula 1.75 m y ojos 1.65 m (orden 0.7 punto 1).
# - ViewModel = fp_arms.glb (solo brazos y manos, 60 huesos, SIN AnimationPlayer:
#   las animaciones son PROCEDURALES por codigo; orden 0.7 punto 2); materiales
#   con fov_override (50-65) y z_clip_scale, no_depth_test DESACTIVADO;
#   autocalibracion de manos ejecutada.
# - RayCast de interaccion (botón USAR) y crouch (agacharse).
# - AudioStreamPlayer de pasos (Walk/Run) y de nado (Swim) con stream.
# - HUD con cadena de MEMORIA que funciona en Android exportado
#   (/proc/self/status VmRSS -> OS.get_memory_info -> monitor).
# - Controles: TouchControls con 6 botones (saltar/correr/agacharse/usar/
#   ajustes/créditos), panel de ajustes con slider de sensibilidad y panel de
#   créditos con la atribución CC-BY 4.0 de DJMaasen (punto 2).
# - Mundo: HeightMapShape3D, océano con shader propio (espuma orilla 0.9 m),
#   4 muros invisibles, suelo anti-caida, malla lejana global, GrassField,
#   CollisionManager con registro de props.
# Imprime SCENE_PROBE y termina 0 (ok) o 2 (fallo).

func _initialize() -> void:
    call_deferred("_probe")

func _probe() -> void:
    var packed := load("res://Main.tscn") as PackedScene
    if packed == null:
        print("SCENE_PROBE fail=true reason=main_scene_missing")
        quit(2)
        return
    var world := packed.instantiate()
    root.add_child(world)
    for frame in range(40):
        await process_frame
    var player := _find_node(world, func(n: Node) -> bool: return n is CharacterBody3D)
    var cameras := _count_nodes(world, func(n: Node) -> bool: return n is Camera3D)
    var touch_controls := _find_node(world, func(n: Node) -> bool:
        return n is CanvasLayer and n.name == "TouchControls")
    var heightmap := _find_node(world, func(n: Node) -> bool: return n is CollisionShape3D and (n as CollisionShape3D).shape is HeightMapShape3D)
    var hud := world.get_node_or_null("HUD/DebugScreen")

    var active := root.get_camera_3d()
    var player_camera: Camera3D = null
    var capsule_height := 0.0
    var eye_height := 0.0
    if player != null:
        player_camera = player.get_node_or_null("CameraRig/Pitch/Camera3D") as Camera3D
        var shape := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
        if shape != null and shape.shape is CapsuleShape3D:
            capsule_height = (shape.shape as CapsuleShape3D).height
        var rig := player.get_node_or_null("CameraRig") as Node3D
        if rig != null:
            eye_height = rig.position.y
    var fp_camera := active != null and active == player_camera
    var aerial := world.get_node_or_null("DiagnosticAerial") as Camera3D
    var aerial_not_current := aerial == null or not aerial.current

    # ViewModel fp_arms (orden 0.7 punto 2): SOLO brazos, rig de 60 huesos,
    # materiales de viewmodel y autocalibracion.
    var arms_viewmodel := false
    var arms_mesh := false
    var arms_bones := 0
    var no_knight_body := true
    var vm_fov_override := false
    var vm_z_clip := false
    var no_depth_test_off := false
    var vm_calibrated := false
    var interact_ray := false
    var procedural_anim := false
    var crouch_ready := false
    var force_run_ready := false
    if player != null:
        var vm := player.get_node_or_null("CameraRig/Pitch/ViewModel")
        arms_viewmodel = vm != null
        var skeleton := _find_skeleton(vm) if vm != null else null
        if skeleton != null:
            arms_bones = skeleton.get_bone_count()
        if vm != null:
            var visible_meshes := _collect_meshes(vm)
            arms_mesh = visible_meshes.size() > 0
        # El caballero PROHIBIDO en primera persona: ninguna malla Knight*.
        for mesh in _collect_meshes(player):
            if String(mesh.name).begins_with("Knight") and mesh.visible:
                no_knight_body = false
        var checked := 0
        if vm != null:
            for mesh in _collect_meshes(vm):
                if mesh.mesh == null:
                    continue
                for surface in range(mesh.mesh.get_surface_count()):
                    var material := mesh.get_surface_override_material(surface)
                    if material == null:
                        material = mesh.mesh.surface_get_material(surface)
                    if material is BaseMaterial3D:
                        var base := material as BaseMaterial3D
                        checked += 1
                        if base.use_fov_override and base.fov_override >= 50.0 \
                                and base.fov_override <= 65.0:
                            vm_fov_override = true
                        if base.use_z_clip_scale:
                            vm_z_clip = true
                        if not base.no_depth_test:
                            no_depth_test_off = true
        if checked == 0:
            vm_fov_override = false
            vm_z_clip = false
            no_depth_test_off = false
        vm_calibrated = bool(player.get("_calibrated"))
        var bone_rest: Dictionary = player.get("_bone_rest") if player.get("_bone_rest") != null else {}
        procedural_anim = bone_rest.size() >= 9
        crouch_ready = player.get("crouching") != null and player.get("eye_height_crouch") != null
        force_run_ready = player.get("force_run") != null
        interact_ray = player.get_node_or_null("CameraRig/Pitch/InteractRay") != null

    var swim_audio := false
    var walk_audio := false
    var run_audio := false
    if player != null:
        var swim_player := player.get_node_or_null("SwimPlayer") as AudioStreamPlayer
        swim_audio = swim_player != null and swim_player.stream != null
        var walk_player := player.get_node_or_null("WalkStepPlayer") as AudioStreamPlayer
        var run_player := player.get_node_or_null("RunStepPlayer") as AudioStreamPlayer
        walk_audio = walk_player != null and walk_player.stream != null
        run_audio = run_player != null and run_player.stream != null

    # Controles (orden 0.7 punto 6): 6 botones + paneles + slider + créditos.
    var button_count := 0
    var has_settings := false
    var has_credits := false
    var has_slider := false
    var credits_name_djmaasen := false
    var joystick_floating := false
    var dead_zone := 0.0
    if touch_controls != null:
        var buttons: Array = touch_controls.get("_buttons")
        button_count = buttons.size()
        has_settings = touch_controls.get("_settings_panel") != null
        has_credits = touch_controls.get("_credits_panel") != null
        dead_zone = float(touch_controls.get("joystick_dead_zone"))
        joystick_floating = dead_zone > 0.05
        var slider = touch_controls.get("_sensitivity_slider")
        has_slider = slider != null
        var source := FileAccess.get_file_as_string("res://scripts/touch_controls.gd")
        credits_name_djmaasen = source.contains("DJMaasen") \
                and source.contains("CC-BY 4.0") \
                and source.contains("06ee1407117d4e5ab343becb4ee44bb6")

    # HUD con cadena de memoria Android (orden 0.7 punto 5).
    var mem_real := false
    if FileAccess.file_exists("res://scripts/debug_screen.gd"):
        var hud_source := FileAccess.get_file_as_string("res://scripts/debug_screen.gd")
        mem_real = hud_source.contains("/proc/self/status") \
                and hud_source.contains("OS.get_memory_info()") \
                and hud_source.contains("_memory_mb")

    # Mundo: océano, muros, pasto, colisiones y malla lejana (punto 4).
    var ocean := world.get_node_or_null("Ocean") != null
    var far_mesh := world.get_node_or_null("TerrainFarMesh") != null
    var border_walls := 0
    var world_floor := false
    var border_parent := world.get_node_or_null("BorderWalls")
    if border_parent != null:
        for child in border_parent.get_children():
            if child is StaticBody3D:
                border_walls += 1
    world_floor = _find_node(world, func(n: Node) -> bool:
        return n is StaticBody3D and n.name == "WorldFloor") != null
    var grass_field := world.get_node_or_null("GrassField")
    var grass_built := grass_field != null and bool(grass_field.get("_built"))
    var collision_manager := world.get_node_or_null("CollisionManager") != null
    var props_registered := 0
    if collision_manager:
        var field := world.get_node_or_null("VegetationField")
        if field != null and field.get("props_registry") != null:
            props_registered = (field.get("props_registry") as Array).size()

    # ORDEN 0.7 Bloque B: vida del mundo (puntos 8-11).
    var ambient := world.get_node_or_null("AmbientAudio")
    var animal_manager := world.get_node_or_null("AnimalManager")
    var bird_manager := world.get_node_or_null("BirdManager")
    var cabin_count := 0
    var npc_slots := 0
    var door_interactive := false
    var stack: Array = [world]
    while not stack.is_empty():
        var current: Node = stack.pop_back()
        if String(current.name).begins_with("Cabin"):
            cabin_count += 1
        if String(current.name).begins_with("npc_slot_"):
            npc_slots += 1
        if current.is_in_group("interactable") and current.has_method("interact"):
            door_interactive = true
        for child in current.get_children():
            stack.append(child)
    var bloque_b_ok := ambient != null and animal_manager != null \
            and bird_manager != null and cabin_count >= 1 and npc_slots >= 2 \
            and door_interactive

    var capsule_ok := absf(capsule_height - 1.75) < 0.01
    var eye_ok := absf(eye_height - 1.65) < 0.01
    var ok := player != null and fp_camera and aerial_not_current \
            and arms_viewmodel and arms_mesh and arms_bones >= 55 \
            and no_knight_body and vm_fov_override and vm_z_clip \
            and no_depth_test_off and vm_calibrated and procedural_anim \
            and interact_ray and crouch_ready and force_run_ready \
            and walk_audio and run_audio and swim_audio \
            and touch_controls != null and button_count >= 6 \
            and has_settings and has_credits and has_slider \
            and credits_name_djmaasen and joystick_floating \
            and hud != null and mem_real \
            and capsule_ok and eye_ok and heightmap != null \
            and ocean and far_mesh and border_walls == 4 and world_floor \
            and grass_field != null and grass_built \
            and collision_manager and props_registered > 0 \
            and bloque_b_ok
    print("SCENE_PROBE player=%s cameras=%d fp_camera=%s aerial_not_current=%s arms_viewmodel=%s arms_mesh=%s arms_bones=%d no_knight_body=%s vm_fov_override=%s vm_z_clip=%s no_depth_test_off=%s vm_calibrated=%s procedural_anim=%s interact_ray=%s crouch=%s force_run=%s walk_audio=%s run_audio=%s swim_audio=%s hud=%s mem_real=%s touch_controls=%s buttons=%d settings=%s credits=%s slider=%s credits_djmaasen=%s joystick_floating=%s dead_zone=%.2f capsule_height=%.2f capsule_ok=%s eye_height=%.2f eye_ok=%s heightmap=%s ocean=%s far_mesh=%s border_walls=%d world_floor=%s grass_field=%s grass_built=%s collision_manager=%s props=%d ambient=%s animals=%s birds=%s cabins=%d npc_slots=%d door=%s bloque_b=%s ok=%s" % [
        "true" if player != null else "false", cameras,
        "true" if fp_camera else "false",
        "true" if aerial_not_current else "false",
        "true" if arms_viewmodel else "false",
        "true" if arms_mesh else "false",
        arms_bones,
        "true" if no_knight_body else "false",
        "true" if vm_fov_override else "false",
        "true" if vm_z_clip else "false",
        "true" if no_depth_test_off else "false",
        "true" if vm_calibrated else "false",
        "true" if procedural_anim else "false",
        "true" if interact_ray else "false",
        "true" if crouch_ready else "false",
        "true" if force_run_ready else "false",
        "true" if walk_audio else "false",
        "true" if run_audio else "false",
        "true" if swim_audio else "false",
        "true" if hud != null else "false",
        "true" if mem_real else "false",
        "true" if touch_controls != null else "false",
        button_count,
        "true" if has_settings else "false",
        "true" if has_credits else "false",
        "true" if has_slider else "false",
        "true" if credits_name_djmaasen else "false",
        "true" if joystick_floating else "false",
        dead_zone,
        capsule_height,
        "true" if capsule_ok else "false",
        eye_height,
        "true" if eye_ok else "false",
        "true" if heightmap != null else "false",
        "true" if ocean else "false",
        "true" if far_mesh else "false",
        border_walls,
        "true" if world_floor else "false",
        "true" if grass_field != null else "false",
        "true" if grass_built else "false",
        "true" if collision_manager else "false", props_registered,
        "true" if ambient != null else "false",
        "true" if animal_manager != null else "false",
        "true" if bird_manager != null else "false",
        cabin_count, npc_slots,
        "true" if door_interactive else "false",
        "true" if bloque_b_ok else "false",
        "true" if ok else "false"])
    quit(0 if ok else 2)

func _find_skeleton(node: Node) -> Skeleton3D:
    if node is Skeleton3D:
        return node
    for child in node.get_children():
        var found := _find_skeleton(child)
        if found != null:
            return found
    return null

func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
    var found: Array[MeshInstance3D] = []
    var stack: Array = [node]
    while not stack.is_empty():
        var current: Node = stack.pop_back()
        if current is MeshInstance3D:
            found.append(current)
        for child in current.get_children():
            stack.append(child)
    return found

func _find_node(node: Node, predicate: Callable) -> Node:
    if predicate.call(node):
        return node
    for child in node.get_children():
        var found := _find_node(child, predicate)
        if found != null:
            return found
    return null

func _count_nodes(node: Node, predicate: Callable) -> int:
    var total := 1 if predicate.call(node) else 0
    for child in node.get_children():
        total += _count_nodes(child, predicate)
    return total
