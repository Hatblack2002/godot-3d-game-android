extends Control
const BUILD_VERSION := "0.6.0"
var diagnostics_label: Label
var _fps_samples: Array = []  # [tiempo, fps]

func _ready() -> void:
        mouse_filter = Control.MOUSE_FILTER_IGNORE
        var panel := PanelContainer.new()
        panel.position = Vector2(14, 14)
        panel.custom_minimum_size = Vector2(300, 0)
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.025, 0.035, 0.045, 0.82)
        style.set_corner_radius_all(12)
        style.content_margin_left = 16
        style.content_margin_right = 16
        style.content_margin_top = 12
        style.content_margin_bottom = 12
        panel.add_theme_stylebox_override("panel", style)
        add_child(panel)
        var layout := VBoxContainer.new()
        layout.add_theme_constant_override("separation", 5)
        panel.add_child(layout)
        var heading := Label.new()
        heading.text = "VALLE ABIERTO  /  FASE 2"
        heading.add_theme_font_size_override("font_size", 17)
        heading.add_theme_color_override("font_color", Color(1.0, 0.58, 0.18))
        layout.add_child(heading)
        diagnostics_label = Label.new()
        diagnostics_label.add_theme_font_size_override("font_size", 14)
        diagnostics_label.add_theme_color_override("font_color", Color(0.9, 0.93, 0.97))
        layout.add_child(diagnostics_label)
        _update_diagnostics()
        set_process(true)

func _process(_delta: float) -> void:
        _update_diagnostics()

func _moving_average_fps() -> float:
        # Media móvil de 5 s (orden técnica punto 3): muestra y descarta
        # muestras con más de 5 s de antigüedad.
        var now := Time.get_ticks_msec() / 1000.0
        var fps := float(Engine.get_frames_per_second())
        if fps > 0.0:
                _fps_samples.append([now, fps])
        while not _fps_samples.is_empty() and now - _fps_samples[0][0] > 5.0:
                _fps_samples.pop_front()
        if _fps_samples.is_empty():
                return 0.0
        var total := 0.0
        for sample in _fps_samples:
                total += sample[1]
        return total / _fps_samples.size()

func _update_diagnostics() -> void:
        if diagnostics_label == null:
                return
        # Memoria REAL (orden tecnica COMPLETA, punto 5): OS.get_static_memory_usage()
        # corrige el MEM: 0.0 MB (el monitor de memoria estatica del motor
        # reporta 0 en el build exportado de Android).
        var memory_mb := float(OS.get_static_memory_usage()) / 1048576.0
        # ORDEN 0.4: mapa real (1 km), estado del jugador y profundidad del agua.
        var player := get_tree().get_first_node_in_group("player")
        var state_line := ""
        if player != null:
                var state := str(player.get("_state_line"))
                var depth := float(player.get("water_depth"))
                state_line = "\nESTADO: %s" % state.to_upper()
                if depth > 0.05:
                        state_line += "   AGUA: %.1f m" % depth
        diagnostics_label.text = "FPS: %d   MEDIA 5s: %.0f   MEM: %.1f MB\nBUILD: %s   MAPA: 1.0 x 1.0 km + oceano%s" % [
                Engine.get_frames_per_second(), _moving_average_fps(), memory_mb,
                BUILD_VERSION, state_line]
