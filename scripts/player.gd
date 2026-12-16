# ORDEN TECNICA 0.4 — primera persona REHECHA, velocidades reales y nado.
#
# Punto 5 (brazos): el cuerpo completo del caballero está PROHIBIDO en primera
# persona (el propietario rechazó el torso visto desde arriba). Tecnica elegida,
# la estandar en Godot 4.5+ y la PRIMARIA de la orden: SOLO las mallas
# Knight_ArmLeft y Knight_ArmRight del Knight se dibujan como viewmodel; cuerpo,
# cabeza, casco, piernas y capa quedan ocultos. Los materiales de los brazos
# usan fov_override (FOV de viewmodel propio, 58 grados, distinto del FOV del
# mundo = 75) y z_clip_scale (acercan el modelo a la camara para no atravesar
# paredes) — NUNCA no_depth_test. Si el propietario no aprueba esta firma, el
# plan B autorizado es una segunda camara en SubViewport (documentado en PLAN).
# Balanceo suave al moverse: bob del viewmodel por velocidad (además de las
# animaciones pregrabadas Idle/Walking_A/Running_A/Jump del GLB).
#
# Punto 6 (velocidades): caminar 3.0 m/s, correr 6.5 m/s, con cadencia de pasos
# DISTINTA (0.52 s vs 0.30 s por paso).
#
# Punto 2 (oceano): estado NADAR — flotacion hacia la superficie, arrastre,
# velocidad 2.2 m/s, sin salto, loop de agua (swim_loop.ogg) y animacion de
# brazos ralentizada; profundidad informada en HUD y logs (SWIM_STATE).
extends CharacterBody3D

@export var walk_speed := 3.0
@export var run_speed := 6.5
@export var swim_speed := 2.2
@export var gravity := 9.8
@export var jump_velocity := 4.5
@export var eye_height := 1.65
@export var look_sensitivity := 0.008

var input_dir := Vector2.ZERO
var camera_yaw := 0.0
var camera_pitch := 0.0
var swim_state := false
var water_depth := 0.0

const PITCH_MIN := -0.436  # -25 grados
const PITCH_MAX := 0.959   # 55 grados
const WALK_STEP_INTERVAL := 0.52   # cadencia de caminar (3.0 m/s)
const RUN_STEP_INTERVAL := 0.30    # cadencia de correr (6.5 m/s): DISTINTA
const SEA_LEVEL := 0.0
const SWIM_THRESHOLD := 1.1        # pies a >1.1 m bajo el agua -> nadar
const BUOYANCY_TARGET_DEPTH := 1.15  # profundidad de flotacion (pies)
const VM_BASE := Vector3(0.0, -1.44, -1.0)  # geometria calibrada en los runs 83-85

# Solo los brazos son visibles (orden 0.4 punto 5). El resto del GLB queda
# oculto pero el esqueleto y las animaciones pregrabadas siguen moviéndolos.
const VISIBLE_PARTS := ["Knight_ArmLeft", "Knight_ArmRight"]
const ARMOR_HIDDEN := [
        "Knight_Head", "Knight_Helmet", "Knight_Cape", "Knight_Body",
        "Knight_LegLeft", "Knight_LegRight",
        "1H_Sword", "1H_Sword_Offhand", "2H_Sword",
        "Badge_Shield", "Rectangle_Shield", "Round_Shield", "Spike_Shield",
]
const VM_FOV := 58.0        # FOV de viewmodel (50 a 65, orden 0.4 punto 5)
const VM_Z_CLIP := 0.40     # z_clip_scale: cerca de la camara, sin atravesar

@onready var camera: Camera3D = $CameraRig/Pitch/Camera3D
@onready var pitch_node: Node3D = $CameraRig/Pitch
@onready var view_model: Node3D = $CameraRig/Pitch/ViewModel
@onready var walk_steps: AudioStreamPlayer = $WalkStepPlayer
@onready var run_steps: AudioStreamPlayer = $RunStepPlayer
@onready var swim_audio: AudioStreamPlayer = $SwimPlayer

var _animation_players: Array[AnimationPlayer] = []
var _idle_anim := ""
var _walk_anim := ""
var _run_anim := ""
var _pos_log_timer := 0.0
var _last_anim := ""
var _step_timer := 0.0
var _hidden_count := 0
var _visible_count := 0
var _bob_time := 0.0
var _state_line := "idle"


