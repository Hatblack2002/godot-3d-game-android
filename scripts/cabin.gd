# ORDEN 0.7 punto 11 — cabañas ENTERABLES construidas con piezas CC0
# (KayKit Dungeon + Furniture; ninguna primitiva).
#
# - Suelo 3x2 módulos (2 m), paredes con COLISIÓN real (BoxShape por módulo),
#   vano de puerta (wall_doorway) y PUERTA funcional: hoja de madera
#   (floor_wood_small... usamos floor_wood_large recortada) sobre bisagra que
#   abre/cierra con tween y sonido (USAR la abre), y colisión que solo bloquea
#   cerrada.
# - Techo con ceiling_tile, luz interior OmniLight cálida y mobiliario real
#   (cama, silla, armario, lámpara, alfombra, barril, caja, cofre).
# - Marcadores npc_slot_1 / npc_slot_2 (vacíos, para NPCs futuros).
extends StaticBody3D

const PIECES := {
    "floor": "res://assets/building/floor_wood_large.glb",
    "wall": "res://assets/building/wall.glb",
    "corner": "res://assets/building/wall_corner.glb",
    "doorway": "res://assets/building/wall_doorway.glb",
    "window": "res://assets/building/wall_window_open.glb",
    "ceiling": "res://assets/building/ceiling_tile.glb",
    "barrel": "res://assets/building/barrel_large.glb",
    "crate": "res://assets/building/crate_large.glb",
    "chest": "res://assets/building/chest.glb",
}
const FURNITURE := {
    "bed": "res://assets/furniture/bed_single_A.glb",
    "chair": "res://assets/furniture/chair_A_wood.glb",
    "cabinet": "res://assets/furniture/cabinet_medium.glb",
    "lamp": "res://assets/furniture/lamp_standing.glb",
    "rug": "res://assets/furniture/rug_rectangle_A.glb",
}
const MODULE := 2.0      # rejilla KayKit de 2 m
const WALL_HEIGHT := 2.0
const DOOR_PIVOT_SCRIPT := preload("res://scripts/door_pivot.gd")
const DOOR_COLLISION_SCRIPT := preload("res://scripts/door_collision.gd")
var door_open := false
var _door_pivot: Node3D
var _door_body: StaticBody3D
var _door_sound: AudioStreamPlayer3D


func _ready() -> void:
        build_cabin()


func build_cabin() -> void:
        # Suelo 3x2 módulos, altura sobre el terreno la fija el mundo.
        for gz in range(2):
                for gx in range(3):
                        _piece(PIECES["floor"], Vector3(float(gx) * MODULE, 0.0, float(gz) * MODULE))
        # Techo a 2 m.
        for gz in range(2):
                for gx in range(3):
                        _piece(PIECES["ceiling"], Vector3(float(gx) * MODULE, WALL_HEIGHT, float(gz) * MODULE))
        # Paredes traseras y laterales (fila z=0: pared en cada celda del borde).
        _wall(PIECES["corner"], Vector3(0, 0, -MODULE), 0.0)
        _wall(PIECES["wall"], Vector3(MODULE, 0, -MODULE), 0.0)
        _wall(PIECES["corner"], Vector3(3 * MODULE, 0, -MODULE), -PI * 0.5)
        _wall(PIECES["wall"], Vector3(3 * MODULE, 0, 0), -PI * 0.5)
        _wall(PIECES["wall"], Vector3(3 * MODULE, 0, MODULE), -PI * 0.5)
        # Frente (z=2 módulos): esquina, ventana, PUERTA, esquina.
        _wall(PIECES["corner"], Vector3(0, 0, 2 * MODULE), PI * 0.5)
        _wall(PIECES["window"], Vector3(MODULE, 0, 2 * MODULE), PI)
        _wall(PIECES["doorway"], Vector3(2 * MODULE, 0, 2 * MODULE), PI)
        _wall(PIECES["corner"], Vector3(4 * MODULE - 1.0, 0, 3 * MODULE - 1.0), PI)
        _build_door(Vector3(2 * MODULE, 0, 2 * MODULE))
        # Mobiliario + props reales con colisión simple.
        _prop(FURNITURE["bed"], Vector3(0.9, 0.05, 0.6), 0.2)
        _prop(FURNITURE["cabinet"], Vector3(4.6, 0.05, 0.5), -0.35)
        _prop(FURNITURE["chair"], Vector3(4.0, 0.05, 1.6), 2.6)
        _prop(FURNITURE["lamp"], Vector3(4.9, 0.05, 2.6), 0.0)
        _prop(FURNITURE["rug"], Vector3(2.4, 0.03, 1.6), 0.0)
        _prop(PIECES["barrel"], Vector3(0.6, 0.05, 2.6), 0.4)
        _prop(PIECES["crate"], Vector3(5.2, 0.05, 2.6), -0.2)
        _prop(PIECES["chest"], Vector3(4.9, 0.05, 0.5), 0.1)
        # Luz interior cálida + marcadores npc_slot para NPCs futuros.
        var light := OmniLight3D.new()
        light.light_color = Color(1.0, 0.86, 0.62)
        light.light_energy = 1.4
        light.omni_range = 7.0
        light.position = Vector3(3.0, 1.8, 1.5)
        light.shadow_enabled = false
        add_child(light)
        for slot_index in range(2):
                var slot := Marker3D.new()
                slot.name = "npc_slot_%d" % (slot_index + 1)
                slot.position = Vector3(1.2 + slot_index * 3.0, 0.05, 1.8)
                slot.set_meta("role", "npc_future")
                add_child(slot)
        print("CABIN_BUILT at=%.1f,%.1f modules=3x2 door=interact npc_slots=2 light=omni" % [
                        global_position.x, global_position.z])


