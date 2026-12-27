extends "res://qa/ui_test.gd"
## Exercise native divider input and real profile writes without launching desktop apps.

class SplitDesk extends "res://desktop/workspace.gd":
    func ids(_owner: String, _include_minimized := true) -> Array[int]:
        return [0, 1, 2]

    func room() -> Rect2:
        return Rect2(10, 20, 1200 + tile_gap(), 810)

    func _place_view(_id: int, _target: Rect2, _refresh: bool, _animate: bool) -> void:
        pass

    func refresh_dock() -> void:
        pass


var space: SplitDesk


func _open_desk() -> void:
    space = SplitDesk.new()
    game.add_child(space)
    space.computer = "split-qa"
    space.setup(game.monitors)
    space.showing = true
    space.reflow()


func _drag(pixels: int, index := 0) -> void:
    var bar: Dictionary = space.tiles._bars[index]
    var target: Rect2 = bar.rect
    var density := space.density()
    var press := InputEventMouseButton.new()
    press.button_index = MOUSE_BUTTON_LEFT
    press.pressed = true
    press.position = target.get_center() / density
    check(space.split_input(press) and space._split, "Capture the divider")
    target.position[bar.axis] += pixels
    var motion := InputEventMouseMotion.new()
    motion.position = target.get_center() / density
    var before := space.tiles.frames.duplicate()
    check(space.split_input(motion) and space._guide.visible and space.tiles.frames == before
        and space._guide.get_rect().is_equal_approx(Rect2(target.position / density, target.size / density)),
        "Motion previews the split without changing client frames")
    var release := InputEventMouseButton.new()
    release.button_index = MOUSE_BUTTON_LEFT
    release.position = motion.position
    check(space.split_input(release) and not space._split and not space._guide.visible
        and space.tiles._bars[index].rect == target, "Release commits the exact guide position")


func _drain() -> void:
    var until := Time.get_ticks_msec() + 3000
    while db.settings_autosaving and Time.get_ticks_msec() < until:
        await process_frame
    check(not db.settings_autosaving, "Normal game polling finishes the settings writes")


func _disk() -> Dictionary:
    # A db.prefs() read would itself flush a queued write and mask a stalled writer.
    return JSON.parse_string(FileAccess.get_file_as_string(db.root.path_join("settings.json")))


func _layout(settings: Dictionary) -> Dictionary:
    return settings.get("window_layouts", {}).get(space.computer, {})


func exercise() -> void:
    await boot()
    db.settings.default_window_layout = "tiled"
    _open_desk()
    await _drain()
    _drag(120)
    check(db.settings_autosaving == db.native.has_method("write_preferences"),
        "Release submits the settings write in the background when supported")
    await _drain()
    check(_layout(_disk()) == {"ratio":.6},
        "The saved ratio keeps the inherited layout")

    db.settings.dock_position = "bottom"
    check(db.remember(true), "Submit an earlier preference save")
    _drag(-240)
    _drag(60)
    await _drain()
    var saved := _disk()
    check(_layout(saved) == {"ratio":.45} and saved.get("dock_position") == "bottom",
        "Rapid releases behind an earlier write save the latest split and other settings")

    _drag(120)
    _drag(-60)
    # Use a distinct dictionary like settings restore. Mutating the queued one
    # in place would hide a stale write after the synchronous save.
    var newer: Dictionary = db.settings.duplicate()
    newer.dock_position = "top"
    check(db.persist("settings", newer), "Save another preference synchronously while the split is pending")
    db.settings = newer
    await _drain()
    saved = _disk()
    check(_layout(saved) == {"ratio":.5} and saved.get("dock_position") == "top",
        "A late split write cannot overwrite a newer synchronous save")

    _drag(-120)
    _drag(60)
    saved = db.prefs("settings")
    check(_layout(saved) == {"ratio":.45} and db.prefs("settings") == saved,
        "Consecutive preference reads see the newest queued split")
    _drag(120)
    await _drain()
    check(_layout(_disk()) == {"ratio":.55}, "A release before the next poll after a blocking read reaches disk")

    if db.native.has_method("write_preferences"):
        # Occupy the native slot directly so the next submission is rejected.
        var started: Dictionary = JSON.parse_string(db.native.write_preferences("settings", JSON.stringify(db.settings)))
        check(started.get("ok", false), "Start a competing native settings write")
        _drag(-60)
        check(not db.settings_autosaving and _layout(_disk()) == {"ratio":.5},
            "A rejected submission falls back to a synchronous write of the latest ratio")

    space.set_layout("dwindle")
    check(not db.settings_autosaving and _layout(_disk()) == {"layout":"dwindle", "tiled":true, "ratio":.5},
        "An explicit layout selection still saves synchronously")
    _drag(-120)
    _drag(240)
    _drag(60, 1)
    var folder: String = db.root
    space.free()
    game.quittable = true
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await boot(folder)
    _open_desk()
    check(space.layout_name == "dwindle" and not space.follows_default and is_equal_approx(space.ratio, .6),
        "Immediate shutdown and reopen restore the explicit layout and root ratio")
    space.free()
    await done()
