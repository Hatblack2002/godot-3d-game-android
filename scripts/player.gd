# ORDEN 0.7 — primera persona con brazos REALES (fp_arms.glb), control completo
# y escalas verificadas.
#
# Brazos: assets/arms/fp_arms.glb (DJMaasen, CC-BY 4.0; 9860 tris, 60 huesos,
# 3 texturas PBR, sin animaciones). Se reutiliza la instancia existente en
# Player.tscn (sin duplicar), autocalibrando perspectiva por aspecto real del
# viewport, postura base atlética de FPS y animaciones procedurales mezcladas
# suavemente con look-sway y fase de zancada sincronizada con los pasos.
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
var force_run := false
var surface_type := "grass"   # grass | soil | rock | sand | water
var interact_target: Node = null

const PITCH_MIN := -0.436
const PITCH_MAX := 0.959
const WALK_STEP_INTERVAL := 0.52
const RUN_STEP_INTERVAL := 0.30
const CROUCH_STEP_INTERVAL := 0.68
const SEA_LEVEL := 0.0
const SWIM_THRESHOLD := 1.1
const BUOYANCY_TARGET_DEPTH := 1.15

# ---- viewmodel fp_arms --------------------------------------------------
const ARMS_SCENE := "res://assets/arms/fp_arms.glb"
const VM_FOV := 58.0
const VM_Z_CLIP := 0.40
# Composición profesional FPS: manos relajadas en los costados inferiores
# (sin obstruir el centro de puntería ni taparse con los botones táctiles).
const HANDS_NDC_X := 0.34
const HANDS_NDC_Y := -0.56
const HANDS_DEPTH := 0.54
const BONE_ARM_L := "arm.L_01"
const BONE_ARM_R := "arm.R_021"
const BONE_ELBOW_L := "elbow.L_02"
const BONE_ELBOW_R := "elbow.R_022"
const BONE_FOREARM_L := "forearm.L_03"
const BONE_FOREARM_R := "forearm.R_023"
const BONE_HAND_L := "hand.L_04"
const BONE_HAND_R := "hand.R_024"
const BONE_CHEST := "chest_00"

var _hand_target_x := 0.32
var _hand_target_y := -0.27
var _hand_target_z := -0.56

@onready var camera: Camera3D = $CameraRig/Pitch/Camera3D
@onready var pitch_node: Node3D = $CameraRig/Pitch
@onready var view_model: Node3D = $CameraRig/Pitch/ViewModel
@onready var interact_ray: RayCast3D = $CameraRig/Pitch/InteractRay
@onready var walk_steps: AudioStreamPlayer = $WalkStepPlayer
@onready var run_steps: AudioStreamPlayer = $RunStepPlayer
@onready var swim_audio: AudioStreamPlayer = $SwimPlayer

var _surface_streams: Dictionary = {}
var _jump_stream: AudioStream
var _land_stream: AudioStream

var _arms_skeleton: Skeleton3D
var _bone_rest: Dictionary = {}
var _calibrated := false
var _calibration_frames := 0
var _anim_time := 0.0
var _stride_phase := 0.0
var _last_step_bucket := -1
var _step_armed := false
var _swim_phase := 0.0
var _state_line := "idle"
var _was_on_floor := true
var _land_dip := 0.0
var _jump_kick := 0.0
var _vm_base_position := Vector3.ZERO
var _vm_base_rotation := Vector3.ZERO
var _pos_log_timer := 0.0
var _crouch_visual := 0.0

# Pesos suaves de mezcla entre estados y balanceo por rotación de cámara.
var _walk_blend := 0.0
var _run_blend := 0.0
var _air_blend := 0.0
var _fall_blend := 0.0
var _swim_blend := 0.0
var _crouch_blend := 0.0
var _look_sway := Vector2.ZERO
var _look_sway_target := Vector2.ZERO


