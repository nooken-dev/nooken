extends "res://qa/ui_test.gd"
## Exercise the practice-to-village handoff and relaunch in an isolated profile.

var opened: Array[String] = []


func exercise() -> void:
    var profile := profile_root().path_join("welcome-" + str(Time.get_ticks_usec()))
    node_added.connect(_capture_browser)
    await boot(profile, func(app):
        app.onboarding_destination = profile
        app.session_profile = profile.path_join("Tutorial")
    )
    var practice: int = game.get_instance_id()
    game.ui.start_tutorial()
    var tour = game.ui.tutorial
    tour._enter(tour.Step.PLUGINS)
    await process_frame
    check(opened.is_empty(), "The practice island leaves the browser closed")
    game.db.settings[L10n.KEY] = "pt_BR"
    tour._picker.find_child("ApplyPluginChoices", true, false).pressed.emit()
    if not await _wait_for_island(practice):
        quit(1)
        return
    check(db.root == profile and db.objects.has("cottage") and not game.ui.teaching(),
        "Enter island loads the permanent village with the tutorial completed")
    check(opened == ["https://nooken.dev/pt/welcome/"], "The first village opens the localized welcome once")
    check(db.prefs("settings").get("welcome_pending") == false, "The launch is recorded on disk")
    var village: int = game.get_instance_id()
    db = null
    game.reload_session("main")
    if not await _wait_for_island(village):
        quit(1)
        return
    game.ui.replay_tutorial()
    tour = game.ui.tutorial
    tour._enter(tour.Step.PLUGINS)
    await process_frame
    tour._picker.find_child("ApplyPluginChoices", true, false).pressed.emit()
    await process_frame
    check(opened.size() == 1, "Reloading the village and replaying the tutorial leave the browser alone")
    await done()


func _capture_browser(node: Node) -> void:
    if node is App:
        node.shell_open_browser = func(url: String) -> int:
            check(node.initialized and node.onboarding_destination.is_empty() and not node.ui.teaching(),
                "The permanent island is ready before opening the browser")
            opened.append(url)
            return OK


func _wait_for_island(previous: int) -> bool:
    var timer := create_timer(40.0)
    while timer.time_left > 0:
        if is_instance_valid(current_scene) and current_scene.get_instance_id() != previous and current_scene is App \
                and current_scene.initialized:
            game = current_scene
            db = game.db
            return true
        await process_frame
    check(false, "The village finished loading")
    return false
