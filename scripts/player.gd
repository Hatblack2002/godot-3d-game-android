# Primera persona con viewmodel de brazos (orden tecnica COMPLETA, punto 2-3).
# CharacterBody3D + GLB real (KayKit "Knight", CC0, textura embebida y
# animaciones incluidas Idle/Walking_A/Running_A/Jump) como viewmodel: se
# ocultan cabeza/casco/capa/armas del GLB y quedan los dos brazos, el torso y
# las piernas dentro del frustum (animaciones pregrabadas del GLB, no
# procedurales). La UNICA Camera3D con current=true es la del jugador:
# altura de ojos 1.65 m, fov 75, near 0.05, far 500 (punto 2).
#
# Audio de pasos sincronizado al estado de movimiento (punto 4):
# caminar -> WalkStepPlayer (walk_step.ogg), correr -> RunStepPlayer
# (run_step.ogg), reposo -> silencio; cada paso registra AUDIO_STEP=walk|run.
#
# Input tactil desde TouchControls: el joystick escribe player.input_dir;
# _physics_process mueve el cuerpo y rotation.y = camera_yaw mira hacia donde
# mira la camara. Log PLAYER_POS cada 1 s (prueba headless de movimiento).
extends CharacterBody3D

@export var speed := 5.0
@export var gravity := 9.8
@export var jump_velocity := 4.5
@export var target_height := 1.8
@export var eye_height := 1.65
@export var look_sensitivity := 0.008

var input_dir := Vector2.ZERO
var camera_yaw := 0.0
var camera_pitch := 0.0

const PITCH_MIN := -0.436  # -25 grados
const PITCH_MAX := 0.959   # 55 grados
const WALK_STEP_INTERVAL := 0.5
const RUN_STEP_INTERVAL := 0.34
# Partes del GLB que se ocultan para el viewmodel en primera persona: la camara
# (y = 1.65 m) sale por la cabeza; las armas/escudos/capa tapan los brazos.
# Se conservan Knight_ArmLeft/Right, Knight_Body y Knight_LegLeft/Right.
const HIDDEN_PARTS := [
        "Knight_Head", "Knight_Helmet", "Knight_Cape",
        "1H_Sword", "1H_Sword_Offhand", "2H_Sword",
        "Badge_Shield", "Rectangle_Shield", "Round_Shield", "Spike_Shield",
]
const KEPT_PARTS := ["Knight_ArmLeft", "Knight_ArmRight", "Knight_Body",
                     "Knight_LegLeft", "Knight_LegRight"]

@onready var camera: Camera3D = $CameraRig/Pitch/Camera3D
@onready var pitch_node: Node3D = $CameraRig/Pitch
@onready var view_model: Node3D = $CameraRig/Pitch/ViewModel
@onready var walk_steps: AudioStreamPlayer = $WalkStepPlayer
@onready var run_steps: AudioStreamPlayer = $RunStepPlayer

var _animation_players: Array[AnimationPlayer] = []
var _idle_anim := ""
var _walk_anim := ""
var _run_anim := ""
var _pos_log_timer := 0.0
var _last_anim := ""
var _step_timer := 0.0
var _hidden_count := 0


func _ready() -> void:
        # Controles tactiles (CanvasLayer): joystick, boton de salto.
        var touch_controls := preload("res://scripts/touch_controls.gd").new()
        touch_controls.name = "TouchControls"
        touch_controls.player = self
        add_child(touch_controls)
        _setup_visual()
        _setup_animation()
        pitch_node.rotation.x = camera_pitch
        rotation.y = camera_yaw
        # Orden tecnica COMPLETA punto 2: la camara del jugador es la UNICA
        # current al iniciar (sin vista aerea como camara principal).
        camera.current = true
        print("FP_CAMERA first_person=true eye_height=%.2f fov=%.0f near=%.2f far=%.0f" % [
                eye_height, camera.fov, camera.near, camera.far])
        print("ARMS_VIEWMODEL active=true hidden_parts=%d kept=%s" % [
                _hidden_count, ", ".join(KEPT_PARTS)])
        var walk_ok := walk_steps.stream != null
        var run_ok := run_steps.stream != null
        print("AUDIO_SETUP walk_stream=%s run_stream=%s" % [
                "ok" if walk_ok else "missing", "ok" if run_ok else "missing"])


