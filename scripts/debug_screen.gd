extends Control
const BUILD_VERSION := "0.4.0"
var diagnostics_label: Label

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
        heading.text = "ANDROID 3D GAME  /  FASE 2"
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

func _update_diagnostics() -> void:
        if diagnostics_label == null:
                return
        var memory_mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
        diagnostics_label.text = "FPS: %d   MEM: %.1f MB\nBUILD: %s   TERRENO: 400 x 400 m" % [Engine.get_frames_per_second(), memory_mb, BUILD_VERSION]