func _ready() -> void:
        add_to_group("player")
        var touch_controls := preload("res://scripts/touch_controls.gd").new()
        touch_controls.name = "TouchControls"
        touch_controls.player = self
        add_child(touch_controls)
        _setup_projection_targets()
        _setup_visual()
        _ensure_audio_buses()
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
        if swim_audio.stream is AudioStreamOggVorbis:
                (swim_audio.stream as AudioStreamOggVorbis).loop = true
        print("AUDIO_SETUP walk_stream=%s run_stream=%s swim_stream=%s" % [
                        "ok" if walk_steps.stream != null else "missing",
                        "ok" if run_steps.stream != null else "missing",
                        "ok" if swim_audio.stream != null else "missing"])
        _surface_streams = {
                "grass": load("res://assets/audio_ambient/steps_grass.ogg"),
                "soil": load("res://assets/audio/walk_step.ogg"),
                "rock": load("res://assets/audio_ambient/steps_rock.ogg"),
                "sand": load("res://assets/audio_ambient/steps_sand.ogg"),
                "water": load("res://assets/audio_ambient/steps_water.ogg"),
        }
        _jump_stream = load("res://assets/audio_ambient/jump.ogg")
        _land_stream = load("res://assets/audio_ambient/land.ogg")
        print("STEPS_SURFACES grass=%s soil=%s rock=%s water=%s jump=%s land=%s sand=%s" % [
                        "ok" if _surface_streams["grass"] != null else "missing",
                        "ok" if _surface_streams["soil"] != null else "missing",
                        "ok" if _surface_streams["rock"] != null else "missing",
                        "ok" if _surface_streams["water"] != null else "missing",
                        "ok" if _jump_stream != null else "missing",
                        "ok" if _land_stream != null else "missing",
                        "ok" if _surface_streams["sand"] != null else "missing"])


func _ensure_audio_buses() -> void:
        if AudioServer.get_bus_index("SFX") != -1:
                walk_steps.bus = "SFX"
                run_steps.bus = "SFX"
                swim_audio.bus = "SFX"


func _setup_visual() -> void:
        # Reutiliza el FPArms instanciado en Player.tscn (evita brazos duplicados)
        # y solo lo instancia si faltara en escena.
        var arms := view_model.get_node_or_null("FPArms") as Node3D
        if arms == null:
                var packed := load(ARMS_SCENE) as PackedScene
                if packed == null:
                        push_error("No se pudo cargar " + ARMS_SCENE)
                        return
                arms = packed.instantiate() as Node3D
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
        _apply_idle_pose()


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
        # Calcula el ancho/alto en vista considerando la relación de aspecto real
        # (X escala con half_tan_y * aspect; Y con half_tan_y).
        var method := str(RenderingServer.get_current_rendering_method())
        var vp_size := get_viewport().get_visible_rect().size if get_viewport() != null else Vector2(1280, 720)
        var aspect := vp_size.x / maxf(vp_size.y, 1.0)
        if aspect < 0.5:
                aspect = 16.0 / 9.0
        var active_fov := camera.fov if method == "gl_compatibility" else VM_FOV
        var half_tan_y := tan(deg_to_rad(active_fov) * 0.5)
        var half_tan_x := half_tan_y * aspect
        _hand_target_x = HANDS_NDC_X * HANDS_DEPTH * half_tan_x
        _hand_target_y = HANDS_NDC_Y * HANDS_DEPTH * half_tan_y
        _hand_target_z = -HANDS_DEPTH
        print("VM_PROJECTION renderer=%s hand_target=%.3f,%.3f,%.3f ndc=%.2f,%.2f aspect=%.2f" % [
                        method, _hand_target_x, _hand_target_y, _hand_target_z,
                        HANDS_NDC_X, HANDS_NDC_Y, aspect])


