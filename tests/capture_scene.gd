extends SceneTree

func _initialize() -> void:
    call_deferred("_capture_main_scene")

func _capture_main_scene() -> void:
    var packed_scene := load("res://Main.tscn") as PackedScene
    if packed_scene == null:
        push_error("Main.tscn could not be loaded")
        quit(1)
        return
    var instance := packed_scene.instantiate()
    root.add_child(instance)
    # Warm up shaders, then measure a stable 90-frame window.
    for frame in range(30):
        await process_frame
    var started := Time.get_ticks_usec()
    for frame in range(90):
        await process_frame
    var elapsed := float(Time.get_ticks_usec() - started) / 1000000.0
    var measured_fps := 90.0 / max(elapsed, 0.001)
    print("CAPTURE_AVERAGE_FPS=", snappedf(measured_fps, 0.1), " measured_frames=90 elapsed_seconds=", snappedf(elapsed, 0.001))
    if measured_fps < 30.0:
        push_error("Capture benchmark below 30 FPS: %.1f" % measured_fps)
        quit(1)
        return
    var image := root.get_texture().get_image()
    if image.is_empty():
        push_error("Main scene viewport image is empty")
        quit(1)
        return
    var output_path := ProjectSettings.globalize_path("res://artifacts/main-scene.png")
    DirAccess.make_dir_recursive_absolute(output_path.get_base_dir())
    var error := image.save_png(output_path)
    if error != OK:
        push_error("Failed to save screenshot: %s" % error)
        quit(1)
        return
    print("SCREENSHOT_SAVED:", output_path, " SIZE:", image.get_size())
    quit(0)
