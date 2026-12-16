# Personaje humanoide animado con controles táctiles (orden técnica, punto 3).
# CharacterBody3D + GLB real (CesiumMan, CC-BY 4.0, animación de caminar) +
# cámara en tercera persona con SpringArm3D. El input táctil llega desde
# TouchControls (joystick virtual + arrastre de cámara); si solo existe una
# animación de caminar, se usa para moverse y se pausa en reposo.
extends CharacterBody3D

@export var speed := 5.0
@export var gravity := 9.8
@export var jump_velocity := 4.5
@export var look_sensitivity := 0.008
var input_dir := Vector2.ZERO
var camera_yaw := 0.0
# Pitch negativo: el SpringArm se inclina hacia ARRIBA detrás del personaje y
# la cámara queda por encima mirando abajo (pitch positivo hundía el brazo en
# el terreno y colapsaba la cámara contra el personaje, auditado en #67).
var camera_pitch := -0.28
@onready var cam_rig: Node3D = $CameraRig
@onready var spring_arm: SpringArm3D = $CameraRig/SpringArm3D
@onready var camera: Camera3D = $CameraRig/SpringArm3D/Camera3D
var _animation_player: AnimationPlayer
var _walk_anim := ""
var _idle_anim := ""

const PITCH_MIN := -0.436  # -25 grados
const PITCH_MAX := 0.959   # 55 grados


func _ready() -> void:
        # Controles táctiles (CanvasLayer): joystick, botón de salto y HUD FPS.
        var touch_controls := preload("res://scripts/touch_controls.gd").new()
        touch_controls.name = "TouchControls"
        touch_controls.player = self
        add_child(touch_controls)
        _setup_visual()
        _setup_animation()
        cam_rig.rotation.y = camera_yaw
        spring_arm.rotation.x = camera_pitch
        # La cámara del mundo queda como actual para las capturas amplias; esta
        # cámara solo toma el control en la vista del jugador.
        camera.current = false


func _setup_visual() -> void:
        # Normaliza la altura del GLB a ~1.7 m sin importar la escala original.
        var visual := $Visual
        var height := _measure_height(visual)
        if height > 0.1:
                var s := 1.7 / height
                visual.scale = Vector3(s, s, s)


func _measure_height(node: Node3D) -> float:
        var low := INF
        var high := -INF
        var stack: Array = [[node, Transform3D()]]
        while not stack.is_empty():
                var entry: Array = stack.pop_back()
                var current: Node = entry[0]
                var xform: Transform3D = entry[1]
                if current is Node3D:
                        xform = xform * (current as Node3D).transform
                if current is MeshInstance3D and (current as MeshInstance3D).mesh != null:
                        var aabb := (current as MeshInstance3D).mesh.get_aabb()
                        for corner in 8:
                                var offset := Vector3(
                                        float(corner & 1) * aabb.size.x,
                                        float((corner >> 1) & 1) * aabb.size.y,
                                        float((corner >> 2) & 1) * aabb.size.z)
                                var p := xform * (aabb.position + offset)
                                low = min(low, p.y)
                                high = max(high, p.y)
                for child in current.get_children():
                        stack.append([child, xform])
        if low == INF or high == -INF:
                return 0.0
        return max(high - low, 0.01)


func _setup_animation() -> void:
        _animation_player = _find_animation_player(self)
        if _animation_player == null:
                push_error("Player sin AnimationPlayer (GLB animado no encontrado)")
                return
        var names := _animation_player.get_animation_list()
        if names.is_empty():
                return
        _walk_anim = names[0]
        # "idle si input_dir.length() < 0.1; walk/run si se mueve" — con un solo
        # clip (CesiumMan solo trae walk), pausar la animación en reposo; se
        # adelanta a mitad de zancada para que el reposo no sea la T-pose.
        _idle_anim = names[1] if names.size() > 1 else ""
        _animation_player.play(_walk_anim)
        _animation_player.advance(0.25)
        _animation_player.pause()


func _find_animation_player(node: Node) -> AnimationPlayer:
        if node is AnimationPlayer:
                return node
        for child in node.get_children():
                var found := _find_animation_player(child)
                if found != null:
                        return found
        return null


func _physics_process(delta: float) -> void:
        if not is_on_floor():
                velocity.y -= gravity * delta
        var dir := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
        velocity.x = dir.x * speed
        velocity.z = dir.z * speed
        move_and_slide()
        rotation.y = camera_yaw
        _update_animation()


func _update_animation() -> void:
        if _animation_player == null:
                return
        var moving := input_dir.length() >= 0.1
        if moving:
                if not _animation_player.is_playing():
                        _animation_player.play(_walk_anim)
        elif _animation_player.is_playing():
                _animation_player.pause()


func jump() -> void:
        if is_on_floor():
                velocity.y = jump_velocity


func add_camera_rotation(yaw_delta: float, pitch_delta: float) -> void:
        camera_yaw += yaw_delta
        camera_pitch = clampf(camera_pitch + pitch_delta, PITCH_MIN, PITCH_MAX)
        cam_rig.rotation.y = camera_yaw
        spring_arm.rotation.x = camera_pitch
