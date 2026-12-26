extends "res://qa/ui_test.gd"
## Exercise the desktop shortcut and Launcher rows with real, disposable apps.
const Apps := preload("res://desktop/linux_apps.gd")


func _open_launcher(query: String) -> bool:
    for down in [true,false]:
        var event := InputEventKey.new()
        event.keycode = KEY_K
        event.physical_keycode = KEY_K
        event.ctrl_pressed = true
        event.alt_pressed = true
        event.pressed = down
        root.push_input(event,true)
        await process_frame
    await create_timer(.3).timeout
    var finder = game.modules.quick_find
    if game.mode != "quick_find" or not finder.query.has_focus():
        check(false,"Ctrl + Alt + K opens Launcher and focuses search")
        return false
    for letter in query:
        var event := InputEventKey.new()
        event.keycode = letter.to_upper().unicode_at(0)
        event.physical_keycode = event.keycode
        event.unicode = letter.unicode_at(0)
        event.pressed = true
        root.push_input(event,true)
        await process_frame
        event.pressed = false
        root.push_input(event,true)
        await process_frame
    return true


func _windows(kind: String) -> Array:
    return game.monitors.workspace.all_windows().filter(func(row): return row.kind == kind and row.state == "live")


func _wait_windows(kind: String, count: int) -> Array:
    var windows := _windows(kind)
    var deadline := Time.get_ticks_msec() + 12000
    while windows.size() < count and Time.get_ticks_msec() < deadline:
        await create_timer(.08).timeout
        windows = _windows(kind)
    return windows


func _launch(kind: String, query: String, count: int, pointer := false) -> Array:
    if not await _open_launcher(query): return []
    var finder = game.modules.quick_find
    if finder.results.is_empty():
        check(false,"Launcher finds " + query)
        return []
    var selected: Dictionary = finder.results[finder.selected]
    check(selected.type == "launcher" and selected.kind == kind,
        "%s search selects the app at launch %d (got %s)" % [query,count,selected.type])
    if pointer:
        await click(finder.buttons[finder.selected])
    else:
        await keyboard(KEY_ENTER)
    var windows := await _wait_windows(kind,count)
    check(windows.size() == count,"%s launch %d leaves %d managed windows" % [query,count,windows.size()])
    return windows


func exercise() -> void:
    var sandbox := OS.get_environment("NOOKEN_WORKSPACE_QA")
    if not OS.is_debug_build() or OS.get_name() != "Linux" or not sandbox.is_absolute_path() \
            or not FileAccess.file_exists(sandbox.path_join("page.html")) \
            or DirAccess.dir_exists_absolute(sandbox.path_join("island")):
        quit(2)
        return
    await boot(sandbox.path_join("island"))
    game.force_input = true
    game.modules.app_library.refresh()
    var deadline := Time.get_ticks_msec() + 6000
    while not Apps.available("chrome") and Time.get_ticks_msec() < deadline:
        await create_timer(.05).timeout
    if not Apps.available("chrome"):
        check(false,"Installed Google Chrome is discoverable")
        await done()
        return

    var first := await _launch("chrome","chrome",1)
    var latest := await _launch("chrome","chrome",2,true)
    latest = await _launch("chrome","chrome",3)
    check(not first.is_empty() and latest.any(func(row): return row.token == first[0].token),
        "Opening more Chrome windows preserves the first one")
    if not first.is_empty() and await _open_launcher("chrome"):
        await keyboard(KEY_TAB)
        var finder = game.modules.quick_find
        var index: int = finder.results.find_custom(func(row): return row.get("token") == first[0].token)
        check(finder.filter == "Windows" and index >= 0,"The original Chrome window is still in the Windows filter")
        if index >= 0:
            for step in index: await keyboard(KEY_DOWN)
            await keyboard(KEY_ENTER)
            check(game.feeds.info(game.feeds.active).get("token") == first[0].token and _windows("chrome").size() == latest.size(),
                "Opening a Windows result focuses that exact Chrome window")
    if await _open_launcher("chrome"):
        await keyboard(KEY_TAB)
        await keyboard(KEY_ENTER,false,true)
        var windows := await _wait_windows("chrome",4)
        check(windows.size() == 4,"Shift + Enter on a Windows result opens another Chrome window")
    await _launch("editor","mousepad",1)
    await _launch("editor","mousepad",2)
    for slot in game.feeds.clients.keys(): game.feeds.close_app(slot)
    await done()
