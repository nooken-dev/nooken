extends "res://qa/ui_test.gd"
## The visitor opens the official app and consumes only the local event feed.
const U := preload("res://ui/paint.gd")
const ID := "puffin.hermes"
const FIRST := "hermes-subagent-subagent-a"
const SECOND := "hermes-subagent-subagent-b"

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
    OS.set_environment("NOOKEN_GAME_CONFIG", config)
    OS.set_environment("HERMES_HOME", home)
    _publish("reply", "An earlier reply", 30.)
    await boot(profile.path_join("Island"), func(app): app.force_input = true)
    # Enable the optional visitor against this suite's private event feed.
    check(game.plugins.set_enabled(ID, true).is_empty(), "Enable Hermes for this island")
    var plugin = game.plugins.plugin(ID)
    if not plugin:
        check(false, "The staged Hermes plugin loads")
        await game.shutdown()
        quit(1)
        return
    var observer = plugin.observer
    observer.notice.connect(func(message: String): _notices.append(message))
    var crew = game.modules.crew
    var work = crew.by_visitor["hermes"]
    var actor = game.stage.visitors.hermes.actor
    check(await _wait(func(): return work.selectable() and actor.is_visible_in_tree())
        and game.label_for("@hermes") == "Open Hermes dashboard", "Hermes arrives through the normal crew visitor")
    check(actor._agent_surface != null and actor._agent_surface._mesh.find_blend_shape_by_name(&"Jaw") >= 0,
        "Hermes loads her own textured surface with a speaking pose")
    check(not game.pages.has("hermes") and game.mode.is_empty(), "The plugin adds no chat, connection or approval screen")
    check(plugin._dashboard_address("http://127.0.0.1:9120/") and not plugin._dashboard_address("http://127.0.0.1@outside.test/"),
        "An existing dashboard can use loopback HTTP or HTTPS")
    var camera: Camera3D = game.stage.camera
    var target: Vector2 = camera.unproject_position(actor.head_center())
    check(game.stage.pick(target) == "@hermes", "The 3D visitor can be picked through the island camera")
    var dashboard: Callable = work.open_external
    work.open_external = func(): _opened = true
    game.click_world("@hermes", target)
    check(_opened and game.mode.is_empty(), "The visitor runs its dashboard action without opening a game panel")
    work.open_external = dashboard
    check(_notices.is_empty() and observer.activity == "idle", "Old output is never posted again at startup")
    await _snap("visitor")

    var origin := _at(actor)
    var player: Vector2 = game.stage.free_spot("bay", origin + Vector2(-3., 1.8))
    game.stage.arrive("bay", player, 0.)
    plugin.service._set_setup(true)
    check(game.label_for("@hermes") == "Set up Hermes", "A first-time Hermes profile offers setup from the island")
    check(await _wait(func(): return work.seeking and work._reached and actor.assignment == "question"),
        "Hermes approaches and waves using the crew attention routine")
    check(_at(actor).distance_to(origin) > .8 and game.stage.nearby() == "@hermes",
        "The setup visitor walks to interaction range and is available with E")
    await _snap("setup")
    plugin.service._set_setup(false)
    check(await _wait(func(): return not work.seeking) and game.label_for("@hermes") == "Open Hermes dashboard",
        "A connected provider clears the approach and restores the dashboard action")

    _publish("started")
    check(await _wait(func():
        return observer.activity == "thinking" and actor._thinking > .6 and work.badge._action.text == "Thinking"),
        "Real activity uses the stock think pose and Thinking bubble")
    await _snap("thinking")
    _publish("tool_started")
    check(await _wait(func(): return actor._field and actor._field.gear == "terminal" and actor._field.kit.terminal.visible),
        "The working pose takes out the stock articulated laptop")
    await _snap("working")
    _publish("thinking")
    check(await _wait(func(): return observer.activity == "thinking" and actor.assignment == "think"),
        "The next model request puts away the laptop and starts thinking")
    _publish("child_started", "", 0., {"child": "subagent-a"})
    _publish("child_started", "", 0., {"child": "subagent-b"})
    check(await _wait(func():
        return crew.by_visitor.has(FIRST) and crew.by_visitor.has(SECOND) \
            and crew.by_visitor[FIRST].passage and crew.by_visitor[SECOND].passage \
            and crew.by_visitor[FIRST].passage.glow and not crew.by_visitor[FIRST].selectable()),
        "Each delegated helper enters with the crew spell and becomes selectable after arriving")
    _publish("thinking", "", 0., {"session": "subagent-a"})
    var first = game.stage.visitors[FIRST].actor
    var second = game.stage.visitors[SECOND].actor
    check(first != second and (await _wait(func(): return crew.by_visitor[FIRST].badge._action.text == "Thinking")),
        "A child model request updates its own visitor and bubble")
    check(await _wait(func(): return first.footfall or second.footfall),
        "The visible helpers plant their feet through their shared crew gait")
    await _snap("subagents")
    _publish("child_finished", "", 0., {"child": "subagent-b"})
    check(await _wait(func():
        return crew.by_visitor.has(SECOND) and crew.by_visitor[SECOND].dismissed \
            and crew.by_visitor[SECOND].passage and crew.by_visitor[SECOND].passage.glow)
        and crew.by_visitor.has(FIRST), "A finished helper leaves through the crew spell while its sibling remains")

    var before := _at(actor)
    player = game.stage.free_spot("bay", before + Vector2(-3., 1.8))
    game.stage.arrive("bay", player, 0.)
    _publish("waiting", "", 0., {"request": "surface-request"})
    _publish("waiting", "", 0., {"request": "gateway-request"})
    check(await _wait(func(): return observer.activity == "attention"), "An official human-input event changes the visitor to attention")
    check(_notices == ["Hermes needs your attention in her dashboard."], "Two reports of the same question post one attention notice")
    check(await _wait(func(): return work._reached and work.seeking and game.stage.nearby() == "@hermes")
        and game.label_for("@hermes") == "Respond to Hermes", "The waiting visitor approaches and offers the dashboard from the stock bubble")
    await _snap("attention")
    _publish("resumed", "", 0., {"request": "surface-request"})
    await create_timer(.55).timeout
    check(observer.activity == "attention", "A second prompt keeps Hermes seeking until it is settled too")
    _publish("resumed", "", 0., {"request": "gateway-request"})
    _publish("child_finished", "", 0., {"child": "subagent-a"})
    check(await _wait(func(): return observer.activity == "working"), "A dashboard response returns the visitor to working")
    check(await _wait(func(): return not crew.by_visitor.has(FIRST) and not crew.by_visitor.has(SECOND)),
        "The completed visitors release their stage, route and badge")
    _publish("reply", "The morning ferry is on time. 🌿")
    _publish("ended")
    check(await _wait(func(): return observer.activity == "speaking"), "A Hermes reply updates the visitor")
    check(_notices.size() == 2 and _notices.back() == "Hermes · The morning ferry is on time. 🌿", "The reply preview goes to Nooken's existing notices")
    check(await _wait(func(): return observer.activity == "idle"), "The visitor returns to idle after delivering the update")
    _publish("reply", "Shall I paint the sail blue?", 0., {"question": true})
    _publish("ended")
    check(await _wait(func(): return game.label_for("@hermes") == "Respond to Hermes"), "A question in an ordinary reply also seeks attention")
    observer.acknowledge_replies()
    check(game.label_for("@hermes") == "Open Hermes dashboard", "Reading an ordinary reply quiets its reminder")
    _publish("child_started", "", 0., {"child": "subagent-c"})
    _publish("child_finished", "", 0., {"child": "subagent-c"})
    var short_visit := "hermes-subagent-subagent-c"
    check(await _wait(func(): return crew.by_visitor.has(short_visit) and crew.by_visitor[short_visit].passage),
        "A helper that finishes in one poll still begins the arrival spell")
    check(await _wait(func():
        return game.stage.visitors.has(short_visit) and game.stage.visitors[short_visit].actor.footfall),
        "A very short turn still gives its helper time to take visible steps")
    check(game.plugins.set_enabled(ID, false).is_empty() and not game.stage.visitors.has("hermes")
        and not game.stage.visitors.has(short_visit), "Disabling the extension unloads Hermes, her helpers, and the observer")
    await game.shutdown()
    print("Hermes QA: %d checks, %d failures" % [checks, failures])
    quit(1 if failures else 0)


func _at(actor: Node3D) -> Vector2:
    return Vector2(actor.position.x, actor.position.z)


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
    var deadline := Time.get_ticks_msec() + 9000
    while not predicate.call() and Time.get_ticks_msec() < deadline: await process_frame
    return predicate.call()


func _snap(tag: String) -> void:
    if DisplayServer.get_name() != "headless" and "--capture-hermes" in OS.get_cmdline_user_args():
        for appearance: String in ["light", "dark"]:
            U.apply_theme(appearance)
            await capture("hermes-%d-%s-%s" % [root.size.x, appearance, tag])
