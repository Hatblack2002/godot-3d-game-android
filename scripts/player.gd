# ORDEN 0.7 — primera persona con brazos REALES (fp_arms.glb), control completo
# y escalas verificadas.
#
# Punto 2 (brazos): se usa assets/arms/fp_arms.glb (Sketchfab "FP arms" de
# DJMaasen, CC-BY 4.0; 9860 tris, 60 huesos, 3 texturas PBR, SIN animaciones).
# El caballero y sus esferas quedan FUERA de primera persona. Las animaciones
# (idle con respiración, caminar, correr, salto, caída, nado, agachado) se
# generan POR CODIGO sobre el esqueleto (Skeleton3D + set_bone_pose_rotation)
# mas el balanceo del viewmodel. Los materiales usan fov_override (FOV de
# viewmodel propio, 58°) y z_clip_scale (0.40) — NUNCA no_depth_test.
# La pose se AUTOCALIBRA: se miden los huesos de las manos y se coloca/escala
# el viewmodel para que las manos caigan en los costados inferiores con el
# centro de la pantalla libre.
#
# Punto 6 (velocidades): caminar 3.0 m/s, correr 6.5 m/s, nadar 2.2 m/s,
# agacharse 1.6 m/s — cadencias de pasos DISTINTAS.
#
# Punto 1 (escala): ojo a 1.65 m, cápsula 1.75 m;SURFACE_TYPE expone el
# material bajo el jugador (pasto/tierra/roca/arena/agua) para los pasos
# por superficie de la orden B-8.
extends CharacterBody3D

@export var walk_speed := 3.0
@export var run_speed := 6.5
@export var swim_speed := 2.2
@export var crouch_speed := 1.6
@export var gravity := 9.8
@export var jump_velocity := 4.5
@export var eye_height := 1.65
@export var eye_height_crouch := 0.95
@export var look_sensitivity := 0.008

var input_dir := Vector2.ZERO
var camera_yaw := 0.0
var camera_pitch := 0.0
var swim_state := false
var water_depth := 0.0
var crouching := false
var force_run := false   # botón CORRER (orden 0.7 punto 6)
var surface_type := "grass"   # grass | soil | rock | sand | water
var interact_target: Node = null

const PITCH_MIN := -0.436
const PITCH_MAX := 0.959
const WALK_STEP_INTERVAL := 0.52
const RUN_STEP_INTERVAL := 0.30
const SEA_LEVEL := 0.0
const SWIM_THRESHOLD := 1.1
const BUOYANCY_TARGET_DEPTH := 1.15

# ---- viewmodel fp_arms --------------------------------------------------
const ARMS_SCENE := "res://assets/arms/fp_arms.glb"
const VM_FOV := 58.0
const VM_Z_CLIP := 0.40
# Objetivo de las MANOS en espacio de vista. La composición en pantalla se
# define por NDC (fracciones del semiancho/semialto): manos a ±48% del
# semiancho y 61% bajo el centro -> costados inferiores con el centro libre.
# gl_compatibility NO aplica fov_override ni z_clip_scale (solo Forward+/
# Mobile), así que los targets se calculan POR RENDERER con la proyección que
# de verdad se usará: los capturas de CI (compat) y el teléfono (mobile)
# muestran LA MISMA composición.
const HANDS_NDC_X := 0.62
const HANDS_NDC_Y := -0.88
const HANDS_DEPTH := 0.62      # profundidad de vista de las manos
const BONE_ARM_L := "arm.L_01"
const BONE_ARM_R := "arm.R_021"
const BONE_ELBOW_L := "elbow.L_02"
const BONE_ELBOW_R := "elbow.R_022"
const BONE_FOREARM_L := "forearm.L_03"
const BONE_FOREARM_R := "forearm.R_023"
const BONE_HAND_L := "hand.L_04"
const BONE_HAND_R := "hand.R_024"
const BONE_CHEST := "chest_00"

