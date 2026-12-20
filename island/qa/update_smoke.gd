extends SceneTree
## Use the normal main scene and the disposable profile supplied by the player.

func _initialize() -> void:
    change_scene_to_file.call_deferred("res://world.tscn")
    _verify.call_deferred()


func _verify() -> void:
    var deadline := Time.get_ticks_msec() + 90000
    while Time.get_ticks_msec() < deadline:
        var app := current_scene
        if is_instance_valid(app) and "initialized" in app and app.initialized:
            await create_timer(1.0).timeout
            app.open("settings", {"category":"system"})
            await process_frame
            var label := app.ui.overlay.find_child("GameVersion",true,false) as Label
            if label == null or not label.text.contains(OS.get_environment("PUFFIN_BUILD_REVISION").left(7) + "/dev"):
                push_error("The installed version did not open System settings.")
                quit(1)
                return
            await app.shutdown()
            print("Puffin Bay update boot verified.")
            quit()
            return
        await process_frame
    push_error("Puffin Bay did not finish starting.")
    quit(1)
