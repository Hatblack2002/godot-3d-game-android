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
const MODULE := 3.0       # piezas KayKit 4 m a escala 0.75 -> celda de 3 m
const WALL_HEIGHT := 3.0
const PIECE_SCALE := 0.75
const DOOR_PIVOT_SCRIPT := preload("res://scripts/door_pivot.gd")
const DOOR_COLLISION_SCRIPT := preload("res://scripts/door_collision.gd")
var door_open := false
var _door_pivot: Node3D
var _door_body: StaticBody3D
var _door_sound: AudioStreamPlayer3D


func _ready() -> void:
        build_cabin()


func build_cabin() -> void:
        # Suelo 2x2 módulos (6 x 6 m) y techo a 3 m sobre el suelo.
        for gz in range(2):
                for gx in range(2):
                        var cx := (float(gx) + 0.5) * MODULE
                        var cz := (float(gz) + 0.5) * MODULE
                        _piece(PIECES["floor"], Vector3(cx, 0.0, cz), PIECE_SCALE)
                        _piece(PIECES["ceiling"], Vector3(cx, WALL_HEIGHT, cz), PIECE_SCALE)

        # 4 paredes cerradas perimetrales (escala 0.75 -> 3 m ancho x 3 m alto).
        # Norte (z = 0): pared sólida + ventana.
        _wall(PIECES["wall"], Vector3(1.5, 0.0, 0.0), 0.0, PIECE_SCALE)
        _wall(PIECES["window"], Vector3(4.5, 0.0, 0.0), 0.0, PIECE_SCALE)
        # Sur (z = 6): ventana + vano de puerta.
        _wall(PIECES["window"], Vector3(1.5, 0.0, 6.0), PI, PIECE_SCALE)
        var doorway := _wall_doorway(Vector3(4.5, 0.0, 6.0), PI)
        # Oeste (x = 0) y Este (x = 6): ligero ajuste 0.748 / -0.002 evita z-fight en esquinas.
        _wall(PIECES["window"], Vector3(0.0, -0.002, 1.5), PI * 0.5, PIECE_SCALE * 0.996)
        _wall(PIECES["wall"], Vector3(0.0, -0.002, 4.5), PI * 0.5, PIECE_SCALE * 0.996)
        _wall(PIECES["wall"], Vector3(6.0, -0.002, 1.5), -PI * 0.5, PIECE_SCALE * 0.996)
        _wall(PIECES["window"], Vector3(6.0, -0.002, 4.5), -PI * 0.5, PIECE_SCALE * 0.996)

        _build_door(doorway, Vector3(4.5, 0.0, 6.0))

        # Mobiliario + props reales escalados al espacio interior (6 x 6 m).
        _prop(FURNITURE["rug"], Vector3(2.8, 0.035, 2.9), 0.0, 0.78, false)
        _prop(FURNITURE["cabinet"], Vector3(1.05, 0.04, 0.80), 0.0, 0.75, true)
        _prop(PIECES["chest"], Vector3(2.95, 0.04, 0.80), 0.0, 0.60, true)
        _prop(FURNITURE["bed"], Vector3(4.65, 0.04, 1.65), 0.0, 0.75, true)
        _prop(FURNITURE["chair"], Vector3(1.05, 0.04, 2.25), 1.25, 0.78, true)
        _prop(FURNITURE["lamp"], Vector3(0.85, 0.04, 3.60), 0.0, 0.78, true)
        _prop(PIECES["barrel"], Vector3(0.90, 0.04, 4.85), 0.35, 0.55, true)
        _prop(PIECES["crate"], Vector3(5.00, 0.04, 4.00), -0.25, 0.62, true)

        # Luz interior cálida + marcadores npc_slot para NPCs futuros.
        var light := OmniLight3D.new()
        light.light_color = Color(1.0, 0.86, 0.62)
        light.light_energy = 1.6
        light.omni_range = 8.0
        light.position = Vector3(3.0, 2.35, 3.0)
        light.shadow_enabled = false
        add_child(light)
        for slot_index in range(2):
                var slot := Marker3D.new()
                slot.name = "npc_slot_%d" % (slot_index + 1)
                slot.position = Vector3(1.6 + slot_index * 2.6, 0.05, 2.8)
                slot.set_meta("role", "npc_future")
                add_child(slot)
        print("CABIN_BUILT at=%.1f,%.1f modules=2x2 size=6x6x3m door=interact npc_slots=2 light=omni" % [
                        global_position.x, global_position.z])


func _piece(scene_path: String, position: Vector3, scale_factor: float) -> MeshInstance3D:
        var packed := load(scene_path) as PackedScene
        if packed == null:
                push_error("Pieza de cabaña no encontrada: " + scene_path)
                return null
        var node := packed.instantiate() as Node3D
        node.position = position
        node.scale = Vector3.ONE * scale_factor
        add_child(node)
        return _first_mesh(node)


