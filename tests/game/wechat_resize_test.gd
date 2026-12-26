extends "res://qa/desktop_shortcuts.gd"
## Drive the app picker, native pixels and drag handles in a disposable game.

func exercise() -> void:
    output = OS.get_environment("NOOKEN_WORKSPACE_QA")
    if not OS.is_debug_build() or not preload("res://desktop/platform.gd").wayland() \
            or not output.is_absolute_path() or not FileAccess.file_exists(output.path_join("wechat-resize.fixture")) \
            or DirAccess.dir_exists_absolute(output.path_join("island")):
        quit(2)
        return
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    space = desk.workspace
    if not space:
        check(false, "The game has a Wayland workspace")
        await done()
        return
    check(space.layout_name == "dwindle", "Start in the default desktop layout")
    var real := "--with-wechat" in OS.get_cmdline_user_args()
    var slot := await launch_wechat("wechat" if real else "QA WeChat")
    if slot >= 0: await exercise_window(slot, not real)
    await done()


func launch_wechat(query: String) -> int:
    if not await tap_named(game.ui, "HudLauncher"): return -1
    await type_query(query)
    var deadline := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < deadline:
        var entries: Array = game.modules.quick_find.results
        var index := entries.find_custom(func(entry: Dictionary) -> bool:
            var name := str(entry.title).to_lower()
            return (name == query.to_lower() or (query == "wechat" and name == "微信")) \
                and str(entry.get("kind", "")).begins_with("xdg-"))
        if index >= 0:
            var app_id: String = entries[index].kind
            var owner: String = space.computer
            for step in index: await keyboard(KEY_DOWN)
            await keyboard(KEY_ENTER)
            var slot := await ready_slot(app_id, owner)
            check(slot >= 0, "Launch %s from the app picker" % query)
            return slot
        await pause(.05)
    check(false, "Find %s in the app picker" % query)
    return -1


func drag_to_size(slot: int, target: Vector2i, label: String) -> void:
    var view = space.views[slot]
    var corner: Vector2 = view.bounds.end + Vector2(2., 2.)
    check(view._edge_at(corner) == Vector2.ONE, "The bottom-right resize handle is active")
    var start: Vector2 = corner / view.density
    var before: Vector2i = view._client_size(view.bounds)
    await drag(start, start + Vector2(target - before) / view.density)
    var deadline := Time.get_ticks_msec() + 3500
    while Time.get_ticks_msec() < deadline and view.source.size != target: await pause(.05)
    check(view.source.size == target and feeds.texture(slot).get_size() == Vector2(target),
        "%s renders %d × %d, requested %d × %d" % [label, view.source.size.x, view.source.size.y, target.x, target.y])


func exercise_window(slot: int, fixture: bool) -> void:
    var view = space.views[slot]
    var label := "Changing-limit test window" if fixture else "Installed WeChat"
    check(not space.tiles.is_tile(slot) and view.visible and view.source.has_area(),
        label + " opens floating in the default desktop")
    if fixture:
        await hit(view.point_for(Vector2(view.source.get_center())))
        check(await title_has(slot, "QA WeChat chat", 3.), "Input reaches the simulated chat transition")
    await drag_to_size(slot, Vector2i(680, 530), label + " after shrinking")
    if fixture:
        check(await title_has(slot, "QA WeChat chat 680x530", 3.), "The test window advertises its smaller size as the new maximum")
    await drag_to_size(slot, Vector2i(940, 660), label + " after growing again")
    if fixture:
        await hit(view.point_for(Vector2(view.source.get_center())))
        check(await title_has(slot, "QA WeChat clicked 940x660", 3.), "Pointer input still reaches the resized chat")
