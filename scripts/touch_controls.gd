# Controles táctiles (orden técnica, punto 3): CanvasLayer con
# - Joystick virtual abajo-izquierda: Control con _gui_input para
#   InputEventScreenTouch y InputEventScreenDrag; salida Vector2 limitada a
#   longitud 1.0 -> player.input_dir.
# - Mitad derecha de pantalla: arrastre para rotar la cámara (yaw + pitch
#   limitado a [-25°, 55°]).
# - Botón de salto: llama player.jump() si is_on_floor().
# El HUD con FPS real (Engine.get_frames_per_second + media móvil de 5 s)
# vive en DebugScreen (Main.tscn).
extends CanvasLayer

var player: CharacterBody3D
var _joystick: Control
var _knob_center := Vector2.ZERO
var _joy_center := Vector2.ZERO
var _joy_radius := 62.0
var _joy_value := Vector2.ZERO
var _look_touch_index := -1
var _look_last := Vector2.ZERO
var _joy_touch_index := -1


func _ready() -> void:
        layer = 5
        _build_look_zone()
        _build_joystick()
        _build_jump_button()


func _build_joystick() -> void:
        _joystick = Control.new()
        _joystick.name = "VirtualJoystick"
        # Anclado abajo-izquierda: con anchors top=1 hay que mover con OFFSETS
        # (position sería absoluto respecto al padre y saldría de pantalla).
        _joystick.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
        _joystick.offset_left = 36
        _joystick.offset_top = -206
        _joystick.offset_right = 186
        _joystick.offset_bottom = -56
        _joystick.mouse_filter = Control.MOUSE_FILTER_STOP
        _joystick.gui_input.connect(_on_joystick_input)
        _joystick.draw.connect(_draw_joystick)
        add_child(_joystick)
        _joy_center = Vector2(75, 75)


func _build_look_zone() -> void:
        var zone := Control.new()
        zone.name = "LookZone"
        zone.set_anchors_preset(Control.PRESET_FULL_RECT)
        zone.mouse_filter = Control.MOUSE_FILTER_PASS
        zone.gui_input.connect(_on_look_input)
        # La zona se crea antes que el joystick para que el joystick quede
        # ENCIMA y reciba sus eventos (STOP) sin re-añadir el nodo.
        add_child(zone)


func _build_jump_button() -> void:
        var button := Button.new()
        button.name = "JumpButton"
        button.text = "SALTAR"
        # Anclado abajo-derecha con offsets (position sería absoluto).
        button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
        button.offset_left = -196
        button.offset_top = -140
        button.offset_right = -36
        button.offset_bottom = -56
        button.add_theme_font_size_override("font_size", 22)
        button.mouse_filter = Control.MOUSE_FILTER_STOP
        button.pressed.connect(func () -> void:
                if player != null:
                        player.jump())
        add_child(button)


func _on_joystick_input(event: InputEvent) -> void:
        if event is InputEventScreenTouch:
                if event.pressed:
                        _joy_touch_index = event.index
                        _update_joystick(event.position)
                elif event.index == _joy_touch_index:
                        _joy_touch_index = -1
                        _update_joystick(_joy_center)
        elif event is InputEventScreenDrag and event.index == _joy_touch_index:
                _update_joystick(event.position)
        _joystick.queue_redraw()


func _update_joystick(local_position: Vector2) -> void:
        var offset := local_position - _joy_center
        if offset.length() > _joy_radius:
                offset = offset.normalized() * _joy_radius
        _joy_value = offset / _joy_radius
        _knob_center = _joy_center + offset
        if player != null:
                # Y del joystick (arriba = adelante) -> input en espacio local.
                player.input_dir = Vector2(_joy_value.x, -_joy_value.y)


func _on_look_input(event: InputEvent) -> void:
        if event is InputEventScreenTouch:
                if event.pressed and event.position.x > 340.0:
                        _look_touch_index = event.index
                        _look_last = event.position
                elif not event.pressed and event.index == _look_touch_index:
                        _look_touch_index = -1
        elif event is InputEventScreenDrag and event.index == _look_touch_index:
                var drag := event as InputEventScreenDrag
                var delta := drag.position - _look_last
                _look_last = drag.position
                if player != null:
                        player.add_camera_rotation(delta.x * 0.008, delta.y * 0.008)


func _draw_joystick() -> void:
        if _joystick == null:
                return
        _joystick.draw_circle(_joy_center, _joy_radius + 14.0,
                Color(0.05, 0.09, 0.13, 0.45))
        _joystick.draw_arc(_joy_center, _joy_radius + 14.0, 0.0, TAU, 48,
                Color(0.85, 0.9, 0.95, 0.5), 2.0, true)
        var knob := _knob_center if _joy_touch_index != -1 else _joy_center
        _joystick.draw_circle(knob, 34.0, Color(0.92, 0.95, 0.98, 0.75))
        _joystick.draw_circle(knob, 34.0, Color(0.1, 0.45, 0.75, 0.35))