func _apply_idle_pose() -> void:
        if _arms_skeleton == null or _bone_rest.is_empty():
                return
        _bone_euler(BONE_CHEST, 0.0, 0.0, 0.0)
        _bone_euler(BONE_ARM_L, 0.26, 0.0, -0.08)
        _bone_euler(BONE_ARM_R, 0.26, 0.0, 0.08)
        _bone_euler(BONE_ELBOW_L, -0.58, 0.0, 0.0)
        _bone_euler(BONE_ELBOW_R, -0.58, 0.0, 0.0)
        _bone_euler(BONE_FOREARM_L, 0.0, 0.34, 0.0)
        _bone_euler(BONE_FOREARM_R, 0.0, -0.34, 0.0)
        _bone_euler(BONE_HAND_L, 0.08, 0.0, 0.0)
        _bone_euler(BONE_HAND_R, 0.08, 0.0, 0.0)


func _calibrate_viewmodel() -> void:
        if _arms_skeleton == null:
                return
        _apply_idle_pose()
        _arms_skeleton.force_update_all_bone_transforms()
        view_model.position = Vector3.ZERO
        view_model.rotation = Vector3.ZERO
        view_model.scale = Vector3.ONE
        _setup_projection_targets()
        var idx_l := _arms_skeleton.find_bone(BONE_HAND_L)
        var idx_r := _arms_skeleton.find_bone(BONE_HAND_R)
        if idx_l < 0 or idx_r < 0:
                push_error("Calibración sin huesos de mano")
                return
        var inv := view_model.global_transform.affine_inverse()
        var hand_l := (inv * (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_l))).origin
        var hand_r := (inv * (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_r))).origin
        var separation := absf(hand_l.x - hand_r.x)
        if separation < 0.02:
                separation = 0.02
        var target_separation := _hand_target_x * 2.0
        var scale := clampf(target_separation / separation, 0.25, 2.5)
        view_model.scale = Vector3.ONE * scale
        var needs_flip := (hand_l.z + hand_r.z) * 0.5 > 0.0
        if needs_flip:
                view_model.rotation.y = PI
        var mid := (hand_l + hand_r) * 0.5 * scale
        if needs_flip:
                mid.x = -mid.x
                mid.z = -mid.z
        var target_mid := Vector3(0.0, _hand_target_y, _hand_target_z)
        view_model.position = target_mid - mid
        _vm_base_position = view_model.position
        _vm_base_rotation = view_model.rotation
        _calibrated = true
        view_model.visible = get_viewport().get_camera_3d() == camera
        var wrist_l := (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_l)).origin
        var wrist_r := (_arms_skeleton.global_transform
                        * _arms_skeleton.get_bone_global_pose(idx_r)).origin
        var vp_size := view_model.get_viewport().get_visible_rect().size
        var px_l := camera.unproject_position(wrist_l)
        var px_r := camera.unproject_position(wrist_r)
        print("VM_CALIBRATED scale=%.3f sep=%.3f pos=%.2f,%.2f,%.2f flip=%s hands_ndc=%.2f,%.2f wrists_px=%.2f,%.2f|%.2f,%.2f (%.2f,%.2f|%.2f,%.2f frac)" % [
                        scale, separation, view_model.position.x,
                        view_model.position.y, view_model.position.z,
                        "true" if needs_flip else "false",
                        HANDS_NDC_X, HANDS_NDC_Y,
                        px_l.x, px_l.y, px_r.x, px_r.y,
                        px_l.x / maxf(vp_size.x, 1.0), px_l.y / maxf(vp_size.y, 1.0),
                        px_r.x / maxf(vp_size.x, 1.0), px_r.y / maxf(vp_size.y, 1.0)])


# ------------------------------------------------------- animación procedural
func _smooth(rate: float, delta: float) -> float:
        return 1.0 - exp(-rate * clampf(delta, 0.0, 0.25))


func _bone_euler(bone_name: String, rx: float, ry: float, rz: float) -> void:
        if _arms_skeleton == null or not _bone_rest.has(bone_name):
                return
        var entry: Dictionary = _bone_rest[bone_name]
        var idx: int = int(entry["idx"])
        var rest: Quaternion = entry["rot"]
        var q := Quaternion.from_euler(Vector3(rx, ry, rz))
        _arms_skeleton.set_bone_pose_rotation(idx, rest * q)


