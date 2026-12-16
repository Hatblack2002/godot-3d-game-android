# Personaje humanoide animado con controles táctiles (orden técnica, punto 3).
# CharacterBody3D + GLB real (KayKit "Knight", CC0, textura embebida y
# animaciones Idle/Walking_A/Running_A/Jump) + cámara en tercera persona con
# SpringArm3D. CesiumMan se retiró en la orden 0.3.2: su GLB binario upstream
# trae un atlas de logotipo en vez de textura y solo trae "walk".
#
# Input táctil desde TouchControls (joystick virtual + arrastre de cámara):
# el joystick escribe player.input_dir; _physics_process mueve el cuerpo y
# rota hacia la dirección de cámara. Registra PLAYER_POS cada 1 s para la
# prueba headless de movimiento (orden 0.3.2, prioridad 1).
extends CharacterBody3D

@export var speed := 5.0
@export var gravity := 9.8
@export var jump_velocity := 4.5
@export var look_sensitivity := 0.008
@export var target_height := 1.8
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
var _idle_anim := ""
var _walk_anim := ""
var _run_anim := ""
var _pos_log_timer := 0.0
var _last_anim := ""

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
        # Normaliza la altura del GLB a ~1.8 m sin importar la escala original
        # (orden 0.3.2: "Escalar CesiumMan a ~1.8 m" — aplicado al Knight).
        var visual := $Visual
        var height := _measure_height(visual)
        var applied := 1.0
        if height > 0.1:
                applied = target_height / height
                visual.scale = Vector3(applied, applied, applied)
        print("PLAYER_MODEL native_height=%.2f scale=%.2f target=%.1f" % [
                height, applied, target_height])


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
        # KayKit trae nombres estables: Idle / Walking_A / Running_A (+ saltos).
        var names := _animation_player.get_animation_list()
        for anim_name in names:
                var lower := String(anim_name).to_lower()
                if _idle_anim == "" and lower.begins_with("idle"):
                        _idle_anim = anim_name
                elif _walk_anim == "" and lower.begins_with("walk"):
                        _walk_anim = anim_name
                elif _run_anim == "" and (lower.begins_with("run") or lower.begins_with("jog")):
                        _run_anim = anim_name
        # Fallback genérico si el GLB trae otros nombres.
        if names.is_empty():
                return
        if _idle_anim == "":
                _idle_anim = names[0]
        if _walk_anim == "":
                _walk_anim = _idle_anim if _run_anim != "" else names[0]
        if _run_anim == "":
                _run_anim = _walk_anim
        print("PLAYER_ANIMS idle=%s walk=%s run=%s (total=%d)" % [
                _idle_anim, _walk_anim, _run_anim, names.size()])
        _animation_player.play(_idle_anim)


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
        # input_dir (del joystick) en espacio local; el cuerpo mira hacia la
        # cámara (rotation.y = camera_yaw). El joystick empujado hacia ARRIBA
        # produce input_dir.y = +1 (TouchControls niega la y de pantalla), y
        # "adelante" del personaje es -Z local: se niega de nuevo aquí para
        # que empujar arriba camine hacia donde mira la cámara.
        var dir := (transform.basis * Vector3(input_dir.x, 0.0, -input_dir.y)).normalized()
        velocity.x = dir.x * speed
        velocity.z = dir.z * speed
        move_and_slide()
        rotation.y = camera_yaw
        _update_animation()
        # Log de posición cada 1 s (orden 0.3.2, prioridad 1): lo consume la
        # prueba headless de movimiento y el build_report.
        _pos_log_timer += delta
        if _pos_log_timer >= 1.0:
                _pos_log_timer = 0.0
                print("PLAYER_POS x=%.2f y=%.2f z=%.2f speed=%.2f anim=%s" % [
                        global_position.x, global_position.y, global_position.z,
                        Vector2(velocity.x, velocity.z).length(), _last_anim])


func _update_animation() -> void:
        if _animation_player == null:
                return
        var desired := _idle_anim
        if input_dir.length() >= 0.8:
                desired = _run_anim
        elif input_dir.length() >= 0.1:
                desired = _walk_anim
        if desired == _last_anim:
                return
        _last_anim = desired
        _animation_player.play(desired)


func jump() -> void:
        if is_on_floor():
                velocity.y = jump_velocity


func add_camera_rotation(yaw_delta: float, pitch_delta: float) -> void:
        camera_yaw += yaw_delta
        camera_pitch = clampf(camera_pitch + pitch_delta, PITCH_MIN, PITCH_MAX)
        cam_rig.rotation.y = camera_yaw
        spring_arm.rotation.x = camera_pitch
