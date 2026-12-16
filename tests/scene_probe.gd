extends SceneTree
# Sonda headless de la escena principal (orden técnica, punto 3, aceptación):
# instancia Main.tscn y comprueba que existen el Player (CharacterBody3D),
# cámaras (mundo + tercera persona del jugador), joystick táctil, botón de
# salto, AnimationPlayer con al menos una animación y la colisión
# HeightMapShape3D del terreno. Imprime SCENE_PROBE y termina 0 (ok) o 2 (fallo).
const REQUIRED_CAMERAS := 2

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
    var anims := 0
    if anim_player != null:
        anims = (anim_player as AnimationPlayer).get_animation_list().size()
    var heightmap := _find_node(world, func(n: Node) -> bool: return n is CollisionShape3D and (n as CollisionShape3D).shape is HeightMapShape3D)
    var glb_visual := _find_node(world, func(n: Node) -> bool: return n is MeshInstance3D and String(n.name).find("Cesium") >= 0)
    var ok := player != null and cameras >= REQUIRED_CAMERAS and joystick != null \
            and jump_button != null and touch_controls != null \
            and anim_player != null and anims >= 1 and heightmap != null
    print("SCENE_PROBE player=%s cameras=%d joystick=%s jump=%s touch_controls=%s animplayer=%s anims=%d heightmap=%s character_mesh=%s ok=%s" % [
        "true" if player != null else "false", cameras,
        "true" if joystick != null else "false",
        "true" if jump_button != null else "false",
        "true" if touch_controls != null else "false",
        "true" if anim_player != null else "false", anims,
        "true" if heightmap != null else "false",
        "true" if glb_visual != null else "false",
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

func _count_nodes(node: Node, predicate: Callable) -> int:
    var total := 1 if predicate.call(node) else 0
    for child in node.get_children():
        total += _count_nodes(child, predicate)
    return total
