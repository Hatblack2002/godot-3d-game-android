# ORDEN 0.7 punto 6 — control táctil REHECHO: joystick FLOTANTE con zona
# muerta, mirar arrastrando con SENSIBILIDAD AJUSTABLE, multitoque real
# (mover y mirar a la vez sin pérdida de entrada), botones de saltar, correr,
# agacharse e interactuar, y SIN toques fantasma.
#
# Claves del diseño:
# - TODO el input se procesa en _input() de la capa (NO gui_input por control):
#   en móvil, cuando un dedo se desliza fuera de un Control, el evento de
#   release puede no llegar a su gui_input y el joystick quedaba "pegado"
#   (toque fantasma). Aquí cada estado va ligado a un INDEX de dedo y se
#   limpia en pressed=false Y canceled de ese índice.
# - El joystick FLOTANTE: la base aparece DONDE toque dentro de la mitad
#   izquierda (por debajo de la barra superior); zona muerta del 14% del
#   radio, rampa suave hasta el borde.
# - Mirar: cualquier arrastre que empiece en la mitad derecha fuera de
#   botones; sensibilidad configurable en el panel AJUSTES (persistente en
#   user://settings.cfg).
# - Botones propios por rectángulo (dibujados con _draw, no Button): cada
#   uno lleva su índice de dedo; CORRER es mantener, AGACHARSE es alternar.
# - Pantalla de CRÉDITOS con las licencias reales (fp_arms CC-BY 4.0 de
#   DJMaasen + CC0 del resto), exigida por el punto 2.
extends CanvasLayer

var player: CharacterBody3D
var look_sensitivity := 0.008
var joystick_dead_zone := 0.14   # fracción del radio (zona muerta)

var _joy_index := -1
var _joy_center := Vector2.ZERO   # centro FLOTANTE (donde se tocó)
var _joy_radius := 62.0
var _joy_value := Vector2.ZERO
var _joy_knob := Vector2.ZERO
var _joy_active := false

var _look_index := -1
var _look_last := Vector2.ZERO

var _settings_panel: PanelContainer
var _credits_panel: PanelContainer
var _sensitivity_slider: HSlider
var _sensitivity_value_label: Label

# Botones rectangulares propios: id, rect global, estado.
var _buttons: Array = []   # {id, rect, index, pressed, toggle, on}
var _saved := false
var _map_texture: ImageTexture
var _map_expanded := false
const MAP_SIZE := 192
const MAP_WORLD_SIZE := 1000.0
const SETTINGS_PATH := "user://settings.cfg"

const CREDITS_TEXT := """CRÉDITOS DE ASSETS

Brazos en primera persona — "FP arms" de DJMaasen
  Licencia: CC-BY 4.0 (Creative Commons Attribution 4.0)
  https://sketchfab.com/3d-models/fp-arms-06ee1407117d4e5ab343becb4ee44bb6
  (obligatoria la atribución al autor: Gracias DJMaasen)

Vegetación y prototipos — Quaternius "Stylized Nature MegaKit"
  Licencia: CC0 1.0 Universal — https://quaternius.com

Ciervos animados — Quaternius "Ultimate Animated Animals"
  Licencia: CC0 1.0 Universal — https://quaternius.com

Aves — CodePawl "Pixel Atlas GLB"
  Licencia: CC0 1.0 Universal

Cabaña (paredes/piso/puerta/techo/props) — KayKit "Dungeon"
Mobiliario — KayKit "Furniture"
  Licencia: CC0 1.0 Universal — https://kaylousberg.com

Texturas de terreno — ambientCG (Grass001, Ground048, Ground080,
  Ground037, Ground014, Rock063) — Licencia: CC0 1.0 Universal
  https://ambientcg.com

Audio ambiental (CC0 1.0, OpenGameArt):
  Viento "wind woosh loop" — SketchMan3
  Aves "bird chirping sounds" — syncopika
  Grillos "crickets ambient loopable" — Wolfgang_
  Olas "alkaibeach wave 01" — jasinski
  Pasos "Fantozzi's Footsteps (Grass/Sand & Stone)" — Fantozzi
  Salto "woosh4" — Kenney Foley Sounds (kenney.nl, CC0)

Pasos y agua — OpenGameArt "Footsteps" (GboxMikeFozzy) y
  "40 CC0 water / splash / slime SFX" — Licencia: CC0 1.0 Universal

Motor: Godot Engine 4.8 — godotengine.org
"""


