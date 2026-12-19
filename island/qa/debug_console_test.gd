extends "res://qa/ui_test.gd"

const ITEM := "debug_console"
const SaveIndex := preload("res://core/state.gd")


func exercise() -> void:
    var profiles := profile_root().path_join("debug-console-%d-%d" % [Time.get_ticks_usec(), randi()])
    _check_pocket_delivery(profiles.path_join("spare"))
    var main_path := profiles.path_join("main")
    var existing := _legacy_save(main_path, true)
    await boot(main_path)
    var console_id := _console_id(db)
    if not console_id:
        check(false, "An existing island receives a console")
        await done()
        return
    check(db.objects[console_id].holder == db.LOCKER and db.objects[console_id].slot == 1,
        "A full Pockets sends the console to a free Locker slot")
    var main_index := main_path.path_join("island.json")
    var upgraded: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(main_index))
    var unchanged: Dictionary = upgraded.objects
    unchanged.erase(console_id)
    check(JSON.stringify(unchanged) == JSON.stringify(existing), "Delivery preserves every existing item and its location")
    var revision: int = db.revision
    var saved := FileAccess.get_sha256(main_index)

    game.open("bag", {"locker": true})
    await create_timer(.26).timeout
    await click(game.modules.pockets.item_buttons[console_id])
    if not await tap("UseDebugConsole"): await done(); return
    check(game.mode == "debug_console", "Using the item opens the terminal")
    print("Console QA info message")
    push_warning("Console QA warning message")
    printerr("Console QA error message")
    await create_timer(.48).timeout
    var log_view: TextEdit = game.ui.overlay.find_child("DebugLog", true, false)
    check("Console QA info message" in log_view.text and "Console QA warning message" in log_view.text,
        "The open terminal receives new game output")
    var filter: OptionButton = game.ui.overlay.find_child("DebugLogFilter", true, false)
    filter.select(2)
    filter.item_selected.emit(2)
    check("Console QA error message" in log_view.text and "Console QA warning message" not in log_view.text,
        "The error filter hides warnings")
    var command: LineEdit = game.ui.overlay.find_child("DebugCommand", true, false)
    command.text_submitted.emit("clear")
    check(log_view.text.is_empty(), "Clear empties the console view")

    command.text_submitted.emit("reset")
    if not await tap("CancelQuit"): await done(); return
    check(game.mode == "debug_console" and db.revision == revision, "Reset can be cancelled")
    if not await tap("DebugReset") or not await _reopen(): await done(); return
    check(db.root == main_path and db.revision == revision and _console_id(db) == console_id,
        "Reset reloads the same profile without delivering a second console")

    game.use(console_id)
    if not await tap("DebugFresh") or not await _reopen(): await done(); return
    var test_path: String = db.root
    check(test_path != main_path and db.objects[ITEM].on == "deck", "Start fresh opens a separate starter save")
    check(game.stage.nodes.has(ITEM) and game._world_action(ITEM) == game.WorldAction.APPROACH,
        "A new island's placed console has a visible prop and normal approach action")
    check(FileAccess.get_sha256(main_index) == saved, "Start fresh leaves the main island index intact")
    game.use(ITEM)
    if not await tap("DebugMain") or not await _reopen(): await done(); return
    check(db.root == main_path and db.objects[console_id].holder == db.LOCKER, "Returning reopens the original save")
    check(FileAccess.file_exists(test_path.path_join("island.json")), "The test save stays on disk")
    await done()


func _console_id(profile) -> String:
    for item: Dictionary in profile.objects.values():
        if item.kind == ITEM: return item.id
    return ""


func _legacy_save(path: String, full: bool) -> Dictionary:
    var profile := SaveIndex.new()
    var issue := profile.setup(path)
    check(issue.is_empty(), "Create a disposable island")
    if issue: return {}
    var placed := [profile.create("chair", "landing_chair", profile.player),
        profile.at_slot(profile.create("usb", "locker_drive"), profile.LOCKER)]
    if full:
        var bar := profile.pocket_bar()
        for i in bar.size():
            if not bar[i]: placed.append(profile.at_slot(profile.create("usb"), "bag", i))
    issue = profile.change({"pocket_slots": profile.pocket_slots, "remove": [ITEM], "put": placed})
    check(issue.is_empty(), "Save an older island with no console and a furnished starting point")
    profile.settings.erase("debug_console_delivered")
    profile.settings.souvenirs = true
    profile.settings.where = ["bay", .16, 8.3, .02]
    profile.persist("settings", profile.settings)
    var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path.path_join("island.json")))
    return index.objects


func _check_pocket_delivery(path: String) -> void:
    _legacy_save(path, false)
    var profile := SaveIndex.new()
    var issue := profile.setup(path)
    check(issue.is_empty(), "Open an old island with a free pocket")
    if issue: return
    var id := _console_id(profile)
    check(id != "" and profile.objects[id].holder == "bag" and profile.pocket_bar()[4] == id,
        "Delivery uses the first free pocket without moving any starter items")
    if not id: return
    check(profile.change({"pocket_slots": profile.pocket_slots, "remove": [id]}).is_empty(), "Remove the delivered console")
    profile = null
    profile = SaveIndex.new()
    check(profile.setup(path).is_empty() and not _console_id(profile), "A removed console does not come back on the next launch")


func tap(id: String) -> bool:
    await create_timer(.26).timeout
    var button := game.ui.overlay.find_child(id, true, false) as Button
    check(button != null and not button.disabled, "Control is available: " + id)
    if not button or button.disabled: return false
    await click(button)
    return true


func _reopen() -> bool:
    var previous: int = game.get_instance_id()
    db = null
    if not await tap("ApproveQuit"): return false
    var deadline := Time.get_ticks_msec() + 18000
    while Time.get_ticks_msec() < deadline:
        await process_frame
        if is_instance_valid(current_scene) and current_scene.get_instance_id() != previous \
                and current_scene.get("initialized"):
            game = current_scene
            db = game.db
            return true
    check(false, "The island finished reloading")
    quit(1)
    return false
