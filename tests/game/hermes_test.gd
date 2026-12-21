extends "res://qa/ui_test.gd"
## The visitor opens the official app and consumes only the local event feed.
const U := preload("res://ui/paint.gd")
const ID := "puffin.hermes"

var _events := ""
var _serial := 0
var _opened := false
var _notices: Array[String] = []


func exercise() -> void:
    var profile := profile_root().path_join("hermes-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(profile)
    var home := profile.path_join("Hermes")
    _events = home.path_join("plugin-data/puffin-bay/events")
    DirAccess.make_dir_recursive_absolute(_events)
    var config := profile.path_join("qa.toml")
    var file := FileAccess.open(config, FileAccess.WRITE)
    # Start with an explicit dashboard so this suite never starts a real Hermes
    # gateway. The Linux browser handoff is exercised with an isolated gateway.
    file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n" +
        "\n[plugins.hermes]\ndashboard_url = \"http://127.0.0.1:39129\"\n")
    file.close()
    OS.set_environment("PUFFIN_GAME_CONFIG", config)
    OS.set_environment("HERMES_HOME", home)
    _publish("reply", "An earlier reply", 30.)
    await boot(profile.path_join("Island"))
    var plugin = game.plugins.plugin(ID)
    if not plugin:
        check(false, "The staged Hermes plugin loads")
        await game.shutdown()
        quit(1)
        return
    var observer = plugin.observer
    observer.notice.connect(func(message: String): _notices.append(message))
    var actor: Node3D = plugin.character
    var visitor: Dictionary = game.stage.interactive_character("@hermes")
    check(game.label_for("@hermes") == "Open Hermes dashboard" and actor.is_visible_in_tree(), "Hermes is available by the landing path")
    check(not game.pages.has("hermes") and game.mode.is_empty(), "The plugin adds no chat, connection or approval screen")
    check(plugin._dashboard_address("http://127.0.0.1:9120/") and not plugin._dashboard_address("http://127.0.0.1@outside.test/"),
        "An existing dashboard can use loopback HTTP or HTTPS")
    var camera: Camera3D = game.stage.camera
    var target: Vector2 = camera.unproject_position(actor.position + Vector3.UP * .8)
    check(game.stage.pick(target) == "@hermes", "The 3D visitor can be picked through the island camera")
    visitor.open = func(): _opened = true
    game.click_world("@hermes", target)
    check(_opened and game.mode.is_empty(), "The visitor runs its dashboard action without opening a game panel")
    check(_notices.is_empty() and observer.activity == "idle", "Old output is never posted again at startup")
    await _snap("visitor")

    var origin := Vector2(actor.position.x, actor.position.z)
    var player: Vector2 = game.stage.free_spot("bay", origin + Vector2(-3., 1.8))
    game.stage.arrive("bay", player, 0.)
    plugin.service._set_setup(true)
    check(game.label_for("@hermes") == "Set up Hermes", "A first-time Hermes profile offers setup from the island")
    check(await _wait(func(): return plugin._asked), "Hermes follows the route to the player and asks for setup")
    check(Vector2(actor.position.x, actor.position.z).distance_to(origin) > .8 and game.stage.nearby() == "@hermes",
        "The setup visitor walks to interaction range and is available with E")
    await _snap("setup")
    plugin.service._set_setup(false)
    check(game.label_for("@hermes") == "Open Hermes dashboard", "A configured profile returns to its dashboard action")
    var stopped := actor.position
    game.stage.arrive("bay", player + Vector2(2., 3.), 0.)
    await create_timer(.7).timeout
    check(actor.position.distance_to(stopped) < .01, "Hermes stops following when a provider is connected")

    _publish("started")
    check(await _wait(func(): return observer.activity == "working"), "A Hermes turn event changes the visitor to working")
    _publish("child_started", "", 0., {"child": "subagent-a"})
    _publish("child_started", "", 0., {"child": "subagent-b"})
    check(await _wait(func(): return plugin.helpers.visitors.size() == 2), "Two simultaneous Hermes subagents get separate island visitors")
    var first: Node3D = plugin.helpers.visitors["subagent-a"].actor
    var second: Node3D = plugin.helpers.visitors["subagent-b"].actor
    var first_at := first.position
    var second_at := second.position
    check(await _wait(func(): return first.position.distance_to(first_at) > .25 and second.position.distance_to(second_at) > .25),
        "Both subagents walk on their own collision-checked routes")
    await _snap("subagents")
    _publish("child_finished", "", 0., {"child": "subagent-b"})
    check(await _wait(func(): return plugin.helpers.visitors.size() == 1 and plugin.helpers.visitors.has("subagent-a")),
        "A finished subagent leaves its sibling working")
    _publish("tool")
    var before := Vector2(actor.position.x, actor.position.z)
    player = game.stage.free_spot("bay", before + Vector2(-3., 1.8))
    game.stage.arrive("bay", player, 0.)
    _publish("waiting", "", 0., {"request": "surface-request"})
    _publish("waiting", "", 0., {"request": "gateway-request"})
    check(await _wait(func(): return observer.activity == "attention"), "An official human-input event changes the visitor to attention")
    check(_notices == ["Hermes needs your attention in her dashboard."], "Two reports of the same question post one attention notice")
    check(await _wait(func(): return plugin._asked) and game.stage.nearby() == "@hermes" and game.label_for("@hermes") == "Respond to Hermes",
        "A waiting Hermes walks up and offers the dashboard action with E")
    await _snap("attention")
    _publish("resumed", "", 0., {"request": "surface-request"})
    await create_timer(.55).timeout
    check(observer.activity == "attention", "A second prompt keeps Hermes seeking until it is settled too")
    _publish("resumed", "", 0., {"request": "gateway-request"})
    _publish("child_finished", "", 0., {"child": "subagent-a"})
    check(await _wait(func(): return observer.activity == "working"), "A dashboard response returns the visitor to working")
    check(await _wait(func(): return plugin.helpers.visitors.is_empty()), "The finished helpers are released from the island")
    _publish("reply", "The morning ferry is on time. 🌿")
    _publish("ended")
    check(await _wait(func(): return observer.activity == "speaking"), "A Hermes reply animates the visitor")
    check(_notices.size() == 2 and _notices.back() == "Hermes · The morning ferry is on time. 🌿", "The reply preview goes to Puffin Bay's existing notices")
    check(await _wait(func(): return observer.activity == "idle"), "The visitor returns to idle after delivering the update")
    _publish("reply", "Shall I paint the sail blue?", 0., {"question": true})
    _publish("ended")
    check(await _wait(func(): return game.label_for("@hermes") == "Respond to Hermes"), "A question in an ordinary reply also seeks attention")
    observer.acknowledge_replies()
    check(game.label_for("@hermes") == "Open Hermes dashboard", "Reading an ordinary reply quiets its reminder")
    _publish("child_started", "", 0., {"child": "subagent-c"})
    check(await _wait(func(): return plugin.helpers.visitors.has("subagent-c")), "A subsequent turn can spawn another helper")
    check(game.plugins.set_enabled(ID, false).is_empty() and not game.stage.interactive_character("@hermes")
        and not game.stage.interactive_characters.has("@hermes-subagent-subagent-c"),
        "Disabling the extension unloads Hermes, her helpers, and the observer")
    await game.shutdown()
    print("Hermes QA: %d checks, %d failures" % [checks, failures])
    quit(1 if failures else 0)


func _publish(kind: String, preview := "", age := 0., detail := {}) -> void:
    var time := Time.get_unix_time_from_system() - age
    _serial += 1
    var filename := "%020d-%032d.json" % [int(time * 1000000.), _serial]
    var file := FileAccess.open(_events.path_join(filename), FileAccess.WRITE)
    var event := {"version": 1, "session": "fixture-session", "time": time, "kind": kind, "preview": preview}
    event.merge(detail, true)
    file.store_string(JSON.stringify(event))
    file.close()


func _wait(predicate: Callable) -> bool:
    var deadline := Time.get_ticks_msec() + 5200
    while not predicate.call() and Time.get_ticks_msec() < deadline: await process_frame
    return predicate.call()


func _snap(tag: String) -> void:
    if DisplayServer.get_name() != "headless" and "--capture-hermes" in OS.get_cmdline_user_args():
        for appearance: String in ["light", "dark"]:
            U.apply_theme(appearance)
            await capture("hermes-%d-%s-%s" % [root.size.x, appearance, tag])