func _ready() -> void:
        layer = 10
        _load_settings()
        _build_buttons()
        _build_settings_panel()
        _build_credits_panel()
        call_deferred("_build_map_texture")


# ------------------------------------------------------------- settings
func _load_settings() -> void:
        var config := ConfigFile.new()
        if config.load(SETTINGS_PATH) == OK:
                look_sensitivity = float(config.get_value("look", "sensitivity", 0.008))
        look_sensitivity = clampf(look_sensitivity, 0.003, 0.020)

func _save_settings() -> void:
        var config := ConfigFile.new()
        config.set_value("look", "sensitivity", look_sensitivity)
        config.save(SETTINGS_PATH)


# ------------------------------------------------------------- build UI
func _btn_rect(id: String) -> Rect2:
        var viewport := _viewport_size()
        # Coordenadas ancladas al borde: computadas desde el tamaño real.
        match id:
                "jump":
                        return Rect2(viewport.x - 196, viewport.y - 140, 160, 84)
                "run":
                        return Rect2(viewport.x - 196, viewport.y - 236, 160, 84)
                "crouch":
                        return Rect2(viewport.x - 300, viewport.y - 140, 96, 84)
                "interact":
                        return Rect2(viewport.x - 300, viewport.y - 236, 96, 84)
                "settings":
                        return Rect2(18, 18, 92, 42)
                "credits":
                        return Rect2(118, 18, 92, 42)
                "map":
                        var map_size := minf(154.0, viewport.y * 0.235)
                        return Rect2(viewport.x - map_size - 18.0, 18.0, map_size, map_size)
        return Rect2()

func _viewport_size() -> Vector2:
        var node := get_viewport()
        return Vector2(node.get_visible_rect().size) if node != null else Vector2(1280, 720)

func _build_buttons() -> void:
        _buttons = []
        for id in ["jump", "run", "crouch", "interact", "settings", "credits", "map"]:
                _buttons.append({
                        "id": id,
                        "rect": _btn_rect(id),
                        "index": -1,
                        "pressed": false,
                        "on": false,
                })
        var draw_layer := Control.new()
        draw_layer.name = "TouchUILayer"
        draw_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
        draw_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
        draw_layer.draw.connect(_draw_ui)
        add_child(draw_layer)
        # Re-dibujo continuo (knob, botones pulsados).
        var timer := Timer.new()
        timer.wait_time = 0.05
        timer.autostart = true
        timer.timeout.connect(func () -> void: draw_layer.queue_redraw())
        add_child(timer)

