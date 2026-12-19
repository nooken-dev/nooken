extends "res://qa/ui_test.gd"

const ITEM := "debug_console"


func exercise() -> void:
    await boot()
    var main_path: String = db.root
    check(db.objects[ITEM].on == "deck", "A starter island has a console on the tea table")
    check(game._world_action(ITEM) == game.WorldAction.APPROACH, "A placed console uses the normal approach action")
    check(game.stage.nodes.has(ITEM), "The console has a visible prop")
    check(db.transfer(ITEM, db.LOCKER).is_empty(), "The console can be stored")
    var revision: int = db.revision
    var main_index := main_path.path_join("island.json")
    var saved := FileAccess.get_sha256(main_index)

    game.open("bag", {"locker": true})
    await create_timer(.26).timeout
    await click(game.modules.pockets.item_buttons[ITEM])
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
    check(db.root == main_path and db.revision == revision and db.objects[ITEM].holder == db.LOCKER,
        "Reset reloads the same profile and its last saved revision")

    game.use(ITEM)
    if not await tap("DebugFresh") or not await _reopen(): await done(); return
    var test_path: String = db.root
    check(test_path != main_path and db.objects[ITEM].on == "deck", "Start fresh opens a separate starter save")
    check(FileAccess.get_sha256(main_index) == saved, "Start fresh leaves the main island index intact")
    game.use(ITEM)
    if not await tap("DebugMain") or not await _reopen(): await done(); return
    check(db.root == main_path and db.objects[ITEM].holder == db.LOCKER, "Returning reopens the original save")
    check(FileAccess.file_exists(test_path.path_join("island.json")), "The test save stays on disk")
    await done()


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