func _piece(scene_path: String, position: Vector3) -> MeshInstance3D:
        var packed := load(scene_path) as PackedScene
        if packed == null:
                push_error("Pieza de cabaña no encontrada: " + scene_path)
                return null
        var node := packed.instantiate() as Node3D
        node.position = position
        add_child(node)
        var mesh := _first_mesh(node)
        return mesh


func _wall(scene_path: String, position: Vector3, yaw: float) -> void:
        var node := Node3D.new()
        node.position = position
        node.rotation.y = yaw
        add_child(node)
        var packed := load(scene_path) as PackedScene
        if packed == null:
                return
        var visual := packed.instantiate() as Node3D
        node.add_child(visual)
        # Colisión del módulo de pared (la pieza cubre su celda de 2x2x2).
        var body := StaticBody3D.new()
        body.collision_layer = 1
        var shape := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3(MODULE, WALL_HEIGHT, 0.35)
        shape.shape = box
        body.add_child(shape)
        node.add_child(body)


func _build_door(doorway_position: Vector3) -> void:
        # Hoja de la puerta: pieza de suelo de madera (madera real, no primitiva)
        # montada sobre bisagra en el borde del vano. La colisión vive en la
        # hoja y SOLO bloquea cuando la puerta está cerrada.
        _door_pivot = Node3D.new()
        _door_pivot.set_script(DOOR_PIVOT_SCRIPT)
        _door_pivot.set("cabin", self)
        _door_pivot.name = "DoorPivot"
        _door_pivot.position = doorway_position + Vector3(-1.0, 0, 0)
        add_child(_door_pivot)
        var packed := load(PIECES["floor"]) as PackedScene
        var leaf := packed.instantiate() as Node3D
        leaf.scale = Vector3(0.45, 0.5, 1.0)
        leaf.position = Vector3(0.45, 0.0, 0.0)
        leaf.rotation.y = PI * 0.5
        _door_pivot.add_child(leaf)
        _door_body = StaticBody3D.new()
        _door_body.set_script(DOOR_COLLISION_SCRIPT)
        _door_body.set("cabin", self)
        _door_body.name = "DoorCollision"
        _door_body.collision_layer = 1
        var shape := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3(0.2, WALL_HEIGHT, 1.0)
        shape.shape = box
        shape.position = Vector3(0.45, WALL_HEIGHT * 0.5, 0)
        _door_body.add_child(shape)
        _door_pivot.add_child(_door_body)
        # Etiqueta interactuable en pivote y colisionador (el botón USAR la abre/cierra).
        _door_pivot.add_to_group("interactable")
        _door_pivot.set_meta("interact", "door")
        _door_body.add_to_group("interactable")
        _door_body.set_meta("interact", "door")
        _door_sound = AudioStreamPlayer3D.new()
        _door_sound.bus = "SFX"
        _door_sound.stream = load("res://assets/audio_ambient/jump.ogg")
        _door_sound.volume_db = -14.0
        add_child(_door_sound)
        print("DOOR_SETUP hinge=%.1f,%.1f interactive=true" % [
                        doorway_position.x, doorway_position.z])


func interact() -> void:
        # Llamado por player.try_interact() (botón USAR).
        door_open = not door_open
        var tween := create_tween()
        tween.tween_property(_door_pivot, "rotation:y",
                        PI * 0.62 if door_open else 0.0, 0.45) \
                .set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        _door_body.collision_layer = 4 if door_open else 1
        if _door_sound != null:
                _door_sound.play()
        print("DOOR_%s open=%s" % ["OPEN" if door_open else "CLOSE", "true" if door_open else "false"])


func _prop(scene_path: String, position: Vector3, yaw: float) -> void:
        var packed := load(scene_path) as PackedScene
        if packed == null:
                return
        var node := Node3D.new()
        node.position = position
        node.rotation.y = yaw
        add_child(node)
        var visual := packed.instantiate() as Node3D
        node.add_child(visual)
        var body := StaticBody3D.new()
        body.collision_layer = 1
        var shape := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3(0.7, 1.2, 0.7)
        shape.shape = box
        shape.position = Vector3(0, 0.6, 0)
        body.add_child(shape)
        node.add_child(body)


func _first_mesh(node: Node) -> MeshInstance3D:
        if node is MeshInstance3D:
                return node
        for child in node.get_children():
                var found := _first_mesh(child)
                if found != null:
                        return found
        return null