func _ready() -> void:
        add_to_group("player")
        var touch_controls := preload("res://scripts/touch_controls.gd").new()
        touch_controls.name = "TouchControls"
        touch_controls.player = self
        add_child(touch_controls)
        _setup_visual()
        _setup_animation()
        pitch_node.rotation.x = camera_pitch
        rotation.y = camera_yaw
        camera.current = true
        print("FP_CAMERA first_person=true eye_height=%.2f fov=%.0f near=%.2f far=%.0f" % [
                        eye_height, camera.fov, camera.near, camera.far])
        print("ARMS_VIEWMODEL arms_only=true visible=%d hidden=%d fov_override=%.0f z_clip_scale=%.2f no_depth_test=false" % [
                        _visible_count, _hidden_count, VM_FOV, VM_Z_CLIP])
        print("SPEEDS walk=%.1f run=%.1f swim=%.1f step_interval=%.2f/%.2f" % [
                        walk_speed, run_speed, swim_speed, WALK_STEP_INTERVAL, RUN_STEP_INTERVAL])
        var walk_ok := walk_steps.stream != null
        var run_ok := run_steps.stream != null
        var swim_ok := swim_audio.stream != null
        print("AUDIO_SETUP walk_stream=%s run_stream=%s swim_stream=%s" % [
                        "ok" if walk_ok else "missing", "ok" if run_ok else "missing",
                        "ok" if swim_ok else "missing"])


func _setup_visual() -> void:
        # Normaliza la altura del Knight a 1.8 m (geometría calibrada en los runs
        # 83-85: hombros ~0.1 m bajo el ojo, manos dentro del encuadre) y aplica el
        # multiplicador 1.15 del viewmodel.
        var native_height := _measure_height(view_model)
        var vm_scale := 1.0
        if native_height > 0.1:
                vm_scale = (1.8 / native_height) * 1.15
                view_model.scale = Vector3.ONE * vm_scale
        # SOLO brazos visibles (orden 0.4 punto 5): el defecto del run 85 (torso
        # visto desde arriba) venia de dibujar el cuerpo completo. Aqui se oculta
        # TODO salvo Knight_ArmLeft/Knight_ArmRight.
        _hidden_count = 0
        _visible_count = 0
        for mesh in _collect_meshes(view_model):
                var mesh_name := String(mesh.name)
                var keep := false
                for part in VISIBLE_PARTS:
                        if mesh_name.begins_with(part):
                                keep = true
                                break
                if keep:
                        _visible_count += 1
                else:
                        mesh.visible = false
                        _hidden_count += 1
        # Material de viewmodel estandar de Godot 4.5+ (orden punto 5: NUNCA
        # no_depth_test): fov_override = FOV propio del viewmodel; z_clip_scale
        # evita atravesar paredes acercando el modelo a la camara. Sin sombra
        # propia (los brazos no proyectan sombra sobre el mundo).
        for mesh in _collect_meshes(view_model):
                if not mesh.visible:
                        continue
                mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                mesh.extra_cull_margin = 4.0
                var mesh_res := mesh.mesh
                if mesh_res == null:
                        continue
                for surface in range(mesh_res.get_surface_count()):
                        var material: Material = mesh_res.surface_get_material(surface)
                        if material is BaseMaterial3D:
                                var vm_material: BaseMaterial3D = material.duplicate()
                                vm_material.use_fov_override = true
                                vm_material.fov_override = VM_FOV
                                vm_material.use_z_clip_scale = true
                                vm_material.z_clip_scale = VM_Z_CLIP
                                vm_material.no_depth_test = false
                                mesh.set_surface_override_material(surface, vm_material)
        print("VM_SETUP position=%.2f,%.2f,%.2f scale=%.2f native=%.2f fov=%.0f zclip=%.2f sway=true" % [
                        VM_BASE.x, VM_BASE.y, VM_BASE.z, vm_scale, native_height, VM_FOV, VM_Z_CLIP])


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
                                low = minf(low, p.y)
                                high = maxf(high, p.y)
                for child in current.get_children():
                        stack.append([child, xform])
        if low == INF or high == -INF:
                return 0.0
        return maxf(high - low, 0.01)


func _setup_animation() -> void:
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
        for player in _animation_players:
                player.play(_idle_anim)


func _collect_animation_players(node: Node, out: Array[AnimationPlayer]) -> void:
        if node is AnimationPlayer:
                out.append(node)
        for child in node.get_children():
                _collect_animation_players(child, out)


func _process(delta: float) -> void:
        # El viewmodel SOLO se dibuja con la camara del jugador activa.
        view_model.visible = get_viewport().get_camera_3d() == camera
        # Balanceo suave al moverse (orden 0.4 punto 5): bob por velocidad.
        var hspeed := Vector2(velocity.x, velocity.z).length()
        if swim_state:
                hspeed *= 0.6
        if hspeed > 0.2:
                _bob_time += delta * (2.6 if hspeed < 4.0 else 3.4)
                var amplitude := 0.018 if hspeed < 4.0 else 0.03
                view_model.position = VM_BASE + Vector3(
                                cos(_bob_time) * amplitude * 0.6,
                                absf(sin(_bob_time)) * -amplitude,
                                0.0)
        else:
                _bob_time = 0.0
                view_model.position = view_model.position.lerp(VM_BASE, 6.0 * delta)


