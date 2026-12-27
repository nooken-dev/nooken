extends "res://qa/ui_test.gd"
## Exercise the nested workspace and real panels without launching host apps.
const Catalog := preload("res://desktop/app_catalog_sample.gd")
const TV := preload("res://qa/fixtures/conference_tv_sample.gd")


class Companion extends "res://desktop/companion_displays.gd":
    func app_visibility() -> Dictionary:
        return {0:true}


func _desktop(action: String, slot: int, argument: String) -> Dictionary:
    match action:
        "catalog", "catalog_poll": return Catalog.respond(action, slot, argument)
        "focus": return {"active":slot}
        "resize": return {"requested":true}
    return {}


func _publish(size: Vector2i, serial: int) -> void:
    var frame := ImageTexture.create_from_image(Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8))
    game.feeds._publish_frame(0, frame, [size, frame, serial, 0, 0], Time.get_ticks_usec(), 0)
    game.monitors.screens[0].present(game.feeds.info(0), frame)


func exercise() -> void:
    await boot("", func(app):
        app.feeds.nested = true
        app.feeds.desktop_command_override = _desktop)
    game.force_input = true
    var desk = game.monitors
    var space = desk.workspace
    var feeds = game.feeds
    desk.prepare_screens()
    feeds.clients[0] = {"token":"sample", "kind":"terminal", "instance":0, "computer":"",
        "state":"starting", "width":640, "height":440, "frames":0}
    space.pages.bind(0, "")
    game.open("settings", {"category":"appearance"})
    check(0 not in space.covered_slots(), "Settings allows the first client frame")
    _publish(Vector2i(640, 440), 1)
    feeds.nested = false
    check(0 not in space.covered_slots(), "A non-nested desktop keeps receiving frames")
    feeds.nested = true
    for page: String in ["settings", "quick_find", "bag", "build"]:
        if page != "settings": game.open("launcher" if page == "quick_find" else page)
        check(game.mode == page and 0 in space.covered_slots(),
            "An unseen app with a frame is covered on the island in " + page)
    game.open("plugins")
    check(game.mode == "plugins" and 0 not in space.covered_slots(), "Plugin UI stays live by default")
    game.open("window_settings")
    var preview = game.ui.overlay.find_child("WindowPreview", true, false)
    check(preview and 0 not in space.covered_slots(), "Window layout keeps normal polling")
    var appearance := {"sections":["desktop.windows", "desktop.layout"]}
    game.open("stock_settings", appearance)
    await create_timer(.35).timeout
    preview = game.ui.overlay.find_child("WindowPreview", true, false)
    check(preview and preview._feed and 0 in preview._feed._ids and 0 not in space.covered_slots(),
        "The live appearance preview can read the app immediately")
    game.close_all()
    check(is_instance_valid(game.ui._leaving) and 0 not in space.covered_slots(),
        "The live preview keeps updating while its panel leaves")
    await create_timer(.45).timeout
    check(0 in space.covered_slots(), "Coverage returns once the live preview has left")
    # A plugin can register a page before the built-in handlers are merged.
    var original: Callable = game.pages.bag
    game.pages.bag = game.pages.stock_settings
    game.open("bag", appearance)
    preview = game.ui.overlay.find_child("WindowPreview", true, false)
    check(preview and preview._feed and 0 in preview._feed._ids and 0 not in space.covered_slots(),
        "A replacement page cannot be covered by name alone")
    game.pages.bag = original
    game.open("settings")
    _consumers(space)
    desk.focus_screen(0)
    game.open("launcher")
    check(game.mode == "quick_find" and space.showing and space.views[0].visible and 0 not in space.covered_slots(),
        "A Launcher opened over a visible desktop keeps the app live")
    game.back()
    check(space.showing and feeds.active == 0 and 0 not in space.covered_slots(),
        "Returning from the Launcher restores input to the live window")
    space.set_focus(true)
    game.open("launcher")
    check(game.work_focus.active and space.views[0].visible and 0 not in space.covered_slots(),
        "Launcher over a Work Focus window keeps that window live")
    space.set_focus(false)
    await done()


func _consumers(space) -> void:
    var feeds = game.feeds
    feeds.resize_client(0, Vector2i(720, 480))
    check(0 not in space.covered_slots(), "A pending configure keeps receiving frames behind Settings")
    _publish(Vector2i(720, 480), 2)
    check(feeds.info(0).frames == 2 and 0 in space.covered_slots(), "The resized frame restores coverage")
    game.modules.crew.workers.sample = {"browser_token":"sample"}
    check(0 not in space.covered_slots(), "A worker's browser projection stays live")
    game.modules.crew.workers.erase("sample")
    space.native_windows.pictures[0] = Window.new()
    check(0 not in space.covered_slots(), "Picture-in-picture stays live")
    space.native_windows.pictures[0].free()
    space.native_windows.pictures.erase(0)
    var displays = game.companions
    game.companions = Companion.new()
    check(0 not in space.covered_slots(), "An app visible on a companion display stays live")
    game.companions.free()
    game.companions = displays
    game.monitors.set_spatial_view(true)
    check(game.monitors.screens[0].visible and 0 not in space.covered_slots(), "Headset screens stay live")
    game.monitors.set_spatial_view(false)
    game.share_picker = game.SharePicker.new()
    game.share_picker.sharing = true
    check(0 not in space.covered_slots(), "Screen sharing keeps normal polling")
    game.share_picker.free()
    game.share_picker = null
    game.file_picker = game.Files.new()
    check(0 not in space.covered_slots(), "A transient chooser keeps normal polling")
    game.file_picker.free()
    game.file_picker = null
    game.screenshots().start()
    check(0 not in space.covered_slots(), "A screen capture keeps normal polling")
    game.screenshots()._end_pick()
    check(0 in space.covered_slots(), "Closing transient controls returns to island coverage")
    check(TV.place(game).is_empty(), "Place a Conference TV")
    game.open("conference_tv_sources", {"id":TV.ID})
    var source = game.ui.overlay.find_child("ConferenceTvSource0", true, false)
    if source: source.pressed.emit()
    game.open("bag")
    check(game.stage.screen_source.get(TV.ID) == feeds.texture(0) and 0 not in space.covered_slots(),
        "A Conference TV keeps receiving the window behind Pockets")
    game.modules.conference_tv.stop_all()
