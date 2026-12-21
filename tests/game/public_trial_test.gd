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
    await done()