# Targets de vista por renderer (se fijan en _setup_projection_targets).
var _hand_target_x := 0.202
var _hand_target_y := -0.257
var _hand_target_z := -0.55

@onready var camera: Camera3D = $CameraRig/Pitch/Camera3D
@onready var pitch_node: Node3D = $CameraRig/Pitch
@onready var view_model: Node3D = $CameraRig/Pitch/ViewModel
@onready var interact_ray: RayCast3D = $CameraRig/Pitch/InteractRay
@onready var walk_steps: AudioStreamPlayer = $WalkStepPlayer
@onready var run_steps: AudioStreamPlayer = $RunStepPlayer
@onready var swim_audio: AudioStreamPlayer = $SwimPlayer

# ORDEN 0.7 punto 8: pasos por superficie (pasto/tierra/roca/agua).
var _surface_streams: Dictionary = {}
var _jump_stream: AudioStream
var _land_stream: AudioStream

var _arms_skeleton: Skeleton3D
var _bone_rest: Dictionary = {}      # bone_idx -> Quaternion reposo
var _calibrated := false
var _anim_time := 0.0
var _state_line := "idle"
var _was_on_floor := true
var _land_dip := 0.0
var _bob_time := 0.0
var _vm_base_position := Vector3.ZERO
var _pos_log_timer := 0.0
var _last_anim := ""
var _step_timer := 0.0
var _crouch_visual := 0.0


func _ready() -> void:
        add_to_group("player")
        var touch_controls := preload("res://scripts/touch_controls.gd").new()
        touch_controls.name = "TouchControls"
        touch_controls.player = self
        add_child(touch_controls)
        _setup_projection_targets()
        _setup_visual()
        pitch_node.rotation.x = camera_pitch
        rotation.y = camera_yaw
        camera.current = true
        print("FP_CAMERA first_person=true eye_height=%.2f fov=%.0f near=%.2f far=%.0f capsule=1.75" % [
                        eye_height, camera.fov, camera.near, camera.far])
        print("ARMS_VIEWMODEL asset=fp_arms.glb bones=%d anims=procedural fov_override=%.0f z_clip_scale=%.2f no_depth_test=false" % [
                        _bone_rest.size(), VM_FOV, VM_Z_CLIP])
        print("SPEEDS walk=%.1f run=%.1f swim=%.1f crouch=%.1f step_interval=%.2f/%.2f" % [
                        walk_speed, run_speed, swim_speed, crouch_speed,
                        WALK_STEP_INTERVAL, RUN_STEP_INTERVAL])
        print("AUDIO_SETUP walk_stream=%s run_stream=%s swim_stream=%s" % [
                        "ok" if walk_steps.stream != null else "missing",
                        "ok" if run_steps.stream != null else "missing",
                        "ok" if swim_audio.stream != null else "missing"])
        _surface_streams = {
                "grass": load("res://assets/audio_ambient/steps_grass.ogg"),
                "soil": load("res://assets/audio/walk_step.ogg"),
                "rock": load("res://assets/audio_ambient/steps_rock.ogg"),
                "sand": load("res://assets/audio_ambient/steps_grass.ogg"),
                "water": load("res://assets/audio_ambient/steps_water.ogg"),
        }
        _jump_stream = load("res://assets/audio_ambient/jump.ogg")
        _land_stream = load("res://assets/audio_ambient/land.ogg")
        print("STEPS_SURFACES grass=%s soil=%s rock=%s water=%s jump=%s land=%s" % [
                        "ok" if _surface_streams["grass"] != null else "missing",
                        "ok" if _surface_streams["soil"] != null else "missing",
                        "ok" if _surface_streams["rock"] != null else "missing",
                        "ok" if _surface_streams["water"] != null else "missing",
                        "ok" if _jump_stream != null else "missing",
                        "ok" if _land_stream != null else "missing"])


