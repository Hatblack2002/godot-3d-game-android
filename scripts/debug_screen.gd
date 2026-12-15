extends Control

const BUILD_VERSION := "0.1.0"

var diagnostics_label: Label

func _ready() -> void:
	_build_interface()
	_update_diagnostics()
	set_process(true)

func _process(_delta: float) -> void:
	_update_diagnostics()

func _build_interface() -> void:
	var background := ColorRect.new()
	background.color = Color(0.035, 0.045, 0.06, 1.0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 18)
	margin.add_child(layout)

	var heading := Label.new()
	heading.text = "ANDROID 3D GAME"
	heading.add_theme_font_size_override("font_size", 30)
	heading.add_theme_color_override("font_color", Color(1.0, 0.58, 0.18))
	layout.add_child(heading)

	var subtitle := Label.new()
	subtitle.text = "FASE 1  /  INICIALIZACIÓN DEL MOTOR"
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", Color(0.68, 0.74, 0.82))
	layout.add_child(subtitle)

	var separator := HSeparator.new()
	layout.add_child(separator)

	diagnostics_label = Label.new()
	diagnostics_label.add_theme_font_size_override("font_size", 20)
	diagnostics_label.add_theme_color_override("font_color", Color(0.9, 0.93, 0.97))
	diagnostics_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(diagnostics_label)

	var status := Label.new()
	status.text = "ESTADO: MOTOR INICIADO  |  JUGADOR: AÚN NO IMPLEMENTADO"
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.55, 0.78, 0.62))
	layout.add_child(status)

func _update_diagnostics() -> void:
	if diagnostics_label == null:
		return
	var fps := Engine.get_frames_per_second()
	var memory_bytes := Performance.get_monitor(Performance.MEMORY_STATIC)
	var memory_mb := float(memory_bytes) / 1048576.0
	diagnostics_label.text = (
		"FPS: %d\nMEMORIA: %.1f MB\nBUILD: %s\nPOSICIÓN DEL JUGADOR: N/A (FASE 1)"
		% [fps, memory_mb, BUILD_VERSION]
	)