func _update_procedural_animation(delta: float) -> void:
        if _arms_skeleton == null or not _calibrated:
                return
        _anim_time += delta

        # Transiciones suaves entre estados (sin saltos bruscos).
        var is_walk := _state_line == "walk"
        var is_run := _state_line == "run"
        var is_air := _state_line == "jump" or _state_line == "fall"
        var is_fall := _state_line == "fall"
        var is_swim := _state_line == "swim"
        _walk_blend = lerpf(_walk_blend, 1.0 if is_walk else 0.0, _smooth(10.0, delta))
        _run_blend = lerpf(_run_blend, 1.0 if is_run else 0.0, _smooth(10.0, delta))
        _air_blend = lerpf(_air_blend, 1.0 if is_air else 0.0, _smooth(12.0, delta))
        _fall_blend = lerpf(_fall_blend, 1.0 if is_fall else 0.0, _smooth(8.0, delta))
        _swim_blend = lerpf(_swim_blend, 1.0 if is_swim else 0.0, _smooth(8.0, delta))
        _crouch_blend = lerpf(_crouch_blend, 1.0 if crouching else 0.0, _smooth(10.0, delta))

        # Respiración natural base (siempre presente, suavizada al correr).
        var breath_amp := lerpf(1.0, 0.35, _run_blend)
        var breath := sin(_anim_time * 2.2) * 0.025 * breath_amp
        var idle_drift := sin(_anim_time * 1.1) * 0.015

        # Postura base atlética FPS: hombros ligeramente relajados abajo y abiertos,
        # codos flexionados hacia arriba, antebrazos pronados hacia adentro para
        # que las palmas no queden planas ni los brazos rígidos hacia el centro.
        var arm_lx := 0.26 + breath * 0.40
        var arm_rx := 0.26 + breath * 0.40
        var arm_ly := idle_drift
        var arm_ry := -idle_drift
        var arm_lz := -0.08
        var arm_rz := 0.08

        var elbow_lx := -0.58 - breath * 0.30
        var elbow_rx := -0.58 - breath * 0.30
        var forearm_lx := 0.0
        var forearm_rx := 0.0
        var forearm_ly := 0.34
        var forearm_ry := -0.34
        var hand_lx := 0.08 + breath * 0.25
        var hand_rx := 0.08 + breath * 0.25
        var chest_x := breath

        # Caminar: balanceo cruzado ligado EXACTAMENTE a _stride_phase.
        if _walk_blend > 0.005:
                var sw := sin(_stride_phase)
                var cw := cos(_stride_phase)
                arm_lx += sw * 0.14 * _walk_blend
                arm_rx -= sw * 0.14 * _walk_blend
                elbow_lx += (-maxf(sw, 0.0) * 0.12 + 0.03 * cw) * _walk_blend
                elbow_rx += (-maxf(-sw, 0.0) * 0.12 - 0.03 * cw) * _walk_blend
                forearm_ly += cw * 0.05 * _walk_blend
                forearm_ry += cw * 0.05 * _walk_blend
                hand_lx += sw * 0.06 * _walk_blend
                hand_rx -= sw * 0.06 * _walk_blend

        # Correr: braceo atlético más cerrado y enérgico (sin invadir el centro).
        if _run_blend > 0.005:
                var sr := sin(_stride_phase)
                var cr := cos(_stride_phase)
                arm_lx += (-0.04 + sr * 0.18) * _run_blend
                arm_rx += (-0.04 - sr * 0.18) * _run_blend
                arm_lz -= 0.03 * _run_blend
                arm_rz += 0.03 * _run_blend
                elbow_lx += (-0.14 - maxf(sr, 0.0) * 0.14 + cr * 0.04) * _run_blend
                elbow_rx += (-0.14 - maxf(-sr, 0.0) * 0.14 - cr * 0.04) * _run_blend
                forearm_lx -= 0.06 * _run_blend
                forearm_rx -= 0.06 * _run_blend
                forearm_ly += (0.06 + cr * 0.05) * _run_blend
                forearm_ry += (-0.06 + cr * 0.05) * _run_blend
                hand_lx += sr * 0.08 * _run_blend
                hand_rx -= sr * 0.08 * _run_blend
                chest_x -= 0.04 * _run_blend

        # Salto y caída: brazos se elevan y abren por equilibrio.
        if _air_blend > 0.005:
                var jump_part := _air_blend * (1.0 - _fall_blend)
                var fall_part := _air_blend * _fall_blend
                arm_lx += (-0.22 * jump_part - 0.12 * fall_part)
                arm_rx += (-0.22 * jump_part - 0.12 * fall_part)
                arm_lz -= (0.14 * jump_part + 0.18 * fall_part)
                arm_rz += (0.14 * jump_part + 0.18 * fall_part)
                elbow_lx += (-0.14 * jump_part - 0.08 * fall_part)
                elbow_rx += (-0.14 * jump_part - 0.08 * fall_part)

        # Nado: brazada rítmica alternada con giro de antebrazo en agua.
        if _swim_blend > 0.005:
                var hspeed := Vector2(velocity.x, velocity.z).length()
                var swim_rate := 1.0 + clampf(hspeed / swim_speed, 0.0, 1.0) * 1.4
                _swim_phase += delta * TAU * 0.55 * swim_rate
                var sl := sin(_swim_phase)
                var sr_w := sin(_swim_phase + PI)
                var cl := cos(_swim_phase)
                var cr_w := cos(_swim_phase + PI)
                arm_lx += (-0.12 + sl * 0.24) * _swim_blend
                arm_rx += (-0.12 + sr_w * 0.24) * _swim_blend
                arm_lz -= (0.12 + maxf(cl, 0.0) * 0.18) * _swim_blend
                arm_rz += (0.12 + maxf(cr_w, 0.0) * 0.18) * _swim_blend
                elbow_lx += (-0.14 - maxf(-sl, 0.0) * 0.18) * _swim_blend
                elbow_rx += (-0.14 - maxf(-sr_w, 0.0) * 0.18) * _swim_blend
                hand_lx += cl * 0.14 * _swim_blend
                hand_rx += cr_w * 0.14 * _swim_blend

        # Agacharse: postura recogida y estable.
        if _crouch_blend > 0.005:
                arm_lx += 0.06 * _crouch_blend
                arm_rx += 0.06 * _crouch_blend
                elbow_lx -= 0.12 * _crouch_blend
                elbow_rx -= 0.12 * _crouch_blend
                arm_lz += 0.04 * _crouch_blend
                arm_rz -= 0.04 * _crouch_blend

        # Absorción de impacto al aterrizar (sincronizada con _land_dip y sonido).
        if _land_dip > 0.001:
                arm_lx += _land_dip * 0.22
                arm_rx += _land_dip * 0.22
                elbow_lx -= _land_dip * 0.30
                elbow_rx -= _land_dip * 0.30

        _bone_euler(BONE_CHEST, chest_x, 0.0, 0.0)
        _bone_euler(BONE_ARM_L, arm_lx, arm_ly, arm_lz)
        _bone_euler(BONE_ARM_R, arm_rx, arm_ry, arm_rz)
        _bone_euler(BONE_ELBOW_L, elbow_lx, 0.0, 0.0)
        _bone_euler(BONE_ELBOW_R, elbow_rx, 0.0, 0.0)
        _bone_euler(BONE_FOREARM_L, forearm_lx, forearm_ly, 0.0)
        _bone_euler(BONE_FOREARM_R, forearm_rx, forearm_ry, 0.0)
        _bone_euler(BONE_HAND_L, hand_lx, 0.0, 0.0)
        _bone_euler(BONE_HAND_R, hand_rx, 0.0, 0.0)