func _setup_visual() -> void:
        # Normaliza la altura del GLB a ~1.8 m en las DOS instancias (cuerpo real
        # y viewmodel fijado a la camara) y oculta las partes que tapan la vista
        # en primera persona (cabeza/casco/capa/armas).
        var body_height := _normalize($ArmsViewmodel)
        var vm_height := _normalize(view_model)
        _hidden_count = 0
        # GDScript no tiene tuplas: la lista de instancias es un Array literal.
        var visuals := [$ArmsViewmodel as Node3D, view_model]
        for visual in visuals:
                for mesh in _collect_meshes(visual):
                        for part in HIDDEN_PARTS:
                                if String(mesh.name).begins_with(part):
                                        mesh.visible = false
                                        _hidden_count += 1
                                        break
        # El viewmodel fijado a la camara: sin sombra propia y con materiales
        # no_depth_test + render_priority alto (trick estandar de viewmodels en
        # primera persona) para que los brazos se dibujen SIEMPRE sobre el
        # mundo, aunque una ladera se interponga.
        for mesh in _collect_meshes(view_model):
                mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                mesh.extra_cull_margin = 8.0
                var mesh_res := mesh.mesh
                for surface in range(mesh_res.get_surface_count()):
                        # surface_get_material pertenece al RECURSO Mesh, no al
                        # MeshInstance3D (error del run 79).
                        var material: Material = mesh_res.surface_get_material(surface)
                        if material is BaseMaterial3D:
                                var overlay: BaseMaterial3D = material.duplicate()
                                overlay.no_depth_test = true
                                overlay.render_priority = 20
                                mesh.set_surface_override_material(surface, overlay)
        # Escala 1.15 sobre la normalizada: los hombros quedan ~0.14 m bajo el
        # ojo (1.65 m) y los dos brazos llenan la mitad inferior del encuadre.
        # Con 1.4 los hombros subian por encima del ojo y la camara veia la
        # cupula del pecho desde arriba (defecto del run 82).
        view_model.scale = view_model.scale * 1.15
        print("PLAYER_MODEL body native_height=%.2f vm native_height=%.2f scale=%.2f target=%.1f" % [
                body_height, vm_height, view_model.scale.x, target_height])


func _normalize(visual: Node3D) -> float:
        var height := _measure_height(visual)
        if height > 0.1:
                visual.scale = Vector3.ONE * (target_height / height)
        return height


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
        # Hay DOS AnimationPlayers (cuerpo real + viewmodel de camara): ambos
        # reproducen SIEMPRE el mismo clip pregrabado del GLB (nada procedural).
        _collect_animation_players(self, _animation_players)
        if _animation_players.is_empty():
                push_error("Player sin AnimationPlayer (GLB animado no encontrado)")
                return
        var names := _animation_players[0].get_animation_list()
        for anim_name in names:
                var lower := String(anim_name).to_lower()
                if _idle_anim == "" and lower.begins_with("idle"):
                        _idle_anim = anim_name
                elif _walk_anim == "" and lower.begins_with("walk"):
                        _walk_anim = anim_name
                elif _run_anim == "" and (lower.begins_with("run") or lower.begins_with("jog")):
                        _run_anim = anim_name
        # Fallback generico si el GLB trae otros nombres.
        if names.is_empty():
                return
        if _idle_anim == "":
                _idle_anim = names[0]
        if _walk_anim == "":
                _walk_anim = _idle_anim if _run_anim != "" else names[0]
        if _run_anim == "":
                _run_anim = _walk_anim
        print("PLAYER_ANIMS idle=%s walk=%s run=%s (total=%d players=%d)" % [
                _idle_anim, _walk_anim, _run_anim, names.size(), _animation_players.size()])
        _animation_players[0].play(_idle_anim)
        for index in range(1, _animation_players.size()):
                _animation_players[index].play(_idle_anim)


