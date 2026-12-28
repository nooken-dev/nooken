extends "res://qa/ui_test.gd"
## Install the public ZIP and exercise the normal SDK loopback and visitor paths.
const Package := preload("res://plugins/host/package.gd")
const U := preload("res://ui/paint.gd")
const ID := "nooken.hermes"
const VISITOR := ID + ":hermes"
const SESSION := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const CHILD := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

var _directory := ""
var _serial := 0


func exercise() -> void:
    var archive := OS.get_environment("NOOKEN_QA_HERMES_PACKAGE")
    var home := OS.get_environment("NOOKEN_QA_HERMES_HOME")
    if not FileAccess.file_exists(archive) or not home.is_absolute_path():
        printerr("Set NOOKEN_QA_HERMES_PACKAGE and NOOKEN_QA_HERMES_HOME and run the companion with that home.")
        quit(1)
        return
    _directory = home.path_join("plugin-data/nooken/events")
    DirAccess.make_dir_recursive_absolute(_directory)
    await boot(profile_root().path_join("hermes-%d" % Time.get_ticks_usec()), func(app): app.force_input = true)
    _validate_manifest()
    check(not game.stage.visitors.has(VISITOR), "A fresh profile has no Hermes visitor")
    var problem: String = game.plugins.install_package(archive)
    check(problem.is_empty(), "Install the Hermes ZIP: " + problem)
    if not problem.is_empty():
        await game.shutdown()
        quit(1)
        return
    check(not game.stage.visitors.has(VISITOR), "Installation waits for approval")
    game.open("plugins")
    await process_frame
    check(game.ui.overlay.find_child("Plugin_" + ID.validate_node_name(), true, false) != null, "The installed plugin is listed")
    game.open("plugin_details", {"plugin": ID, "title": "Hermes Agent settings"})
    await _snap("installed")
    var toggle := game.ui.overlay.find_child("TogglePlugin", true, false) as Button
    if toggle: toggle.pressed.emit()
    game.close_all()
    var crew = game.modules.crew
    if not await _wait(func(): return crew.by_visitor.has(VISITOR)):
        check(false, "Enabling the package spawns a visitor through the Rust guest")
        await game.shutdown()
        quit(1)
        return
    var actor = game.stage.visitors[VISITOR].actor
    check(actor.artwork != null, "The visitor uses the model from the ZIP")
    var work = crew.by_visitor[VISITOR]
    check(await _wait(func(): return work.selectable() and actor.is_visible_in_tree()), "The visitor arrives through the crew")
    check(game.label_for("@" + VISITOR) == "Open Hermes dashboard", "The visitor exposes the declared package command")
    await _snap("island")

    _publish("thinking")
    check(await _wait(func(): return work.live == "think"), "A loopback status poll reaches Rust and updates the thinking pose")
    await _snap("thinking")
    _publish("tool_started")
    check(await _wait(func(): return work.live == "tool" and actor._field and actor._field.gear == "terminal"),
        "Hermes uses the crew laptop during a tool call")
    await _snap("working")
    _publish("child_started", {"child": CHILD})
    var helper := ID + ":helper_" + CHILD.left(24)
    check(await _wait(func(): return crew.by_visitor.has(helper) and crew.by_visitor[helper].subagent),
        "A delegated helper appears in the island crew")
    _publish("child_finished", {"child": CHILD})
    check(await _wait(func(): return not crew.by_visitor.has(helper) or crew.by_visitor[helper].dismissed),
        "A completed helper leaves")
    _publish("waiting", {"request": "fixture"})
    check(await _wait(func(): return work.live == "question"), "An approval request asks for attention")
    await _snap("attention")
    check(game.plugins.run_command(ID, "open-dashboard").is_empty(), "The dashboard command queues the SDK guest")
    check(await _wait(func(): return game.plugins._requests.is_empty() and game.plugins._jobs.is_empty()),
        "The Wasm worker completes the dashboard action")
    _publish("resumed", {"request": "fixture"})
    _publish("reply", {"preview": "The morning ferry is on time."})
    check(await _wait(func(): return work.live == "reply"), "A reply from the companion reaches the visitor")
    check(game.plugins.set_enabled(ID, false).is_empty() and not game.stage.visitors.has(VISITOR),
        "Disabling the package removes its visitors")
    check(not game.plugins.run_command(ID, "open-dashboard").is_empty(), "A disabled package cannot open the dashboard")
    check(game.plugins.remove_plugin(ID).is_empty(), "Hermes can be uninstalled")
    await game.shutdown()
    print("Hermes QA: %d checks, %d failures" % [checks, failures])
    quit(1 if failures else 0)


func _validate_manifest() -> void:
    var manifest := {
        "id": "example.service", "api": 1, "name": "Local service test", "version": "1.0.0",
        "min_game_version": "0.1.0-beta", "wasm": "fixture.wasm", "permissions": ["loopback_http"],
        "local_service": {"port": 37453, "status_path": "/activity"},
    }
    check(not Package._manifest(manifest, {}, false).has("error"), "Any package can declare the loopback capability")
    manifest.permissions = []
    check(Package._manifest(manifest, {}, false).has("error"), "A local endpoint requires approval in the manifest")
    manifest.permissions = ["loopback_http"]
    manifest.local_service.status_path = "//external.test/activity"
    check(Package._manifest(manifest, {}, false).has("error"), "The status path cannot change the endpoint origin")
    manifest.local_service.status_path = "/activity"
    manifest.setup = {"ubuntu_packages": ["python3"], "publisher": {
        "name": "Fixture publisher", "url": "https://example.test/setup", "command": "fixture install"}}
    check(not Package._manifest(manifest, {}, false).has("error"), "Any ZIP can declare reviewable dependency setup")
    manifest.setup.ubuntu_packages = ["--assume-yes"]
    check(Package._manifest(manifest, {}, false).has("error"), "A setup entry cannot supply APT options")
    manifest.setup.ubuntu_packages = []
    manifest.setup.publisher.url = "https://example.test@malicious.test/setup"
    check(Package._manifest(manifest, {}, false).has("error"), "A publisher setup link cannot spoof a host using user information")
    manifest.setup.publisher.url = "https://example.test/setup"
    manifest.setup.publisher.command = "fixture install\nsecond command"
    check(Package._manifest(manifest, {}, false).has("error"), "A setup command must fit on one visible line")


func _publish(kind: String, detail := {}) -> void:
    var now := Time.get_unix_time_from_system()
    _serial += 1
    var filename := "%020d-%032d.json" % [int(now * 1000000000.), _serial]
    var event := {"version": 1, "session": SESSION, "time": now, "kind": kind}
    event.merge(detail, true)
    var file := FileAccess.open(_directory.path_join(filename), FileAccess.WRITE)
    file.store_string(JSON.stringify(event))
    file.close()


func _wait(predicate: Callable) -> bool:
    var deadline := Time.get_ticks_msec() + 10000
    while not predicate.call() and Time.get_ticks_msec() < deadline: await process_frame
    return predicate.call()


func _snap(tag: String) -> void:
    if DisplayServer.get_name() == "headless" or "--capture-hermes" not in OS.get_cmdline_user_args(): return
    if game.stage.visitors.has(VISITOR):
        var guest: Node3D = game.stage.visitors[VISITOR].actor
        var near := Vector2(guest.position.x - 1., guest.position.z + 1.)
        game.stage.arrive(game.db.area, game.stage.free_spot(game.db.area, near), 0.)
    for appearance: String in ["light", "dark"]:
        U.apply_theme(appearance)
        await capture("hermes-%d-%s-%s" % [root.size.x, appearance, tag])