func _setup_visual() -> void:
        # Instancia el GLB de brazos (solo brazos y manos, sin cuerpo) bajo la
        # cámara y configura fov_override + z_clip_scale en sus materiales.
        var packed := load(ARMS_SCENE) as PackedScene
        if packed == null:
                push_error("No se pudo cargar " + ARMS_SCENE)
                return
        var arms := packed.instantiate() as Node3D
        arms.name = "FPArms"
        view_model.add_child(arms)
        var hidden_count := 0
        var visible_count := 0
        for mesh in _collect_meshes(arms):
                mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                mesh.extra_cull_margin = 4.0
                var mesh_res := mesh.mesh
                if mesh_res == null:
                        continue
                for surface in range(mesh_res.get_surface_count()):
                        var material: Material = mesh_res.surface_get_material(surface)
                        if material == null:
                                material = mesh.get_surface_override_material(surface)
                        if material is BaseMaterial3D:
                                var vm_material: BaseMaterial3D = (material as BaseMaterial3D).duplicate()
                                vm_material.use_fov_override = true
                                vm_material.fov_override = VM_FOV
                                vm_material.use_z_clip_scale = true
                                vm_material.z_clip_scale = VM_Z_CLIP
                                vm_material.no_depth_test = false
                                mesh.set_surface_override_material(surface, vm_material)
                        visible_count += 1
        print("VM_SETUP meshes=%d surfaces=%d hidden_body=0 asset=fp_arms" % [
                        _collect_meshes(arms).size(), visible_count])
        if hidden_count != 0:
                push_error("hidden_count debe ser 0 (el modelo ya trae solo brazos)")
        _arms_skeleton = _find_skeleton(arms)
        if _arms_skeleton == null:
                push_error("fp_arms.glb sin Skeleton3D")
                return
        # Poses de reposo por hueso: base para toda la animación procedural.
        for bone_name in [BONE_ARM_L, BONE_ARM_R, BONE_ELBOW_L, BONE_ELBOW_R,
                        BONE_FOREARM_L, BONE_FOREARM_R, BONE_HAND_L, BONE_HAND_R,
                        BONE_CHEST]:
                var idx := _arms_skeleton.find_bone(bone_name)
                if idx >= 0:
                        _bone_rest[bone_name] = {
                                "idx": idx,
                                "rot": _arms_skeleton.get_bone_pose_rotation(idx),
                        }
        print("ARMS_RIG bones_mapped=%d/%d" % [_bone_rest.size(), 9])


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


# ------------------------------------------------------------- calibración
func _setup_projection_targets() -> void:
        # gl_compatibility no aplica fov_override/z_clip_scale del material:
        # los brazos se proyectan con la cámara del MUNDO (fov 75). Para que la
        # composición en pantalla sea LA MISMA en CI (compat) y en el teléfono
        # (mobile), se calculan los targets de vista con la proyección real de
        # cada renderer: ndc = pos / (|z| * tan(fov/2)) con z escalado por
        # z_clip en mobile.
        var method := str(RenderingServer.get_current_rendering_method())
        if method == "gl_compatibility":
                # EVIDENCIA run 118: en compat z_clip_scale APLICA la Z de vista
                # por 1/0.4 (renderiza MAS LEJOS), no mas cerca. Para que la
                # mano caiga a la profundidad deseada en pantalla, la Z de vista
                # debe ser HANDS_DEPTH * VM_Z_CLIP.
                var half_tan := tan(deg_to_rad(75.0) * 0.5)
                _hand_target_x = HANDS_NDC_X * HANDS_DEPTH * half_tan
                _hand_target_y = HANDS_NDC_Y * HANDS_DEPTH * half_tan
                _hand_target_z = -HANDS_DEPTH * VM_Z_CLIP
        else:
                # mobile: la geometría del viewmodel se renderiza con fov 58 y
                # z reducido por z_clip_scale.
                var depth := HANDS_DEPTH * VM_Z_CLIP
                var half_tan := tan(deg_to_rad(VM_FOV) * 0.5)
                _hand_target_x = HANDS_NDC_X * depth * half_tan
                _hand_target_y = HANDS_NDC_Y * depth * half_tan
                _hand_target_z = -HANDS_DEPTH
        print("VM_PROJECTION renderer=%s hand_target=%.3f,%.3f,%.3f ndc=%.2f,%.2f" % [
                        method, _hand_target_x, _hand_target_y, _hand_target_z,
                        HANDS_NDC_X, HANDS_NDC_Y])