func _wall(scene_path: String, position: Vector3, yaw: float, scale_factor: float) -> void:
        var node := Node3D.new()
        node.position = position
        node.rotation.y = yaw
        add_child(node)
        var packed := load(scene_path) as PackedScene
        if packed == null:
                return
        var visual := packed.instantiate() as Node3D
        visual.scale = Vector3.ONE * scale_factor
        node.add_child(visual)
        var body := StaticBody3D.new()
        body.collision_layer = 1
        var shape := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3(MODULE, WALL_HEIGHT, 0.72)
        shape.shape = box
        shape.position = Vector3(0.0, WALL_HEIGHT * 0.5, 0.0)
        body.add_child(shape)
        node.add_child(body)


func _wall_doorway(position: Vector3, yaw: float) -> Node3D:
        var node := Node3D.new()
        node.position = position
        node.rotation.y = yaw
        add_child(node)
        var packed := load(PIECES["doorway"]) as PackedScene
        if packed == null:
                return null
        var visual := packed.instantiate() as Node3D
        visual.scale = Vector3.ONE * PIECE_SCALE
        node.add_child(visual)
        # Jambas izquierda y derecha + dintel superior: el vano central queda libre al abrir la puerta.
        var body := StaticBody3D.new()
        body.collision_layer = 1
        for jamb_x in [-1.125, 1.125]:
                var shape := CollisionShape3D.new()
                var box := BoxShape3D.new()
                box.size = Vector3(0.75, WALL_HEIGHT, 0.72)
                shape.shape = box
                shape.position = Vector3(jamb_x, WALL_HEIGHT * 0.5, 0.0)
                body.add_child(shape)
        var lintel := CollisionShape3D.new()
        var lintel_box := BoxShape3D.new()
        lintel_box.size = Vector3(1.5, WALL_HEIGHT - 2.02, 0.72)
        lintel.shape = lintel_box
        lintel.position = Vector3(0.0, 2.02 + (WALL_HEIGHT - 2.02) * 0.5, 0.0)
        body.add_child(lintel)
        node.add_child(body)
        return visual


func _build_door(doorway_visual: Node3D, doorway_position: Vector3) -> void:
        # Usa la hoja arqueada real incluida en wall_doorway.glb (wall_doorway_door)
        # montada en DoorPivot con su bisagra exacta y colisión dinámica (layer 1 cerrada / 4 abierta).
        _door_pivot = Node3D.new()
        _door_pivot.set_script(DOOR_PIVOT_SCRIPT)
        _door_pivot.set("cabin", self)
        _door_pivot.name = "DoorPivot"
        _door_pivot.position = doorway_position + Vector3(0.82 * PIECE_SCALE, 0.0, 0.0)
        _door_pivot.rotation.y = PI
        _door_pivot.scale = Vector3.ONE * PIECE_SCALE
        add_child(_door_pivot)

        var door_leaf: Node3D = null
        if doorway_visual != null:
                door_leaf = doorway_visual.find_child("wall_doorway_door", true, false) as Node3D
        if door_leaf != null:
                door_leaf.get_parent().remove_child(door_leaf)
                door_leaf.position = Vector3.ZERO
                door_leaf.rotation = Vector3.ZERO
                door_leaf.scale = Vector3.ONE
                _door_pivot.add_child(door_leaf)
        else:
                var fallback_packed := load(PIECES["floor"]) as PackedScene
                if fallback_packed != null:
                        var leaf := fallback_packed.instantiate() as Node3D
                        leaf.scale = Vector3(0.45, 0.68, 0.95)
                        leaf.position = Vector3(0.82, 1.35, 0.0)
                        leaf.rotation.x = PI * 0.5
                        _door_pivot.add_child(leaf)

        _door_body = StaticBody3D.new()
        _door_body.set_script(DOOR_COLLISION_SCRIPT)
        _door_body.set("cabin", self)
        _door_body.name = "DoorCollision"
        _door_body.collision_layer = 1
        var shape := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3(1.68, 2.75, 0.35)
        shape.shape = box
        shape.position = Vector3(0.82, 1.375, 0.0)
        _door_body.add_child(shape)
        _door_pivot.add_child(_door_body)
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
                        PI - PI * 0.58 if door_open else PI, 0.45) \
                .set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        _door_body.collision_layer = 4 if door_open else 1
        if _door_sound != null:
                _door_sound.play()
        print("DOOR_%s open=%s" % ["OPEN" if door_open else "CLOSE", "true" if door_open else "false"])


func _prop(scene_path: String, position: Vector3, yaw: float, scale_factor: float, solid: bool) -> void:
        var packed := load(scene_path) as PackedScene
        if packed == null:
                return
        var node := Node3D.new()
        node.position = position
        node.rotation.y = yaw
        add_child(node)
        var visual := packed.instantiate() as Node3D
        visual.scale = Vector3.ONE * scale_factor
        node.add_child(visual)
        if solid:
                var body := StaticBody3D.new()
                body.collision_layer = 1
                var shape := CollisionShape3D.new()
                var box := BoxShape3D.new()
                box.size = Vector3(0.75 * scale_factor, 1.1, 0.75 * scale_factor)
                shape.shape = box
                shape.position = Vector3(0, 0.55, 0)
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
