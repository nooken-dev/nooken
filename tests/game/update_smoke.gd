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
            if OS.get_environment("PUFFIN_QA_REQUIRE_SNAPMAKER") == "1":
                app.open("plugins")
                await process_frame
                var plugin_id := "puffin.snapmaker"
                var row := app.ui.overlay.find_child("Plugin_" + plugin_id.validate_node_name(), true, false) as Button
                if row == null or not row.is_visible_in_tree() or not app.plugins.plugin(plugin_id):
                    push_error("Snapmaker U1 did not load and appear in the Plugins list.")
                    quit(1)
                    return
                print("Snapmaker U1 is enabled and visible in the Plugins list.")
            await app.shutdown()
            print("Puffin Bay update boot verified.")
            quit()
            return
        await process_frame
    push_error("Puffin Bay did not finish starting.")
    quit(1)
