extends "res://qa/ui_test.gd"
## Add -- --live-window on Wayland to project a real, local calculator window.

const Sample := preload("res://qa/fixtures/conference_tv_sample.gd")
const TV := Sample.ID


func control(id: String) -> Button:
    return game.ui.overlay.find_child(id, true, false) as Button


func press(id: String) -> bool:
    var button := control(id)
    var usable := is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled
    check(usable, "Use " + id)
    if usable: button.pressed.emit()
    return usable


func until(condition: Callable) -> bool:
    var deadline := Time.get_ticks_msec() + 12000
    while Time.get_ticks_msec() < deadline:
        if condition.call(): return true
        await process_frame
    return false


func exercise() -> void:
    await boot()
    game.force_input = true
    var issue := Sample.place(game)
    check(issue.is_empty(), "Place a stock Conference TV. " + issue)
    if issue:
        await done()
        return
    var original: Dictionary = db.objects[TV].duplicate(true)
    game.click_world(TV)
    check(game.mode == "conference_tv" and game.args.get("id") == TV,
        "Clicking a placed Conference TV opens its projection controls")
    check(not game.stage.screen_source.has(TV) and not control("ConferenceTvStop"),
        "Opening the panel never starts sharing")
    if not game.feeds.nested:
        check(control("ConferenceTvShare") and control("ConferenceTvShare").disabled,
            "The stock TV explains that projection uses the Linux player")
    elif press("ConferenceTvShare"):
        check(game.mode == "conference_tv_sources" and not control("ConferenceTvSource0"),
            "The picker opens without inventing a window")
        await keyboard(KEY_ESCAPE)
        check(game.mode == "conference_tv", "Esc goes back to the TV")
    if "--live-window" in OS.get_cmdline_user_args():
        await live_window(original)
    await done()


func live_window(original: Dictionary) -> void:
    game.close_all()
    await until(func(): return not is_instance_valid(game.ui._leaving))
    var desk = game.monitors
    desk.prepare_screens()
    if not game.feeds.nested or not desk.workspace.launch("calculator", desk.workspace.computer, false, -1, {"background":true}):
        check(false, "Launch a private Wayland calculator")
        return
    var feeds = game.feeds
    if not await until(func():
        if feeds.clients.is_empty(): return false
        var first: int = feeds.clients.keys().front()
        return feeds.info(first).get("state") == "live" and feeds.texture(first) != null):
        check(false, "Receive a live calculator texture")
        return
    var slot: int = feeds.clients.keys().front()
    var source := "ConferenceTvSource%d" % slot
    check(not desk.workspace.showing and slot in desk.workspace.covered_slots(),
        "A background window delivers its first texture before coverage")
    game.click_world(TV)
    if not press("ConferenceTvShare"): return
    var info: Dictionary = feeds.info(slot)
    var token: String = info.token
    info.token = "a different window in the same slot"
    press(source)
    info.token = token
    check(game.mode == "conference_tv_sources" and not game.stage.screen_source.has(TV),
        "An expired picker entry cannot project a replacement window")
    game.redraw()
    if not press(source): return
    var panel: MeshInstance3D = game.stage.nodes[TV].get_node("Screen")
    var material := panel.material_override as ShaderMaterial
    check(game.mode == "conference_tv" and material and material.get_shader_parameter("artwork") == feeds.texture(slot),
        "Selecting the window paints its compositor texture on the 3D display")
    check(db.objects[TV] == original, "The live projection is absent from the saved furniture record")
    if not press("ConferenceTvStop"): return
    check(not panel.material_override and not game.stage.screen_source.has(TV),
        "Stop sharing returns the TV to its original artwork")
    if not press("ConferenceTvShare") or not press(source): return
    game.close_all()
    await until(func(): return not is_instance_valid(game.ui._leaving))
    check(game.stage.screen_source.has(TV) and slot not in desk.workspace.covered_slots(),
        "The TV keeps receiving frames when the menu closes")
    game.stage.arrive("cottage", Vector2.ZERO, 0.)
    check(not game.stage.screen_source.has(TV) and slot in desk.workspace.covered_slots(),
        "Leaving the room ends projection and returns the window to covered polling")
    game.stage.arrive(original.area, Vector2.ZERO, 0.)
    game.click_world(TV)
    if not press("ConferenceTvShare") or not press(source): return
    feeds.close_app(slot)
    check(await until(func(): return not game.stage.screen_source.has(TV) and not control("ConferenceTvStop")),
        "Closing the shared app clears the picture and the stop action")
