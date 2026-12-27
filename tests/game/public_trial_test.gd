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
    await keyboard(KEY_F8)
    check(game.mode == "trial_apps","F8 opens the trial app dialog")
    await keyboard(KEY_F8)
    await keyboard(KEY_ESCAPE)
    check(game.mode.is_empty(),"Repeated F8 needs only one dismissal to return to the island")
    var computer: Dictionary = {}
    for item: Dictionary in db.objects.values():
        if item.kind == "computer" and item.area == db.area:
            computer = item
            break
    check(not computer.is_empty(),"The starter island has a computer")
    if not computer.is_empty():
        game.open("computer",{"id":computer.id})
        for name in ["OpenMonitors","DeskT3","DeskBrowser","DeskWeChat","DeskWeb"]:
            var button: Button = game.ui.overlay.find_child(name,true,false)
            check(button != null,"The computer offers "+name)
            if not button: continue
            button.pressed.emit()
            await process_frame
            var explanation: Label = game.ui.overlay.find_child("TrialAppExplanation",true,false)
            var dismiss: Button = game.ui.overlay.find_child("DismissTrialApps",true,false)
            check(game.mode == "trial_apps" and explanation and "Windows or Mac apps" in explanation.text and dismiss,
                name+" explains that this demo cannot manage host apps")
            if dismiss: dismiss.pressed.emit()
            await process_frame
            check(game.mode == "computer" and game.args.id == computer.id,"Dismiss returns to the same computer")
        game.modules.computer.open_folder("user://")
        check(game.mode == "trial_apps","External folders show the same notice")
        await keyboard(KEY_ESCAPE)
        game.modules.computer.launch_native("browser")
        check(game.mode == "trial_apps","A direct native launch shows the notice")
        await keyboard(KEY_ESCAPE)
    game.open("browser")
    check(game.mode == "trial_apps","The browser route cannot open a host application")
    game.close_all()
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
