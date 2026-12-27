extends SceneTree
## Use the normal main scene and the disposable profile supplied by the player.
const Release := preload("res://runtime/release_version.gd")
const Config := preload("res://config/game_config.gd")

func _initialize() -> void:
    if OS.get_environment("NOOKEN_QA_REQUIRE_RELEASE") == "1" and (
            not OS.has_feature("template") or OS.is_debug_build()):
        push_error("The Linux package did not start its release template.")
        quit(1)
        return
    change_scene_to_file.call_deferred("res://world.tscn")
    _verify.call_deferred()


func _verify() -> void:
    var deadline := Time.get_ticks_msec() + 90000
    while Time.get_ticks_msec() < deadline:
        var app := current_scene
        if is_instance_valid(app) and "initialized" in app and app.initialized:
            if OS.get_environment("NOOKEN_QA_REQUIRE_RELEASE") == "1":
                if OS.get_environment("NOOKEN_GAME_CONFIG_SOURCE") != Config.MASTER \
                        or Config.local_value("profile", "override_saved_preferences") != null \
                        or Config.integer("ui.metrics", "font_micro", 0) <= 0 \
                        or Config.local_value("ui.metrics", "font_micro") != null \
                        or Config.local_value("game.session", "agent_tools_enabled") != false:
                    push_error("The release player did not separate stock settings from the smoke patch.")
                    quit(1)
                    return
            await create_timer(1.0).timeout
            app.open("settings", {"category":"system"})
            await process_frame
            var label := app.ui.overlay.find_child("GameVersion",true,false) as Label
            if label == null or not label.text.contains(Release.current()) \
                    or not label.text.contains(OS.get_environment("NOOKEN_BUILD_REVISION").left(7) + "/dev"):
                push_error("The installed version did not open System settings.")
                quit(1)
                return
            if OS.get_environment("NOOKEN_QA_REQUIRE_SNAPMAKER") == "1":
                app.open("plugins")
                await process_frame
                var plugin_id := "nooken.snapmaker"
                var row := app.ui.overlay.find_child("Plugin_" + plugin_id.validate_node_name(), true, false) as Button
                if row == null or not row.is_visible_in_tree() or not app.plugins.plugin(plugin_id):
                    push_error("Snapmaker U1 did not load and appear in the Plugins list.")
                    quit(1)
                    return
                print("Snapmaker U1 is enabled and visible in the Plugins list.")
            if OS.get_environment("NOOKEN_QA_REQUIRE_OFFICE") == "1":
                var office = app.plugins.plugin("nooken.office")
                if not office or app.locations.current() != "island" or app.db.build_kind_enabled("office_desk"):
                    push_error("Office is missing or its furniture leaked into Island.")
                    quit(1)
                    return
                await app.locations.choose(office.default_id(office.place_id("nooken.office", "office")))
                if not app.db.area.begins_with("@waterfront_reception~") or not app.stage.nodes.has(app.db.area.sha256_text().left(24) + "_reception"):
                    push_error("Office did not open at reception.")
                    quit(1)
                    return
                await app.locations.choose("island")
                if app.db.area != "bay":
                    push_error("Could not return to the starting island.")
                    quit(1)
                    return
                print("Office and return to Island verified.")
            if OS.get_environment("NOOKEN_QA_REQUIRE_MOON") == "1":
                if not app.plugins.plugin("nooken.moon") or app.db.build_kind_enabled("moon_habitat"):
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
            var hermes_zip := OS.get_environment("NOOKEN_QA_HERMES_PACKAGE")
            if not hermes_zip.is_empty():
                var problem: String = app.plugins.install_package(hermes_zip)
                if problem.is_empty(): problem = app.plugins.set_enabled("nooken.hermes", true)
                if not problem.is_empty():
                    push_error("Could not install and enable Hermes Agent: " + problem)
                    quit(1)
                    return
                var visitor := "nooken.hermes:hermes"
                var arrival := Time.get_ticks_msec() + 5000
                while not app.stage.visitors.has(visitor) and Time.get_ticks_msec() < arrival: await process_frame
                if not app.stage.visitors.has(visitor):
                    push_error("The Hermes plugin or its visitor is missing.")
                    quit(1)
                    return
                if app.label_for("@" + visitor) != "Open Hermes dashboard":
                    push_error("Hermes did not register its official dashboard action.")
                    quit(1)
                    return
                print("Hermes Agent and its visitor are available.")
            await app.shutdown()
            print("Nooked update boot verified.")
            quit()
            return
        await process_frame
    push_error("Nooked did not finish starting.")
    quit(1)
