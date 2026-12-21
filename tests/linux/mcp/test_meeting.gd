extends "res://qa/ui_test.gd"
## Isolated game used by test_meeting.py. Use ordinary file import and
## placement so that the room can be checked again on a second boot.
var waiting := false
var drawer: Dictionary
var file_count := 0


func imported(result: Dictionary):
    if result.has("error"):
        printerr(result.error)
    else:
        var item: Dictionary = db.at_slot(db.file_item(result),drawer.id)
        var issue: String = db.change({"put":[item]})
        check(not issue, "Import " + item.filename + " " + issue)
        file_count += 1
    waiting = false


func exercise():
    var scratch := OS.get_environment("PUFFIN_QA_PROFILES")
    if not scratch.is_absolute_path() or scratch != OS.get_environment("XDG_RUNTIME_DIR"):
        quit(2)
        return
    await boot(scratch.path_join("profile"))
    if OS.get_environment("READ_BACK") == "yes":
        check(game.plugins.plugin("puffin.meetings") == null, "Disabled choice survived restart")
        check(not db.build_kind_enabled("whiteboard"), "Disabled catalog stays hidden at startup")
        check(game.plugins.set_enabled("puffin.meetings", true).is_empty(), "Re-enable Meetings on the saved island")
        var room: Node = game.plugins.plugin("puffin.meetings")
        var decks := 0
        var custom_banners := 0
        var restored_progress := false
        for obj: Dictionary in db.objects.values():
            if obj.kind == "meeting_banner" and obj.get("meeting",{}).has("image"):
                custom_banners += 1
            if obj.kind == "whiteboard" and obj.get("meeting",{}).get("infinite",false):
                restored_progress = obj.meeting.elements[0].checked and obj.meeting.elements[0].x == -500
            if obj.kind != "meeting_tv": continue
            decks += 1
            check(obj.get("meeting",{}).get("slides",[]).size() == 2, "Deck survived restart")
            check(db.objects.has(obj.area) and obj.meeting.slides[0].notes == "Full bleed", "Room and notes persisted")
            check(obj.meeting.slides[1].notes.length() == 3000, "Long notes survived restart")
            for slide in obj.meeting.slides:
                var path := preload("res://plugins/bundled/meetings/artwork.gd").path(db.root,slide.image)
                check(FileAccess.file_exists(path), "Slide artwork survived restart")
            check(not room.authored(obj), "A new session cannot read prior notes")
        check(decks == 1, "One studio persisted")
        check(custom_banners == 2 and restored_progress, "Both banners and off-page task state survived restart")
        await done()
        return
    var other: String = "bay_" + db.native.uid()
    check(not db.change({"islands":{other:{"name":"Arrivals","style":"alpine"}}}), "Add a second island")
    var plots = db.native.home_plots("bay",db.player,0.)
    var shell: Dictionary = db.create("shop","test_office",plots[-1])
    drawer = db.create("files_drawer","test_drawer",Vector2(-2,-1),0.,0,shell.id)
    drawer.name = "Client ABC"
    check(not db.change({"put":[shell,drawer]}), "Create office and labelled drawer")
    for file in ["brief.md","scope.pdf","concept.png","demo.mp4"]:
        waiting = true
        game.service.request("import",{"path":scratch.path_join(file)},imported)
        while waiting: await process_frame
    check(file_count == 4, "Imported four sources")
    var bridge := preload("res://desktop/agent_bridge.gd").new()
    game.add_child(bridge)
    bridge.setup(game)
    if not game.modules.has("agent_access"): game.install("agent_access","res://desktop/agent_access.gd")
    game.open("agent_access")
    for button in ["ChooseMeetingSources","ReviewMeetingSources","ShareMeetingSources"]:
        game.ui.overlay.find_child(button,true,false).pressed.emit()
    game.close_all()
    FileAccess.open(scratch.path_join("ready"),FileAccess.WRITE).close()
    var until := Time.get_ticks_msec() + 55000
    var toggle := scratch.path_join("meetings-toggle")
    while not FileAccess.file_exists(scratch.path_join("done")) and Time.get_ticks_msec() < until:
        if FileAccess.file_exists(toggle):
            var enabled := FileAccess.get_file_as_string(toggle) == "on"
            DirAccess.remove_absolute(toggle)
            check(game.plugins.set_enabled("puffin.meetings", enabled).is_empty(), "Toggle Meetings in the running island")
            check(game.pages.has("meetings") == enabled and db.build_kind_enabled("whiteboard") == enabled,
                "Meeting pages and catalog entries follow the saved choice")
        await create_timer(.08).timeout
    await done()