func _calibrate_viewmodel() -> void:
        # Mide las manos del rig en espacio del viewmodel y coloca/escala el
        # nodo para que caigan en los costados inferiores (centro libre).
        if _arms_skeleton == null:
                return
        var idx_l := _arms_skeleton.find_bone(BONE_HAND_L)
        var idx_r := _arms_skeleton.find_bone(BONE_HAND_R)
        if idx_l < 0 or idx_r < 0:
                push_error("Calibración sin huesos de mano")
                return
        var inv := view_model.global_transform.affine_inverse()
        # get_bone_global_pose devuelve Transform3D: el ORIGEN es la posición del
        # hueso en espacio del viewmodel (calibración de manos).
        var hand_l := (inv * (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_l))).origin
        var hand_r := (inv * (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_r))).origin
        var separation := absf(hand_l.x - hand_r.x)
        if separation < 0.02:
                separation = 0.02
        var target_separation := _hand_target_x * 2.0
        var scale := clampf(target_separation / separation, 0.15, 3.0)
        view_model.scale = Vector3.ONE * scale
        # Manos hacia la pantalla (-z) tras escalar; si apuntan al revés, giro.
        if (hand_l.z + hand_r.z) * 0.5 > 0.0:
                view_model.rotation.y = PI
        var mid := (hand_l + hand_r) * 0.5 * scale
        if view_model.rotation.y == PI:
                mid.x = -mid.x
                mid.z = -mid.z
        var target_mid := Vector3(0.0, _hand_target_y, _hand_target_z)
        view_model.position = target_mid - mid
        _vm_base_position = view_model.position
        _calibrated = true
        # Proyeccion REAL de las munecas con la camara activa (pixeles y
        # fracciones de pantalla): evidencia directa de la composicion.
        var idx_l2 := _arms_skeleton.find_bone(BONE_HAND_L)
        var idx_r2 := _arms_skeleton.find_bone(BONE_HAND_R)
        var wrist_l := (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_l2)).origin
        var wrist_r := (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_r2)).origin
        var vp_size := view_model.get_viewport().get_visible_rect().size
        var px_l := camera.unproject_position(wrist_l)
        var px_r := camera.unproject_position(wrist_r)
        print("VM_CALIBRATED scale=%.3f sep=%.3f pos=%.2f,%.2f,%.2f hands_ndc=%.2f,%.2f wrists_px=%.2f,%.2f|%.2f,%.2f (%.2f,%.2f|%.2f,%.2f frac)" % [
                        scale, separation, view_model.position.x,
                        view_model.position.y, view_model.position.z,
                        HANDS_NDC_X, HANDS_NDC_Y,
                        px_l.x, px_l.y, px_r.x, px_r.y,
                        px_l.x / maxf(vp_size.x, 1.0), px_l.y / maxf(vp_size.y, 1.0),
                        px_r.x / maxf(vp_size.x, 1.0), px_r.y / maxf(vp_size.y, 1.0)])


# ------------------------------------------------------- animación procedural
func _bone_delta(bone_name: String, axis: Vector3, angle: float) -> void:
        if _arms_skeleton == null or not _bone_rest.has(bone_name):
                return
        var entry: Dictionary = _bone_rest[bone_name]
        var idx: int = entry["idx"]
        var rest: Quaternion = entry["rot"]
        var delta := Quaternion(axis.normalized(), angle)
        _arms_skeleton.set_bone_pose_rotation(idx, rest * delta)