func _physics_process(delta: float) -> void:
        _update_water_state()
        var speed := walk_speed
        if swim_state:
                speed = swim_speed
        elif input_dir.length() >= 0.8:
                speed = run_speed
        var dir := (transform.basis * Vector3(input_dir.x, 0.0, -input_dir.y)).normalized()
        if swim_state:
                # Nado: flotacion (muelle hacia la superficie) + arrastre (punto 2).
                var target_y := SEA_LEVEL - BUOYANCY_TARGET_DEPTH
                velocity.y += (target_y - global_position.y) * 5.0 * delta
                velocity.y -= velocity.y * 2.8 * delta
                velocity.y = clampf(velocity.y, -2.0, 2.0)
                velocity.x = lerpf(velocity.x, dir.x * speed, 4.0 * delta)
                velocity.z = lerpf(velocity.z, dir.z * speed, 4.0 * delta)
        else:
                if not is_on_floor():
                        velocity.y -= gravity * delta
                velocity.x = dir.x * speed
                velocity.z = dir.z * speed
        move_and_slide()
        rotation.y = camera_yaw
        pitch_node.rotation.x = camera_pitch
        _update_animation()
        _update_steps(delta)
        _pos_log_timer += delta
        if _pos_log_timer >= 1.0:
                _pos_log_timer = 0.0
                print("PLAYER_POS x=%.2f y=%.2f z=%.2f speed=%.2f on_floor=%s state=%s depth=%.1f anim=%s" % [
                                global_position.x, global_position.y, global_position.z,
                                Vector2(velocity.x, velocity.z).length(),
                                "true" if is_on_floor() else "false", _state_line,
                                water_depth, _last_anim])


func _update_water_state() -> void:
        # Estado NADAR (orden 0.4 punto 2): profundidad desde la rejilla del mundo.
        water_depth = 0.0
        var world := get_tree().get_first_node_in_group("world")
        if world != null and world.has_method("height_at"):
                var ground: float = world.call("height_at", global_position.x, global_position.z)
                water_depth = maxf(SEA_LEVEL - ground, 0.0)
        var was_swimming := swim_state
        var submersion := SEA_LEVEL - global_position.y
        swim_state = water_depth > 0.4 and submersion > SWIM_THRESHOLD * 0.5 \
                        and global_position.y < SEA_LEVEL - 0.55
        if swim_state != was_swimming:
                print("SWIM_STATE swimming=%s depth=%.1f feet_y=%.2f speed=%.1f" % [
                                "true" if swim_state else "false", water_depth,
                                global_position.y, Vector2(velocity.x, velocity.z).length()])
                if swim_state:
                        swim_audio.play()
                else:
                        swim_audio.stop()
        _state_line = "swim" if swim_state else (
                        "run" if input_dir.length() >= 0.8 else
                        "walk" if input_dir.length() >= 0.1 else "idle")


func _update_animation() -> void:
        if _animation_players.is_empty():
                return
        var desired := _idle_anim
        var anim_speed := 1.0
        if swim_state:
                desired = _walk_anim
                anim_speed = 0.55
        elif input_dir.length() >= 0.8:
                desired = _run_anim
        elif input_dir.length() >= 0.1:
                desired = _walk_anim
        if desired == _last_anim:
                return
        _last_anim = desired
        for player in _animation_players:
                player.play(desired)
                player.speed_scale = anim_speed


func _update_steps(delta: float) -> void:
        # Cadencia DISTINTA por estado (orden 0.4 punto 6). En el agua NO hay pasos
        # (suena el loop de nado).
        if swim_state:
                _step_timer = 0.0
                return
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
                print("AUDIO_STEP=run speed=%.2f cadence=%.2f" % [hspeed, RUN_STEP_INTERVAL])
        else:
                walk_steps.play()
                print("AUDIO_STEP=walk speed=%.2f cadence=%.2f" % [hspeed, WALK_STEP_INTERVAL])


func jump() -> void:
        # En el agua NO se salta como en tierra (orden 0.4 punto 2).
        if swim_state:
                return
        if is_on_floor():
                velocity.y = jump_velocity


func add_camera_rotation(yaw_delta: float, pitch_delta: float) -> void:
        camera_yaw = wrapf(camera_yaw - yaw_delta, -PI, PI)
        camera_pitch = clampf(camera_pitch - pitch_delta, PITCH_MIN, PITCH_MAX)
        rotation.y = camera_yaw
        pitch_node.rotation.x = camera_pitch
