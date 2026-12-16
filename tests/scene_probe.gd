extends SceneTree
# Sonda headless de la escena principal (orden tecnica 0.4 + COMPLETA):
# instancia Main.tscn y comprueba:
# - Player (CharacterBody3D) con su camara PRIMERA PERSONA como UNICA current.
# - La camara aerea diagnostica NO es current al iniciar.
# - ViewModel de SOLO BRAZOS: Knight_ArmLeft/Knight_ArmRight visibles; cuerpo,
#   cabeza, casco, piernas y capa ocultos (orden 0.4 punto 5).
# - Materiales de los brazos con fov_override (50-65) y z_clip_scale activos,
#   y con no_depth_test DESACTIVADO.
# - AudioStreamPlayer de pasos (Walk/Run) y de nado (Swim) con stream.
# - AnimationPlayer con clips idle/walk/run del GLB.
# - HUD (DebugScreen) con memoria REAL; joystick y boton de salto.
# - Mundo orden 0.4: HeightMapShape3D, océano con shader, 4 muros invisibles,
#   suelo mundial anti-caida, GrassField construido y CollisionManager con
#   registro de props (arboles/rocas) para colisiones de proximidad.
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
    var joystick := _find_node(world, func(n: Node) -> bool: return n.name == "VirtualJoystick")
    var jump_button := _find_node(world, func(n: Node) -> bool: return n.name == "JumpButton")
    var touch_controls := _find_node(world, func(n: Node) -> bool: return n.name == "TouchControls")
    var anim_player := _find_node(world, func(n: Node) -> bool: return n is AnimationPlayer)
    var heightmap := _find_node(world, func(n: Node) -> bool: return n is CollisionShape3D and (n as CollisionShape3D).shape is HeightMapShape3D)
    var hud := world.get_node_or_null("HUD/DebugScreen")

    var active := root.get_camera_3d()
    var player_camera: Camera3D = null
    if player != null:
        player_camera = player.get_node_or_null("CameraRig/Pitch/Camera3D") as Camera3D
    var fp_camera := active != null and active == player_camera
    var aerial := world.get_node_or_null("DiagnosticAerial") as Camera3D
    var aerial_not_current := aerial == null or not aerial.current

    # ViewModel de SOLO brazos (orden 0.4 punto 5) con materiales de viewmodel.
    var arms_viewmodel := false
    var arms_mesh := false
    var arms_only_visible := false
    var vm_fov_override := false
    var vm_z_clip := false
    var no_depth_test_off := false
    var swim_audio := false
    if player != null:
        var vm := player.get_node_or_null("CameraRig/Pitch/ViewModel")
        arms_viewmodel = vm != null
        if vm != null:
            var visible_meshes: Array[MeshInstance3D] = []
            var visible_names: Array[String] = []
            var hidden_body_part := false
            for mesh in _collect_meshes(vm):
                var mesh_name := String(mesh.name)
                if mesh.visible:
                    visible_meshes.append(mesh)
                    visible_names.append(mesh_name)
                for part in ["Knight_Head", "Knight_Helmet", "Knight_Cape",
                        "Knight_Body", "Knight_LegLeft", "Knight_LegRight"]:
                    if mesh_name.begins_with(part) and mesh.visible:
                        hidden_body_part = true
            var has_left := false
            var has_right := false
            for mesh_name in visible_names:
                if mesh_name.begins_with("Knight_ArmLeft"):
                    has_left = true
                if mesh_name.begins_with("Knight_ArmRight"):
                    has_right = true
            arms_mesh = visible_meshes.size() > 0
            arms_only_visible = has_left and has_right and not hidden_body_part
            # Materiales de viewmodel: fov_override + z_clip_scale + sin
            # no_depth_test (orden 0.4 punto 5).
            var checked := 0
            for mesh in visible_meshes:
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
        var swim_player := player.get_node_or_null("SwimPlayer") as AudioStreamPlayer
        swim_audio = swim_player != null and swim_player.stream != null

    # Mundo orden 0.4: océano, muros, pasto y colisiones de proximidad.
    var ocean := world.get_node_or_null("Ocean") != null
    var border_walls := 0
    var world_floor := false
    var border_parent := world.get_node_or_null("BorderWalls")
    if border_parent != null:
        for child in border_parent.get_children():
            # Por tipo: Godot renombra hermanos duplicados (InvisibleWall,
            # @StaticBody3D@2...) asi que NO se filtra por nombre.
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

    # Orden tecnica COMPLETA punto 4: AudioStreamPlayer de pasos con stream.
    var walk_audio := false
    var run_audio := false
    if player != null:
        var walk_player := player.get_node_or_null("WalkStepPlayer") as AudioStreamPlayer
        var run_player := player.get_node_or_null("RunStepPlayer") as AudioStreamPlayer
        walk_audio = walk_player != null and walk_player.stream != null
        run_audio = run_player != null and run_player.stream != null

    var mem_real := false
    if FileAccess.file_exists("res://scripts/debug_screen.gd"):
        var hud_source := FileAccess.get_file_as_string("res://scripts/debug_screen.gd")
        mem_real = hud_source.contains("OS.get_static_memory_usage()") \
                and not hud_source.contains("MEMORY_STATIC")

    var anims := 0
    var anim_names: PackedStringArray = []
    if anim_player != null:
        anims = (anim_player as AnimationPlayer).get_animation_list().size()
        anim_names = (anim_player as AnimationPlayer).get_animation_list()
    var has_idle := false
    var has_walk := false
    var has_run := false
    for anim_name in anim_names:
        var lower := String(anim_name).to_lower()
        if lower.begins_with("idle"):
            has_idle = true
        elif lower.begins_with("walk"):
            has_walk = true
        elif lower.begins_with("run") or lower.begins_with("jog"):
            has_run = true

    var ok := player != null and fp_camera and aerial_not_current \
            and arms_viewmodel and arms_mesh and arms_only_visible \
            and vm_fov_override and vm_z_clip and no_depth_test_off \
            and walk_audio and run_audio and swim_audio \
            and joystick != null and jump_button != null and touch_controls != null \
            and hud != null and mem_real \
            and anim_player != null and anims >= 3 and heightmap != null \
            and has_idle and has_walk and has_run \
            and ocean and border_walls == 4 and world_floor \
            and grass_field != null and grass_built \
            and collision_manager and props_registered > 0
    print("SCENE_PROBE player=%s cameras=%d fp_camera=%s aerial_not_current=%s arms_viewmodel=%s arms_mesh=%s arms_only_visible=%s vm_fov_override=%s vm_z_clip=%s no_depth_test_off=%s walk_audio=%s run_audio=%s swim_audio=%s hud=%s mem_real=%s joystick=%s jump=%s touch_controls=%s animplayer=%s anims=%d heightmap=%s idle=%s walk=%s run=%s ocean=%s border_walls=%d world_floor=%s grass_field=%s grass_built=%s collision_manager=%s props=%d ok=%s" % [
        "true" if player != null else "false", cameras,
        "true" if fp_camera else "false",
        "true" if aerial_not_current else "false",
        "true" if arms_viewmodel else "false",
        "true" if arms_mesh else "false",
        "true" if arms_only_visible else "false",
        "true" if vm_fov_override else "false",
        "true" if vm_z_clip else "false",
        "true" if no_depth_test_off else "false",
        "true" if walk_audio else "false",
        "true" if run_audio else "false",
        "true" if swim_audio else "false",
        "true" if hud != null else "false",
        "true" if mem_real else "false",
        "true" if joystick != null else "false",
        "true" if jump_button != null else "false",
        "true" if touch_controls != null else "false",
        "true" if anim_player != null else "false", anims,
        "true" if heightmap != null else "false",
        "true" if has_idle else "false",
        "true" if has_walk else "false",
        "true" if has_run else "false",
        "true" if ocean else "false", border_walls,
        "true" if world_floor else "false",
        "true" if grass_field != null else "false",
        "true" if grass_built else "false",
        "true" if collision_manager else "false", props_registered,
        "true" if ok else "false"])
    quit(0 if ok else 2)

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