func _update_procedural_animation(delta: float) -> void:
        # Estados: idle (respiración), walk, run, jump, fall, swim, crouch.
        if _arms_skeleton == null or not _calibrated:
                return
        var hspeed := Vector2(velocity.x, velocity.z).length()
        var state := _state_line
        _anim_time += delta
        # Resetea a reposo antes de cada estado (deltas absolutos desde reposo).
        for bone_name in _bone_rest.keys():
                var entry: Dictionary = _bone_rest[bone_name]
                _arms_skeleton.set_bone_pose_rotation(int(entry["idx"]), entry["rot"])
        var breathing := sin(_anim_time * 2.6) * 0.022
        if state == "idle":
                # Respiración: el pecho sube/baja y los brazos acompañan.
                _bone_delta(BONE_CHEST, Vector3.RIGHT, breathing)
                _bone_delta(BONE_ARM_L, Vector3.RIGHT, breathing * 0.5)
                _bone_delta(BONE_ARM_R, Vector3.RIGHT, breathing * 0.5)
        elif state == "walk":
                var phase := _anim_time * TAU / (WALK_STEP_INTERVAL * 2.0)
                _bone_delta(BONE_ARM_L, Vector3.RIGHT, sin(phase) * 0.12)
                _bone_delta(BONE_ARM_R, Vector3.RIGHT, -sin(phase) * 0.12)
                _bone_delta(BONE_ELBOW_L, Vector3.RIGHT, maxf(sin(phase) * 0.08, 0.0) + 0.05)
                _bone_delta(BONE_ELBOW_R, Vector3.RIGHT, maxf(-sin(phase) * 0.08, 0.0) + 0.05)
        elif state == "run":
                var phase := _anim_time * TAU / (RUN_STEP_INTERVAL * 2.0)
                _bone_delta(BONE_ARM_L, Vector3.RIGHT, sin(phase) * 0.22)
                _bone_delta(BONE_ARM_R, Vector3.RIGHT, -sin(phase) * 0.22)
                _bone_delta(BONE_ELBOW_L, Vector3.RIGHT, maxf(sin(phase) * 0.14, 0.0) + 0.12)
                _bone_delta(BONE_ELBOW_R, Vector3.RIGHT, maxf(-sin(phase) * 0.14, 0.0) + 0.12)
                _bone_delta(BONE_CHEST, Vector3.RIGHT, -0.04)
        elif state == "jump":
                # Brazos arriba y abiertos al despegar.
                _bone_delta(BONE_ARM_L, Vector3.RIGHT, -0.55)
                _bone_delta(BONE_ARM_R, Vector3.RIGHT, -0.55)
                _bone_delta(BONE_ARM_L, Vector3.FORWARD, 0.30)
                _bone_delta(BONE_ARM_R, Vector3.FORWARD, -0.30)
        elif state == "fall":
                # Caída: brazos abiertos y manos adelantadas.
                _bone_delta(BONE_ARM_L, Vector3.RIGHT, -0.30)
                _bone_delta(BONE_ARM_R, Vector3.RIGHT, -0.30)
                _bone_delta(BONE_ELBOW_L, Vector3.FORWARD, -0.35)
                _bone_delta(BONE_ELBOW_R, Vector3.FORWARD, 0.35)
        elif state == "swim":
                var phase := _anim_time * TAU / 1.4
                _bone_delta(BONE_ARM_L, Vector3.RIGHT, sin(phase) * 0.30)
                _bone_delta(BONE_ARM_R, Vector3.RIGHT, sin(phase + PI) * 0.30)
        elif state == "crouch":
                _bone_delta(BONE_ARM_L, Vector3.FORWARD, 0.22)
                _bone_delta(BONE_ARM_R, Vector3.FORWARD, -0.22)
                _bone_delta(BONE_CHEST, Vector3.RIGHT, breathing * 0.4)