# ---------------------------------------------------------------- bucles
func _process(delta: float) -> void:
        if not _calibrated:
                _apply_idle_pose()
                _calibration_frames += 1
                if _calibration_frames >= 2:
                        _calibrate_viewmodel()
                else:
                        view_model.visible = false
                        return
        view_model.visible = get_viewport().get_camera_3d() == camera

        # Inercia suave al girar la cámara (look sway).
        var dt := clampf(delta, 0.0, 0.25)
        _look_sway_target = _look_sway_target.lerp(Vector2.ZERO, _smooth(9.0, dt))
        _look_sway = _look_sway.lerp(_look_sway_target, _smooth(14.0, dt))

        var hspeed := Vector2(velocity.x, velocity.z).length()
        var bob_offset := Vector3.ZERO
        var bob_roll := 0.0

        if not swim_state and is_on_floor() and hspeed > 0.35:
                var move_factor := clampf(hspeed / run_speed, 0.25, 1.0)
                var amp_x := lerpf(0.011, 0.022, _run_blend) * move_factor
                var amp_y := lerpf(0.013, 0.026, _run_blend) * move_factor
                # Misma fase _stride_phase que dispara los pasos:
                # en PI/2, 3*PI/2 el bob toca su punto más bajo junto con el audio.
                bob_offset.x = cos(_stride_phase) * amp_x
                bob_offset.y = -absf(sin(_stride_phase)) * amp_y
                bob_offset.z = -absf(cos(_stride_phase)) * amp_y * 0.4
                bob_roll = cos(_stride_phase) * lerpf(0.012, 0.024, _run_blend)
        elif swim_state:
                bob_offset.y = sin(_swim_phase * 2.0) * 0.014
                bob_offset.x = cos(_swim_phase) * 0.014
        else:
                bob_offset.y = sin(_anim_time * 2.2) * 0.004

        # Caída de agacharse + aterrizaje + impulso de salto.
        if _land_dip > 0.0:
                _land_dip = maxf(_land_dip - dt * 2.8, 0.0)
        if _jump_kick > 0.0:
                _jump_kick = maxf(_jump_kick - dt * 3.4, 0.0)

        var crouch_drop := _crouch_blend * -0.025
        var sway_pos := Vector3(-_look_sway.x * 0.028, _look_sway.y * 0.022, 0.0)
        var target_pos := _vm_base() + bob_offset + sway_pos + Vector3(
                        0.0, crouch_drop - _land_dip * 0.11 + _jump_kick * 0.045, 0.0)
        view_model.position = view_model.position.lerp(target_pos, _smooth(16.0, dt))

        var strafe_tilt := -input_dir.x * 0.025
        var target_rot := _vm_base_rotation + Vector3(
                        -_look_sway.y * 0.06 - _land_dip * 0.12 + _jump_kick * 0.08,
                        _look_sway.x * 0.07,
                        bob_roll + strafe_tilt - _look_sway.x * 0.05)
        view_model.rotation = Vector3(
                        lerpf(view_model.rotation.x, target_rot.x, _smooth(14.0, dt)),
                        lerpf(view_model.rotation.y, target_rot.y, _smooth(14.0, dt)),
                        lerpf(view_model.rotation.z, target_rot.z, _smooth(14.0, dt)))

        # Modulación sutil del audio de nado sincronizada con la brazada.
        if swim_state and swim_audio.playing:
                var hspeed_swim := Vector2(velocity.x, velocity.z).length()
                var stroke_pulse := 0.5 + 0.5 * absf(sin(_swim_phase))
                var swim_move := clampf(hspeed_swim / swim_speed, 0.0, 1.0)
                swim_audio.volume_db = lerpf(-9.0, -3.5, swim_move * stroke_pulse)
                swim_audio.pitch_scale = lerpf(0.95, 1.08, swim_move * stroke_pulse)

        _update_procedural_animation(dt)