func _build_map_texture() -> void:
        var world := get_tree().get_first_node_in_group("world")
        var waits := 0
        var heights: PackedFloat32Array = world.get("height_grid") if world != null else PackedFloat32Array()
        while (world == null or heights.size() < 2) and waits < 240:
                await get_tree().process_frame
                world = get_tree().get_first_node_in_group("world")
                heights = world.get("height_grid") if world != null else PackedFloat32Array()
                waits += 1
        if world == null or not world.has_method("height_at"):
                push_error("MAP_BUILD: no se encontro el terreno real")
                return
        var image := Image.create(MAP_SIZE, MAP_SIZE, false, Image.FORMAT_RGBA8)
        for py in range(MAP_SIZE):
                var wz := (float(py) / float(MAP_SIZE - 1) - 0.5) * MAP_WORLD_SIZE
                for px in range(MAP_SIZE):
                        var wx := (float(px) / float(MAP_SIZE - 1) - 0.5) * MAP_WORLD_SIZE
                        var h: float = world.call("height_at", wx, wz)
                        var slope: float = world.call("slope_angle_deg", wx, wz)
                        var color := Color(0.12, 0.30, 0.43)
                        if h >= 0.0 and h < 2.1:
                                color = Color(0.70, 0.61, 0.40)
                        elif slope >= 28.0 or h >= 22.0:
                                color = Color(0.43, 0.45, 0.44)
                        elif h >= 9.0:
                                color = Color(0.39, 0.43, 0.29)
                        else:
                                color = Color(0.27, 0.43, 0.27)
                        # Curvas de nivel cada 5 m para leer lomas y montanas.
                        var contour := fposmod(absf(h), 5.0)
                        if contour < 0.16 or contour > 4.84:
                                color = color.darkened(0.22)
                        var nx := (float(px) / float(MAP_SIZE - 1) - 0.5) * 2.0
                        var ny := (float(py) / float(MAP_SIZE - 1) - 0.5) * 2.0
                        if Vector2(nx, ny).length() > 0.985:
                                color.a = 0.0
                        image.set_pixel(px, py, color)
        _map_texture = ImageTexture.create_from_image(image)
        print("TOUCH_MAP_READY size=%dx%d world=%.0fm heights=real_grid contours=5m" % [
                MAP_SIZE, MAP_SIZE, MAP_WORLD_SIZE])


func _draw_map(canvas: Control) -> void:
        var viewport := _viewport_size()
        var rect: Rect2
        if _map_expanded:
                var map_size := minf(minf(viewport.x, viewport.y) * 0.78, 560.0)
                rect = Rect2((viewport - Vector2.ONE * map_size) * 0.5,
                        Vector2.ONE * map_size)
                canvas.draw_rect(Rect2(Vector2.ZERO, viewport), Color(0.015, 0.025, 0.035, 0.88), true)
        else:
                var map_size := minf(154.0, viewport.y * 0.235)
                rect = Rect2(viewport.x - map_size - 18.0, 18.0, map_size, map_size)
        canvas.draw_circle(rect.get_center(), rect.size.x * 0.52, Color(0.01, 0.025, 0.035, 0.78))
        if _map_texture != null:
                canvas.draw_texture_rect(_map_texture, rect, false)
        else:
                canvas.draw_arc(rect.get_center(), rect.size.x * 0.46, 0.0, TAU, 48,
                        Color(0.85, 0.9, 0.95, 0.65), 3.0, true)
        canvas.draw_arc(rect.get_center(), rect.size.x * 0.49, 0.0, TAU, 64,
                Color(0.9, 0.94, 0.98, 0.88), 2.0, true)
        var north_font := ThemeDB.fallback_font
        canvas.draw_string(north_font, rect.position + Vector2(rect.size.x * 0.5 - 5.0, 16.0),
                "N", HORIZONTAL_ALIGNMENT_CENTER, -1, 14, Color(1.0, 1.0, 1.0, 0.95))
        if player != null:
                var world_pos := player.global_position
                var map_pos := Vector2(
                        rect.position.x + clampf((world_pos.x / MAP_WORLD_SIZE) + 0.5, 0.0, 1.0) * rect.size.x,
                        rect.position.y + clampf((world_pos.z / MAP_WORLD_SIZE) + 0.5, 0.0, 1.0) * rect.size.y)
                var forward := Vector2(-sin(player.rotation.y), -cos(player.rotation.y))
                var side := Vector2(-forward.y, forward.x)
                var tip := map_pos + forward * (rect.size.x * 0.075)
                var left := map_pos - forward * (rect.size.x * 0.045) + side * (rect.size.x * 0.035)
                var right := map_pos - forward * (rect.size.x * 0.045) - side * (rect.size.x * 0.035)
                canvas.draw_colored_polygon(PackedVector2Array([tip, left, right]),
                        Color(1.0, 0.76, 0.22, 1.0))
                canvas.draw_circle(map_pos, maxf(3.0, rect.size.x * 0.018),
                        Color(1.0, 0.96, 0.82, 1.0))
        if _map_expanded:
                canvas.draw_string(north_font, rect.position + Vector2(12.0, rect.size.y + 28.0),
                        "MAPA DEL TERRENO  •  1 km × 1 km  •  Toca para cerrar",
                        HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.95, 0.97, 1.0, 0.95))