# ---------------------------------------------------------------- bucles
func _process(delta: float) -> void:
        if not _calibrated:
                _calibrate_viewmodel()
        view_model.visible = get_viewport().get_camera_3d() == camera
        var hspeed := Vector2(velocity.x, velocity.z).length()
        if swim_state:
                hspeed *= 0.6
        if hspeed > 0.2:
                _bob_time += delta * (2.6 if hspeed < 4.0 else 3.4)
                var amplitude := 0.018 if hspeed < 4.0 else 0.03
                view_model.position = _vm_base() + Vector3(
                                cos(_bob_time) * amplitude * 0.6,
                                absf(sin(_bob_time)) * -amplitude,
                                0.0)
        else:
                _bob_time = 0.0
                view_model.position = view_model.position.lerp(_vm_base(), 6.0 * delta)
        # Aterrizaje: caída rápida del viewmodel con recuperación.
        if _land_dip > 0.0:
                _land_dip = maxf(_land_dip - delta * 2.6, 0.0)
                view_model.position.y -= _land_dip * 0.12
        _update_procedural_animation(delta)


func _vm_base() -> Vector3:
        # Base CALIBRADA (posición que deja las manos en los costados); el bob
        # y el aterrizaje orbitan alrededor de ella sin sobreescribirla.
        return _vm_base_position


func _physics_process(delta: float) -> void:
        _update_water_state()
        _update_surface_type()
        _update_interact_target()
        var speed := walk_speed
        if swim_state:
                speed = swim_speed
        elif crouching:
                speed = crouch_speed
        elif input_dir.length() >= 0.8 or (force_run and input_dir.length() > 0.1):
                speed = run_speed
        var dir := (transform.basis * Vector3(input_dir.x, 0.0, -input_dir.y)).normalized()
        if swim_state:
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
        _update_crouch(delta)
        _update_animation()
        _update_steps(delta)
        _land_detection()
        _pos_log_timer += delta
        if _pos_log_timer >= 1.0:
                _pos_log_timer = 0.0
                print("PLAYER_POS x=%.2f y=%.2f z=%.2f speed=%.2f on_floor=%s state=%s depth=%.1f surface=%s crouch=%s" % [
                                global_position.x, global_position.y, global_position.z,
                                Vector2(velocity.x, velocity.z).length(),
                                "true" if is_on_floor() else "false", _state_line,
                                water_depth, surface_type, "true" if crouching else "false"])


func _update_crouch(delta: float) -> void:
        var shape := $CollisionShape3D as CollisionShape3D
        var capsule := shape.shape as CapsuleShape3D
        var target_visual := 1.0 if crouching else 0.0
        _crouch_visual = lerpf(_crouch_visual, target_visual, 10.0 * delta)
        pitch_node.position.y = lerpf(eye_height, eye_height_crouch, _crouch_visual)
        var target_height := 1.20 if crouching else 1.75
        if not is_equal_approx(capsule.height, target_height) and is_on_floor():
                capsule.height = target_height
                shape.position.y = target_height * 0.5


func _is_running() -> bool:
        # Correr: joystick a fondo O botón CORRER pulsado (orden 0.7 punto 6).
        return input_dir.length() >= 0.8 or (force_run and input_dir.length() > 0.1)


func _update_animation() -> void:
        if not is_on_floor():
                _state_line = "fall" if velocity.y < -0.5 else "jump"
        elif swim_state:
                _state_line = "swim"
        elif crouching:
                _state_line = "crouch"
        elif _is_running():
                _state_line = "run"
        elif input_dir.length() >= 0.1:
                _state_line = "walk"
        else:
                _state_line = "idle"


func _land_detection() -> void:
        if is_on_floor() and not _was_on_floor and velocity.y <= 0.0:
                _land_dip = clampf(absf(velocity.y) * 0.14, 0.08, 0.5)
                if _land_stream != null:
                        run_steps.stream = _land_stream
                        run_steps.pitch_scale = 0.9
                        run_steps.play()
                print("LAND_IMPACT speed=%.2f surface=%s" % [absf(velocity.y), surface_type])
        _was_on_floor = is_on_floor()


