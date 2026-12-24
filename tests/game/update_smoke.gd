extends SceneTree
## Use the normal main scene and the disposable profile supplied by the player.
const Release := preload("res://runtime/release_version.gd")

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
            if label == null or not label.text.contains(Release.current()) \
                    or not label.text.contains(OS.get_environment("PUFFIN_BUILD_REVISION").left(7) + "/dev"):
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
            if OS.get_environment("PUFFIN_QA_REQUIRE_OFFICE") == "1":
                var office = app.plugins.plugin("puffin.office")
                if not office or app.locations.current() != "island" or app.db.build_kind_enabled("office_desk"):
                    push_error("Office is missing or its furniture leaked into Island.")
                    quit(1)
                    return
                await app.locations.choose("office")
                if app.db.area != "@office" or not app.stage.nodes.has("office_reception"):
                    push_error("Office did not open at reception.")
                    quit(1)
                    return
                await app.locations.choose("island")
                if app.db.area != "bay":
                    push_error("Could not return to the starting island.")
                    quit(1)
                    return
                print("Office and return to Island verified.")
            if OS.get_environment("PUFFIN_QA_REQUIRE_MOON") == "1":
                if not app.plugins.plugin("puffin.moon") or app.db.build_kind_enabled("moon_habitat"):
                    push_error("Moon is missing or its habitat leaked into Island.")
                    quit(1)
                    return
                await app.locations.choose("moon")
                if not app.stage.surface or not app.stage.nodes.has("moon_home"):
                    push_error("The lunar landing site is missing.")
                    quit(1)
                    return
                await app.locations.choose("island")
                if app.db.area != "bay" or app.stage.surface:
                    push_error("Could not return from the Moon.")
                    quit(1)
                    return
                print("Moon and return to Island verified.")
            if OS.get_environment("PUFFIN_QA_REQUIRE_HERMES") == "1":
                var hermes = app.plugins.plugin("puffin.hermes")
                if not hermes or not app.stage.visitors.has("hermes"):
                    push_error("The Hermes plugin or its visitor is missing.")
                    quit(1)
                    return
                if app.label_for("@hermes") not in ["Open Hermes dashboard", "Set up Hermes", "Respond to Hermes"] or app.pages.has("hermes"):
                    push_error("Hermes did not register its official dashboard action.")
                    quit(1)
                    return
                print("Hermes Agent and its visitor are available.")
            await app.shutdown()
            print("Puffin Bay update boot verified.")
            quit()
            return
        await process_frame
    push_error("Puffin Bay did not finish starting.")
    quit(1)