func _build_settings_panel() -> void:
        var center := CenterContainer.new()
        center.name = "SettingsCenter"
        center.set_anchors_preset(Control.PRESET_FULL_RECT)
        center.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(center)
        _settings_panel = PanelContainer.new()
        _settings_panel.name = "SettingsPanel"
        _settings_panel.custom_minimum_size = Vector2(420, 150)
        _settings_panel.visible = false
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.02, 0.04, 0.06, 0.92)
        style.set_corner_radius_all(14)
        style.content_margin_left = 20
        style.content_margin_right = 20
        style.content_margin_top = 16
        style.content_margin_bottom = 16
        _settings_panel.add_theme_stylebox_override("panel", style)
        var vbox := VBoxContainer.new()
        vbox.add_theme_constant_override("separation", 10)
        _settings_panel.add_child(vbox)
        var title := Label.new()
        title.text = "AJUSTES"
        title.add_theme_font_size_override("font_size", 20)
        vbox.add_child(title)
        var row := HBoxContainer.new()
        vbox.add_child(row)
        var label := Label.new()
        label.text = "Sensibilidad de la cámara"
        label.add_theme_font_size_override("font_size", 15)
        row.add_child(label)
        _sensitivity_value_label = Label.new()
        _sensitivity_value_label.add_theme_font_size_override("font_size", 15)
        _sensitivity_value_label.custom_minimum_size = Vector2(64, 0)
        row.add_child(_sensitivity_value_label)
        _sensitivity_slider = HSlider.new()
        _sensitivity_slider.min_value = 0.003
        _sensitivity_slider.max_value = 0.020
        _sensitivity_slider.step = 0.001
        _sensitivity_slider.value = look_sensitivity
        _sensitivity_slider.custom_minimum_size = Vector2(380, 24)
        _sensitivity_slider.value_changed.connect(_on_sensitivity_changed)
        vbox.add_child(_sensitivity_slider)
        var close := Button.new()
        close.text = "CERRAR"
        close.pressed.connect(func () -> void: _settings_panel.visible = false)
        vbox.add_child(close)
        center.add_child(_settings_panel)
        _update_sensitivity_label()

func _on_sensitivity_changed(value: float) -> void:
        look_sensitivity = value
        _update_sensitivity_label()
        _save_settings()

func _update_sensitivity_label() -> void:
        if _sensitivity_value_label != null:
                _sensitivity_value_label.text = "%.3f" % look_sensitivity

func _build_credits_panel() -> void:
        var center := CenterContainer.new()
        center.name = "CreditsCenter"
        center.set_anchors_preset(Control.PRESET_FULL_RECT)
        center.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(center)
        _credits_panel = PanelContainer.new()
        _credits_panel.name = "CreditsPanel"
        _credits_panel.custom_minimum_size = Vector2(620, 480)
        _credits_panel.visible = false
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.02, 0.04, 0.06, 0.94)
        style.set_corner_radius_all(14)
        style.content_margin_left = 20
        style.content_margin_right = 20
        style.content_margin_top = 16
        style.content_margin_bottom = 16
        _credits_panel.add_theme_stylebox_override("panel", style)
        var vbox := VBoxContainer.new()
        _credits_panel.add_child(vbox)
        var scroll := ScrollContainer.new()
        scroll.custom_minimum_size = Vector2(580, 400)
        vbox.add_child(scroll)
        var credits_label := Label.new()
        credits_label.text = CREDITS_TEXT
        credits_label.add_theme_font_size_override("font_size", 14)
        scroll.add_child(credits_label)
        var close := Button.new()
        close.text = "CERRAR"
        close.pressed.connect(func () -> void: _credits_panel.visible = false)
        vbox.add_child(close)
        center.add_child(_credits_panel)