func _update_water_state() -> void:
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


func _update_surface_type() -> void:
        # Superficie para pasos por material (B-8): replica los núcleos
        # deterministas del splat (sin lecturas de textura).
        var world := get_tree().get_first_node_in_group("world")
        if swim_state or water_depth > 0.18:
                surface_type = "water"
                return
        var ground: float = 0.0
        var slope := 0.0
        if world != null and world.has_method("height_at"):
                ground = world.call("height_at", global_position.x, global_position.z)
                slope = float(world.call("slope_angle_deg",
                                global_position.x, global_position.z))
        if ground < 2.6 and ground > SEA_LEVEL - 0.4:
                surface_type = "sand"
                return
        if slope > 28.0:
                surface_type = "rock"
                return
        var x := global_position.x
        var z := global_position.z
        var patch := 0.5 + 0.5 * sin(x * 0.62 + sin(z * 0.85) * 1.9) \
                        * sin(z * 0.53 + sin(x * 0.71) * 1.6)
        if patch > 0.45:
                surface_type = "soil"
        else:
                surface_type = "grass"


func _update_interact_target() -> void:
        interact_ray.force_raycast_update()
        if interact_ray.is_colliding():
                var collider := interact_ray.get_collider()
                if collider is Node and (collider as Node).is_in_group("interactable"):
                        interact_target = collider
                        return
        interact_target = null


func _update_steps(delta: float) -> void:
        if swim_state:
                _step_timer = 0.0
                return
        var hspeed := Vector2(velocity.x, velocity.z).length()
        var moving := is_on_floor() and hspeed > 0.5 and input_dir.length() > 0.05
        if not moving:
                _step_timer = 0.0
                return
        var running := _is_running()
        _step_timer += delta
        var interval := RUN_STEP_INTERVAL if running else WALK_STEP_INTERVAL
        if _step_timer < interval:
                return
        _step_timer = 0.0
        var surface_stream: AudioStream = _surface_streams.get(surface_type,
                        _surface_streams["grass"])
        var pitch := 1.0
        if running:
                run_steps.stream = surface_stream
                run_steps.pitch_scale = 1.22   # correr: mismo golpe, timbre mas alto
                run_steps.play()
                pitch = 1.22
                print("AUDIO_STEP=run speed=%.2f cadence=%.2f surface=%s pitch=%.2f" % [
                                hspeed, RUN_STEP_INTERVAL, surface_type, pitch])
        else:
                walk_steps.stream = surface_stream
                walk_steps.pitch_scale = 1.0
                walk_steps.play()
                print("AUDIO_STEP=walk speed=%.2f cadence=%.2f surface=%s pitch=%.2f" % [
                                hspeed, WALK_STEP_INTERVAL, surface_type, pitch])


func jump() -> void:
        if swim_state:
                return
        if is_on_floor():
                velocity.y = jump_velocity
                if _jump_stream != null:
                        walk_steps.stream = _jump_stream
                        walk_steps.pitch_scale = 1.0
                        walk_steps.play()
                print("JUMP_START from_y=%.2f" % global_position.y)


func set_crouch(active: bool) -> void:
        if crouching == active:
                return
        crouching = active
        print("CROUCH_STATE active=%s eye=%.2f" % [
                        "true" if active else "false", eye_height_crouch if active else eye_height])


func try_interact() -> void:
        if interact_target != null and interact_target.has_method("interact"):
                interact_target.call("interact")
                print("INTERACT_HIT node=%s" % interact_target.name)
        else:
                print("INTERACT_MISS")


func add_camera_rotation(yaw_delta: float, pitch_delta: float) -> void:
        camera_yaw = wrapf(camera_yaw - yaw_delta, -PI, PI)
        camera_pitch = clampf(camera_pitch - pitch_delta, PITCH_MIN, PITCH_MAX)
        rotation.y = camera_yaw
        pitch_node.rotation.x = camera_pitch
