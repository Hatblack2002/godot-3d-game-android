extends Control
const BUILD_VERSION := "0.7.0"
var diagnostics_label: Label
var _fps_samples: Array = []  # [tiempo, fps]
var _perf_timer := 0.0
var _mem_source := "unknown"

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
        heading.text = "VALLE ABIERTO  /  ORDEN 0.7"
        heading.add_theme_font_size_override("font_size", 17)
        heading.add_theme_color_override("font_color", Color(1.0, 0.58, 0.18))
        layout.add_child(heading)
        diagnostics_label = Label.new()
        diagnostics_label.add_theme_font_size_override("font_size", 14)
        diagnostics_label.add_theme_color_override("font_color", Color(0.9, 0.93, 0.97))
        layout.add_child(diagnostics_label)
        _update_diagnostics()
        set_process(true)

func _process(delta: float) -> void:
        _update_diagnostics()
        # ORDEN 0.7 punto 4: PERF cada 2 s (draw calls, primitivas, objetos).
        # En llvmpipe el FPS es inválido, PERO draw calls y primitivas son
        # válidos y comparables (mismas cifras que verá el móvil).
        _perf_timer += delta
        if _perf_timer >= 2.0:
                _perf_timer = 0.0
                # Performance.get_monitor: los contadores RENDER_* existen en los
                # tres renderers; en llvmpipe el FPS es inválido pero draw calls
                # y primitivas son válidos y comparables con el móvil.
                var draw_calls := int(Performance.get_monitor(
                                Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
                var primitives := int(Performance.get_monitor(
                                Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
                var objects := int(Performance.get_monitor(
                                Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
                var vertices := int(Performance.get_monitor(
                                Performance.RENDER_TOTAL_VERTICES_IN_FRAME))
                print("PERF fps=%d draw_calls=%d primitives=%d objects=%d vertices=%d" % [
                                Engine.get_frames_per_second(), draw_calls,
                                primitives, objects, vertices])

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

func _memory_mb() -> float:
        # ORDEN 0.7 punto 5: el monitor de memoria ESTÁTICA del motor
        # (OS.get_static_memory_usage) devuelve 0.0 en el exportado Android de
        # release (el tracking de memoria se compila fuera en release). Cadena
        # de reserva con medición que SÍ funciona en el Android exportado:
        #   1) /proc/self/status VmRSS  (RSS real del proceso, kernel Android)
        #   2) OS.get_memory_info()     (memoria del sistema, /proc/meminfo)
        #   3) Performance MEMORY_STATIC (motor, si está disponible)
        var static_mb := float(OS.get_static_memory_usage()) / 1048576.0
        if static_mb > 0.1:
                _mem_source = "static"
                return static_mb
        var rss := _read_rss_mb()
        if rss > 0.1:
                _mem_source = "proc_rss"
                return rss
        var mem_info := OS.get_memory_info()
        if mem_info.has("physical") and mem_info.has("available"):
                var used_mb := float(mem_info["physical"] - mem_info["available"]) / 1048576.0
                if used_mb > 0.1:
                        _mem_source = "system"
                        return used_mb
        var monitor := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
        if monitor > 0.1:
                _mem_source = "monitor"
                return monitor
        _mem_source = "unavailable"
        return 0.0

func _read_rss_mb() -> float:
        # VmRSS del proceso (kB) en /proc/self/status: disponible en el
        # exportado Android (FileAccess pasa por stdio del sistema).
        var file := FileAccess.open("/proc/self/status", FileAccess.READ)
        if file == null:
                return 0.0
        while not file.eof_reached():
                var line := file.get_line()
                if line.begins_with("VmRSS:"):
                        var parts := line.strip_edges().split(" ", false)
                        for i in range(parts.size()):
                                if parts[i] == "VmRSS:" and i + 1 < parts.size():
                                        return float(parts[i + 1]) / 1024.0
                if line.begins_with("MemTotal:"):
                        # En plataformas sin VmRSS, abortar en la primera línea útil.
                        pass
        file.close()
        return 0.0

func _update_diagnostics() -> void:
        if diagnostics_label == null:
                return
        var memory_mb := _memory_mb()
        # ORDEN 0.4: mapa real (1 km), estado del jugador y profundidad del agua.
        var player := get_tree().get_first_node_in_group("player")
        var state_line := ""
        if player != null:
                var state := str(player.get("_state_line"))
                var depth := float(player.get("water_depth"))
                state_line = "\nESTADO: %s" % state.to_upper()
                if depth > 0.05:
                        state_line += "   AGUA: %.1f m" % depth
        diagnostics_label.text = "FPS: %d   MEDIA 5s: %.0f   MEM: %.1f MB (%s)\nBUILD: %s   MAPA: 1.0 x 1.0 km + oceano%s" % [
                Engine.get_frames_per_second(), _moving_average_fps(), memory_mb,
                _mem_source, BUILD_VERSION, state_line]