# ------------------------------------------------------------- input
func _input(event: InputEvent) -> void:
        if event is InputEventScreenTouch:
                _handle_touch(event as InputEventScreenTouch)
        elif event is InputEventScreenDrag:
                _handle_drag(event as InputEventScreenDrag)
        elif event is InputEventKey:
                # Fallback de teclado para pruebas en escritorio.
                _handle_keyboard(event as InputEventKey)

func _handle_touch(event: InputEventScreenTouch) -> void:
        var position := event.position
        if event.pressed:
                if _map_expanded:
                        _map_expanded = false
                        return
                var button := _button_at(position)
                if not button.is_empty():
                        button["index"] = event.index
                        button["pressed"] = true
                        _press_button(button)
                        return
                if _inside_panels(position):
                        return
                if position.x < _viewport_size().x * 0.45 and _joy_index == -1:
                        # Joystick FLOTANTE: la base nace donde se toca.
                        _joy_index = event.index
                        _joy_active = true
                        _joy_center = _clamp_joy_center(position)
                        _joy_knob = _joy_center
                        _update_joystick(_joy_center)
                elif _look_index == -1:
                        _look_index = event.index
                        _look_last = position
        else:
                # Release O cancel: el estado de ESE dedo muere sí o sí
                # (anti toque fantasma).
                var button := _button_by_index(event.index)
                if not button.is_empty():
                        if button["id"] == "run":
                                _set_run(false)
                        button["index"] = -1
                        button["pressed"] = false
                        return
                if event.index == _joy_index:
                        _joy_index = -1
                        _joy_active = false
                        _joy_value = Vector2.ZERO
                        _joy_knob = _joy_center
                        if player != null:
                                player.input_dir = Vector2.ZERO
                elif event.index == _look_index:
                        _look_index = -1

func _handle_drag(event: InputEventScreenDrag) -> void:
        var position := event.position
        var button := _button_by_index(event.index)
        if not button.is_empty():
                # Dedo salió del botón: soltarlo (sin fantasmas).
                if not button["rect"].has_point(position):
                        button["index"] = -1
                        button["pressed"] = false
                        if button["id"] == "run":
                                _set_run(false)
                return
        if event.index == _joy_index:
                _update_joystick(position)
        elif event.index == _look_index:
                var delta := position - _look_last
                _look_last = position
                if player != null:
                        player.add_camera_rotation(delta.x * look_sensitivity,
                                        delta.y * look_sensitivity)

func _handle_keyboard(_event: InputEventKey) -> void:
        # WASD + flechas (escritorio/CI); el input analógico vive en
        # player.input_dir y lo refresca Input singleton (probes lo usan).
        pass

func _button_at(position: Vector2) -> Dictionary:
        for button in _buttons:
                if (button["rect"] as Rect2).has_point(position):
                        return button
        return {}

func _button_by_index(index: int) -> Dictionary:
        for button in _buttons:
                if int(button["index"]) == index and index != -1:
                        return button
        return {}

func _inside_panels(position: Vector2) -> bool:
        for panel in [_settings_panel, _credits_panel]:
                if panel != null and panel.visible and (panel as Control).get_global_rect().has_point(position):
                        return true
        return false

func _clamp_joy_center(position: Vector2) -> Vector2:
        var viewport := _viewport_size()
        return Vector2(
                clampf(position.x, _joy_radius + 24.0, viewport.x * 0.45 - _joy_radius),
                clampf(position.y, viewport.y * 0.28, viewport.y - _joy_radius - 24.0))