func _collect_animation_players(node: Node, out: Array[AnimationPlayer]) -> void:
        if node is AnimationPlayer:
                out.append(node)
        for child in node.get_children():
                _collect_animation_players(child, out)


func _process(_delta: float) -> void:
        # El viewmodel SOLO se dibuja con la camara del jugador activa: en las
        # capturas diagnosticas (camara aerea) desaparece y no contamina la
        # vista del terreno.
        view_model.visible = get_viewport().get_camera_3d() == camera


func _physics_process(delta: float) -> void:
        if not is_on_floor():
                velocity.y -= gravity * delta
        # input_dir (del joystick) en espacio local; el cuerpo mira hacia donde
        # mira la camara (rotation.y = camera_yaw). El joystick empujado hacia
        # ARRIBA produce input_dir.y = +1 y "adelante" del personaje es -Z
        # local: se niega aqui para caminar hacia la vista.
        var dir := (transform.basis * Vector3(input_dir.x, 0.0, -input_dir.y)).normalized()
        velocity.x = dir.x * speed
        velocity.z = dir.z * speed
        move_and_slide()
        rotation.y = camera_yaw
        pitch_node.rotation.x = camera_pitch
        _update_animation()
        _update_steps(delta)
        # Log de posicion cada 1 s: lo consumen la prueba headless de movimiento
        # y el build_report (orden tecnica COMPLETA, punto 6).
        _pos_log_timer += delta
        if _pos_log_timer >= 1.0:
                _pos_log_timer = 0.0
                print("PLAYER_POS x=%.2f y=%.2f z=%.2f speed=%.2f on_floor=%s anim=%s" % [
                        global_position.x, global_position.y, global_position.z,
                        Vector2(velocity.x, velocity.z).length(),
                        "true" if is_on_floor() else "false", _last_anim])


func _update_animation() -> void:
        if _animation_players.is_empty():
                return
        var desired := _idle_anim
        if input_dir.length() >= 0.8:
                desired = _run_anim
        elif input_dir.length() >= 0.1:
                desired = _walk_anim
        if desired == _last_anim:
                return
        _last_anim = desired
        for player in _animation_players:
                player.play(desired)


func _update_steps(delta: float) -> void:
        # Pasos sincronizados al estado de movimiento (punto 4): caminar ->
        # walk_step, correr -> run_step, reposo -> silencio.
        var hspeed := Vector2(velocity.x, velocity.z).length()
        var moving := is_on_floor() and hspeed > 0.5 and input_dir.length() > 0.05
        if not moving:
                _step_timer = 0.0
                return
        var running := input_dir.length() >= 0.8
        _step_timer += delta
        var interval := RUN_STEP_INTERVAL if running else WALK_STEP_INTERVAL
        if _step_timer < interval:
                return
        _step_timer = 0.0
        if running:
                run_steps.play()
                print("AUDIO_STEP=run speed=%.2f" % hspeed)
        else:
                walk_steps.play()
                print("AUDIO_STEP=walk speed=%.2f" % hspeed)


func jump() -> void:
        if is_on_floor():
                velocity.y = jump_velocity


func add_camera_rotation(yaw_delta: float, pitch_delta: float) -> void:
        # Arrastre derecho: girar la vista. Deslizar a la DERECHA gira a la
        # derecha (rotation.y -= dx) y deslizar hacia ARRIBA mira arriba
        # (rotation.x -= dy); Godot rota antihorario con angulos positivos.
        camera_yaw = wrapf(camera_yaw - yaw_delta, -PI, PI)
        camera_pitch = clampf(camera_pitch - pitch_delta, PITCH_MIN, PITCH_MAX)
        rotation.y = camera_yaw
        pitch_node.rotation.x = camera_pitch
