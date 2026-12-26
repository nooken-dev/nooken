extends "res://qa/ui_test.gd"
## Exercises the isolated project that becomes the three website exports.
const Platform := preload("res://desktop/platform.gd")


func exercise():
    if not Platform.trial():
        printerr("Stage the trial project before running this test.")
        quit(2)
        return
    await boot("user://offline-preview")
    check(not game.feeds.nested and not game.monitors.workspace,"The trial does not start the Linux desktop")
    check(db.root == "user://offline-preview" and db.objects.has("gift_picture"),"The trial opens the bundled sample")
    var start: Vector2 = db.player
    for step in 12:
        game.stage.walk(.04, Vector2(0,-1),false)
    check(start.distance_to(db.player) > .15,"Walk with the standard island controls")
    var notices: Array[String] = []
    game.ui.notice_posted.connect(func(words: String, _icon: String): notices.append(words))
    await keyboard(KEY_F8)
    check(notices.count(Platform.TRIAL_LINUX_NOTICE) == 1 and game.mode.is_empty(),"F8 shows the Linux notice and keeps the island open")
    var computer: Dictionary = {}
    for item: Dictionary in db.objects.values():
        if item.kind == "computer" and item.area == db.area:
            computer = item
            break
    check(not computer.is_empty(),"The starter island has a computer")
    if not computer.is_empty():
        game.open("computer",{"id":computer.id})
        var button: Button = game.ui.overlay.find_child("OpenMonitors",true,false)
        check(button != null and button.text == "Apps and windows","The trial computer exposes the app control")
        if button:
            button.pressed.emit()
            check(notices.count(Platform.TRIAL_LINUX_NOTICE) == 2 and game.mode == "computer","The app control preserves the current panel")
    game.open("browser")
    check(notices.count(Platform.TRIAL_LINUX_NOTICE) == 3 and game.mode != "browser","The Browser route shows the Linux notice")
    game.open("settings",{"category":"desktop"})
    await process_frame
    var layout: Button = game.ui.overlay.find_child("OpenWindowSettings",true,false)
    check(layout != null and not layout.disabled,"Desktop settings keep the window layout control")
    if layout:
        layout.pressed.emit()
        await process_frame
        var preview: Control = game.ui.overlay.find_child("WindowPreview",true,false)
        var picker: OptionButton = game.ui.overlay.find_child("StockChoice_*default_window_layout",true,false)
        check(preview != null and preview.is_visible_in_tree() and picker != null and picker.item_count > 1,
            "The trial previews window layouts without host apps")
        if preview and picker and picker.item_count > 1:
            picker.select((picker.selected + 1) % picker.item_count)
            picker.item_selected.emit(picker.selected)
            check(preview.get("mode") == picker.get_item_metadata(picker.selected),"The preview follows the selected layout")
    await done()
