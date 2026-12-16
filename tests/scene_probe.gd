extends SceneTree
# Sonda headless de la escena principal (orden tecnica COMPLETA, punto 2/4/5):
# instancia Main.tscn y comprueba:
# - Player (CharacterBody3D) con su camara PRIMERA PERSONA como UNICA current.
# - La camara aerea diagnostica NO es current al iniciar.
# - ArmsViewmodel (nodo de brazos/viewmodel) con mallas del GLB.
# - AudioStreamPlayer de pasos (Walk/Run) con stream asignado.
# - AnimationPlayer con clips idle/walk/run del GLB.
# - HUD (DebugScreen) y memoria REAL (OS.get_static_memory_usage en su fuente).
# - Joystick tactil, boton de salto y colision HeightMapShape3D del terreno.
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
    await process_frame
    await process_frame
    var player := _find_node(world, func(n: Node) -> bool: return n is CharacterBody3D)
    var cameras := _count_nodes(world, func(n: Node) -> bool: return n is Camera3D)
    var joystick := _find_node(world, func(n: Node) -> bool: return n.name == "VirtualJoystick")
    var jump_button := _find_node(world, func(n: Node) -> bool: return n.name == "JumpButton")
    var touch_controls := _find_node(world, func(n: Node) -> bool: return n.name == "TouchControls")
    var anim_player := _find_node(world, func(n: Node) -> bool: return n is AnimationPlayer)
    var heightmap := _find_node(world, func(n: Node) -> bool: return n is CollisionShape3D and (n as CollisionShape3D).shape is HeightMapShape3D)
    var glb_visual := _find_in_player_mesh(world)
    var hud := world.get_node_or_null("HUD/DebugScreen")

    # Orden tecnica COMPLETA punto 2: la UNICA camara current es la primera
    # persona del jugador (altura de ojos 1.65 m); la aerea diagnostica nunca.
    var active := root.get_camera_3d()
    var player_camera: Camera3D = null
    if player != null:
        player_camera = player.get_node_or_null("CameraRig/Pitch/Camera3D") as Camera3D
    var fp_camera := active != null and active == player_camera
    var aerial := world.get_node_or_null("DiagnosticAerial") as Camera3D
    var aerial_not_current := aerial == null or not aerial.current
    var arms_viewmodel := false
    var arms_mesh := false
    var vm_viewmodel := false
    if player != null:
        var vm := player.get_node_or_null("ArmsViewmodel")
        arms_viewmodel = vm != null
        if vm != null:
            arms_mesh = _find_node(vm, func(n: Node) -> bool:
                return n is MeshInstance3D and (n as MeshInstance3D).mesh != null) != null
        # Orden tecnica COMPLETA punto 2-3: viewmodel de brazos dentro del
        # frustum de la camara (instancia del GLB bajo CameraRig/Pitch).
        vm_viewmodel = player.get_node_or_null("CameraRig/Pitch/ViewModel") != null

    # Orden tecnica COMPLETA punto 4: AudioStreamPlayer de pasos con stream.
    var walk_audio := false
    var run_audio := false
    if player != null:
        var walk_player := player.get_node_or_null("WalkStepPlayer") as AudioStreamPlayer
        var run_player := player.get_node_or_null("RunStepPlayer") as AudioStreamPlayer
        walk_audio = walk_player != null and walk_player.stream != null
        run_audio = run_player != null and run_player.stream != null

    # Orden tecnica COMPLETA punto 5: HUD con memoria REAL (no MEM: 0.0 MB).
    var mem_real := false
    var hud_source := ""
    if FileAccess.file_exists("res://scripts/debug_screen.gd"):
        hud_source = FileAccess.get_file_as_string("res://scripts/debug_screen.gd")
    mem_real = hud_source.contains("OS.get_static_memory_usage()") \
            and not hud_source.contains("MEMORY_STATIC")

    var anims := 0
    if anim_player != null:
        anims = (anim_player as AnimationPlayer).get_animation_list().size()
    var anim_names: PackedStringArray = []
    if anim_player != null:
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
            and arms_viewmodel and arms_mesh and vm_viewmodel \
            and walk_audio and run_audio \
            and joystick != null and jump_button != null and touch_controls != null \
            and hud != null and mem_real \
            and anim_player != null and anims >= 3 and heightmap != null \
            and has_idle and has_walk and has_run
    print("SCENE_PROBE player=%s cameras=%d fp_camera=%s aerial_not_current=%s arms_viewmodel=%s arms_mesh=%s vm_viewmodel=%s walk_audio=%s run_audio=%s hud=%s mem_real=%s joystick=%s jump=%s touch_controls=%s animplayer=%s anims=%d heightmap=%s character_mesh=%s idle=%s walk=%s run=%s ok=%s" % [
        "true" if player != null else "false", cameras,
        "true" if fp_camera else "false",
        "true" if aerial_not_current else "false",
        "true" if arms_viewmodel else "false",
        "true" if arms_mesh else "false",
        "true" if vm_viewmodel else "false",
        "true" if walk_audio else "false",
        "true" if run_audio else "false",
        "true" if hud != null else "false",
        "true" if mem_real else "false",
        "true" if joystick != null else "false",
        "true" if jump_button != null else "false",
        "true" if touch_controls != null else "false",
        "true" if anim_player != null else "false", anims,
        "true" if heightmap != null else "false",
        "true" if glb_visual != null else "false",
        "true" if has_idle else "false",
        "true" if has_walk else "false",
        "true" if has_run else "false",
        "true" if ok else "false"])
    quit(0 if ok else 2)

func _find_node(node: Node, predicate: Callable) -> Node:
    if predicate.call(node):
        return node
    for child in node.get_children():
        var found := _find_node(child, predicate)
        if found != null:
            return found
    return null


func _find_in_player_mesh(world: Node) -> Node:
    var player := world.get_node_or_null("Player")
    if player == null:
        return null
    return _find_node(player, func(n: Node) -> bool:
        return n is MeshInstance3D and (n as MeshInstance3D).mesh != null)

func _count_nodes(node: Node, predicate: Callable) -> int:
    var total := 1 if predicate.call(node) else 0
    for child in node.get_children():
        total += _count_nodes(child, predicate)
    return total