func _vm_base() -> Vector3:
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
                velocity.x = lerpf(velocity.x, dir.x * speed, _smooth(4.0, delta))
                velocity.z = lerpf(velocity.z, dir.z * speed, _smooth(4.0, delta))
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
        _crouch_visual = lerpf(_crouch_visual, target_visual, _smooth(10.0, delta))
        pitch_node.position.y = lerpf(eye_height, eye_height_crouch, _crouch_visual)
        var target_height := 1.20 if crouching else 1.75
        if not is_equal_approx(capsule.height, target_height) and is_on_floor():
                capsule.height = target_height
                shape.position.y = target_height * 0.5


func _is_running() -> bool:
        return input_dir.length() >= 0.8 or (force_run and input_dir.length() > 0.1)


func _update_animation() -> void:
        if swim_state:
                _state_line = "swim"
        elif not is_on_floor():
                _state_line = "fall" if velocity.y < -0.5 else "jump"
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
        # Superficie para pasos por material (sincronizada con terrain_splat.gdshader).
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
        if ground < 2.35 and ground > SEA_LEVEL - 0.35 and slope < 26.0:
                surface_type = "sand"
                return
        if slope > 28.0:
                surface_type = "rock"
                return
        var x := global_position.x
        var z := global_position.z
        var patch := 0.5 + 0.25 * sin(x * 0.13 + sin(z * 0.09) * 1.6) \
                        + 0.25 * cos(z * 0.11 - cos(x * 0.08) * 1.4)
        if patch > 0.62:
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
                _step_armed = false
                return
        var hspeed := Vector2(velocity.x, velocity.z).length()
        var moving := is_on_floor() and hspeed > 0.5 and input_dir.length() > 0.05
        if not moving:
                _step_armed = false
                _stride_phase = lerpf(_stride_phase, roundf(_stride_phase / PI) * PI, _smooth(8.0, delta))
                _last_step_bucket = int(floor((_stride_phase + PI * 0.5) / PI))
                return

        var running := _is_running() and not crouching
        var interval := CROUCH_STEP_INTERVAL if crouching else (RUN_STEP_INTERVAL if running else WALK_STEP_INTERVAL)
        if not _step_armed:
                # Arranca cerca del apoyo del primer paso para que se sincronice de inmediato.
                _step_armed = true
                _stride_phase = PI * 0.42
                _last_step_bucket = int(floor((_stride_phase + PI * 0.5) / PI))

        _stride_phase += delta * (PI / interval)
        var bucket := int(floor((_stride_phase + PI * 0.5) / PI))
        if bucket == _last_step_bucket:
                return
        _last_step_bucket = bucket

        var surface_stream: AudioStream = _surface_streams.get(surface_type,
                        _surface_streams["grass"])
        var foot_alt := 1.0 if (bucket % 2 == 0) else 0.96
        if running:
                var pitch := 1.22 * foot_alt
                run_steps.stream = surface_stream
                run_steps.pitch_scale = pitch
                run_steps.volume_db = -3.0
                run_steps.play()
                print("AUDIO_STEP=run speed=%.2f cadence=%.2f surface=%s pitch=%.2f" % [
                                hspeed, RUN_STEP_INTERVAL, surface_type, pitch])
        else:
                var pitch := 1.0 * foot_alt
                walk_steps.stream = surface_stream
                walk_steps.pitch_scale = pitch
                walk_steps.volume_db = -8.0 if crouching else -4.0
                walk_steps.play()
                print("AUDIO_STEP=walk speed=%.2f cadence=%.2f surface=%s pitch=%.2f" % [
                                hspeed, interval, surface_type, pitch])


func jump() -> void:
        if swim_state:
                return
        if is_on_floor():
                velocity.y = jump_velocity
                _jump_kick = 0.65
                if _jump_stream != null:
                        walk_steps.stream = _jump_stream
                        walk_steps.pitch_scale = 1.0
                        walk_steps.volume_db = -4.0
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
        _look_sway_target.x = clampf(_look_sway_target.x + yaw_delta * 8.0, -1.0, 1.0)
        _look_sway_target.y = clampf(_look_sway_target.y + pitch_delta * 8.0, -1.0, 1.0)
