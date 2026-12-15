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
    # Allow shader compilation and scene settling before measuring/rendering.
    for frame in range(90):
        await process_frame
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