func _update_joystick(position: Vector2) -> void:
        var offset := position - _joy_center
        if offset.length() > _joy_radius:
                offset = offset.normalized() * _joy_radius
        _joy_knob = _joy_center + offset
        var raw := offset / _joy_radius
        var magnitude := raw.length()
        # ZONA MUERTA: por debajo del 14% del radio, cero movimiento.
        if magnitude < joystick_dead_zone:
                _joy_value = Vector2.ZERO
        else:
                # Rampa suave desde la zona muerta hasta el borde.
                var normalized := (magnitude - joystick_dead_zone) / (1.0 - joystick_dead_zone)
                _joy_value = raw.normalized() * clampf(normalized, 0.0, 1.0)
        if player != null:
                player.input_dir = Vector2(_joy_value.x, -_joy_value.y)


# ------------------------------------------------------------- acciones
func _press_button(button: Dictionary) -> void:
        var id := String(button["id"])
        match id:
                "jump":
                        if player != null:
                                player.jump()
                "run":
                        _set_run(true)
                "crouch":
                        var now_on := not bool(button["on"])
                        button["on"] = now_on
                        if player != null:
                                player.set_crouch(now_on)
                "interact":
                        if player != null:
                                player.try_interact()
                "settings":
                        _settings_panel.visible = not _settings_panel.visible
                        if _credits_panel != null:
                                _credits_panel.visible = false
                "credits":
                        _credits_panel.visible = not _credits_panel.visible
                        if _settings_panel != null:
                                _settings_panel.visible = false
                "map":
                        _map_expanded = not _map_expanded

func _set_run(active: bool) -> void:
        if player != null:
                player.force_run = active
        for button in _buttons:
                if button["id"] == "run":
                        button["on"] = active


# ------------------------------------------------------------- dibujo
func _draw_ui() -> void:
        var layer_control := get_child(0) as Control
        if layer_control == null:
                return
        # Minimap generado directamente desde la rejilla real de alturas.
        _draw_map(layer_control)
        # Joystick flotante (solo cuando hay un dedo activo).
        if _joy_active:
                layer_control.draw_circle(_joy_center, _joy_radius + 14.0,
                                Color(0.05, 0.09, 0.13, 0.40))
                layer_control.draw_arc(_joy_center, _joy_radius + 14.0, 0.0, TAU, 48,
                                Color(0.85, 0.9, 0.95, 0.5), 2.0, true)
                # Anillo de la zona muerta.
                layer_control.draw_arc(_joy_center,
                                (_joy_radius + 14.0) * joystick_dead_zone, 0.0, TAU, 32,
                                Color(0.6, 0.75, 0.85, 0.25), 2.0, true)
                layer_control.draw_circle(_joy_knob, 30.0, Color(0.92, 0.95, 0.98, 0.75))
                layer_control.draw_circle(_joy_knob, 30.0, Color(0.1, 0.45, 0.75, 0.35))
        for button in _buttons:
                if String(button["id"]) == "map":
                        continue
                var rect := button["rect"] as Rect2
                var pressed := bool(button["pressed"])
                var toggled := bool(button["on"])
                var bg := Color(0.05, 0.09, 0.13, 0.55)
                if pressed:
                        bg = Color(0.10, 0.20, 0.30, 0.80)
                elif toggled and button["id"] in ["run", "crouch"]:
                        bg = Color(0.06, 0.16, 0.24, 0.72)
                layer_control.draw_rect(rect, bg, true)
                layer_control.draw_rect(rect, Color(0.85, 0.9, 0.95, 0.45), false, 2.0)
                var text := ""
                match String(button["id"]):
                        "jump": text = "SALTAR"
                        "run": text = "CORRER"
                        "crouch": text = "AGACHARSE"
                        "interact": text = "USAR"
                        "settings": text = "AJUSTES"
                        "credits": text = "CRÉDITOS"
                var font := ThemeDB.fallback_font
                var font_size := 22 if rect.size.x > 120 else 16
                var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
                layer_control.draw_string(font,
                                rect.position + Vector2((rect.size.x - text_size.x) * 0.5,
                                                (rect.size.y - text_size.y) * 0.5 + text_size.y * 0.78),
                                text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size,
                                Color(0.92, 0.95, 0.98, 0.9))
