extends "res://qa/ui_test.gd"
## Run with a real renderer. All files and buildings stay in the QA profile.
const Bridge := preload("res://desktop/agent_bridge.gd")
const World := preload("res://desktop/agent_world.gd")
const Kit := preload("res://plugins/bundled/meetings/kit.gd")
var bridge := Bridge.new()
var room


func ask(tool: String, args := {}) -> Dictionary:
    return bridge._call_tool("puffin_" + tool,args)


func press(key: String) -> void:
    await create_timer(.26).timeout
    var button = game.ui.find_child(key,true,false)
    check(is_instance_valid(button) and button.is_visible_in_tree(),key + " is visible")
    if is_instance_valid(button): await click(button)
    await create_timer(.22).timeout


func export_copy(id: String, table: String, x: float) -> void:
    var result := ask("present",{"id":id,"action":"export","on":table,"x":x,"z":-.23})
    check(result.get("export",{}).get("state")=="pending","Export starts asynchronously")
    if result.has("error"):
        print(result)
        return
    for i in 160:
        await create_timer(.06).timeout
        var status: Dictionary = ask("meetings",{"id":id}).get("export",{})
        if status.get("state") != "pending":
            print("Export ",status)
            check(status.get("destination")=="surface","Export landed on the table")
            return
    check(false,"Export finished")


func check_recording(ids: Dictionary, slides: Array) -> void:
    var drawer := World.placed(db,ids.drawer)
    check(db.transfer("gift_tape",drawer.id).is_empty(),"Put the movie in the meeting drawer")
    room.source_access._share_sources(drawer.id)
    game.close_all()
    var boxes: Array = ask("meeting_sources").get("containers",[])
    if not boxes:
        check(false,"Share the recording")
        return
    var media: Array = ask("meeting_sources",{"container":boxes[0].container}).sources
    var content := {"title":"Harbour link","slides":slides,"video":media[0].source}
    check(ask("meeting_material",{"id":ids.display,"content":content}).get("saved",false),"Cue a recording on the deck")
    var tv := World.placed(db,ids.display)
    game.use(tv.id)
    await press("PlayRecording")
    for i in 60:
        if room.av.texture(tv.id): break
        await create_timer(.05).timeout
    check(room.av.texture(tv.id)!=null and room.av.playing(tv.id),"Decode and present the cued recording")
    check(ask("present",{"id":ids.display,"action":"pause"}).has("action") and room.av.paused(tv.id),"Pause via agent")
    await capture("movie")
    ask("present",{"id":ids.display,"action":"stop"})
    check(not room.av.source(tv.id) and room.prints.has(tv.id),"Return to slides after the recording")
    game.close_all()


func exercise():
    var base := OS.get_environment("PUFFIN_WORKSPACE_QA")
    if base: OUT = base + "/"
    DirAccess.make_dir_recursive_absolute(OUT)
    await boot(profile_root().path_join("meeting-" + str(Time.get_ticks_usec())))
    game.add_child(bridge)
    bridge.game = game
    room = game.plugins.plugin("puffin.meetings")
    for kind in Kit.PORTRAITS:
        check(game.ui.Art.icon(kind,5) != null,"Catalog thumbnail for " + kind)
    check(ask("meeting_sources").has("error"),"No default access to the player's files")
    var request := {"topic":"Harbour link", "subtitle":"North shore  ·  Project review",
        "slides":[{"title":"A shorter crossing","subtitle":"North shore  ·  Project review",
            "bullets":["Connect the two landing stages","Keep the beach open"],"notes":"Compare routes."},
            {"title":"The pilot","table":[["Stage","Owner"],["Survey","Pip"],["Test","Kai"]]}],
        "markdown":"# Harbour link\n\n- [ ] Survey the route\n- [ ] Bring a map\n"}
    var before: int = db.objects.size()
    var at: Dictionary = ask("home_plots").items[0]
    var batch := [{"key":"office","kind":"house","x":at.x,"z":at.z},
        {"key":"base","room":"office","kind":"conference_table","x":0,"z":0},
        {"kind":"handout","on":"base","x":.41,"z":.21,"content":{"markdown":"# Test"}}]
    check(ask("furnish",{"items":batch,"preview":true}).get("pieces")==3,"Keyed shell and mounted props")
    batch[2].on = "nowhere"
    check(ask("furnish",{"items":batch}).has("error") and db.objects.size()==before,"No partial writes for a missing parent")
    var empty := ask("furnish",{"items":[batch[0]]})
    if empty.get("saved",false):
        var in_place := ask("prepare_meeting",{"topic":"Team sync","area":empty.objects.office,"preview":true})
        check(in_place.get("pieces")==13,"Furnish an existing room without another building")
        ask("history",{"action":"undo"})
    else: check(false,"Place an empty room")
    var invalid := request.merged({"elements":[{"type":"arrow","x":25,"y":120,"w":-97,"h":0}]})
    check(ask("prepare_meeting",invalid).has("error"),"Reject off-board strokes")
    var result := ask("prepare_meeting",request.merged({"preview":true}))
    print("Preview ",result)
    check(result.get("saved")==false and db.objects.size()==before,"Preview is atomic and leaves no objects")
    if result.has("error"):
        await done()
        return
    result = ask("prepare_meeting",request)
    check(result.get("saved")==true and result.get("pieces",0)>=12,"Furnish a new studio")
    if not result.get("saved",false):
        print(result)
        await done()
        return
    var ids: Dictionary = result.objects
    var tv := World.placed(db,ids.display)
    var board := World.placed(db,ids.board)
    var table := World.placed(db,ids.table)
    check(World.placed(db,ids.handout).on==table.id and tv.area==table.area,"Handout mounted in the new room")
    check(ask("meetings",{"id":ids.display}).get("content",{}).get("slides",[]).size()==2,"Agent can verify its deck")
    check(ask("history",{"action":"undo"}).get("action")=="undo" and db.objects.size()==before,"Undo whole setup")
    check(ask("history",{"action":"redo"}).get("action")=="redo" and db.objects.has(tv.id),"Restore whole setup")
    var extra := {"area":ids.room,"items":[{"kind":"floor_plant","x":0,"z":0}]}
    check(ask("furnish",extra).has("error"),"Reject collisions even in a remote room")
    extra.items = [{"kind":"plant","x":-1.22,"z":0,"on":ids.table}]
    check(ask("furnish",extra).get("saved",false),"Add decoration to existing table remotely")
    await export_copy(ids.display,ids.table,-.33)
    await export_copy(ids.handout,ids.table,.94)
    check(ask("present",{"id":ids.display,"action":"ready"}).get("action")=="ready","Agent invites the player")
    await capture("invite")
    await press("ReviewMeeting")
    await capture("library")
    await press("VisitRoom")
    await create_timer(.83).timeout
    check(db.area==tv.area and room.prints.size()==4,"Four in-room displays are rendered")
    await capture("room")
    for print_entry: Dictionary in room.prints.values():
        check(print_entry.view.render_target_update_mode==SubViewport.UPDATE_DISABLED,"Static material stops rendering")
    if db.area != tv.area:
        await done()
        return
    game.use(tv.id)
    await capture("slide")
    await press("NextSlide")
    check(ask("meetings",{"id":ids.display}).get("page")==2,"Mouse advances the same deck the agent sees")
    await keyboard(KEY_LEFT)
    check(room.index(tv)==0,"Arrow keys present slides")
    check(ask("present",{"id":ids.display,"action":"next"}).get("page")==2,"Agent advances while reviewing")
    await capture("table")
    await press("CloseMeeting")
    game.use(tv.id)
    await press("TVSources")
    await capture("sources")
    game.close_all()
    game.use(board.id)
    await capture("whiteboard")
    var editor = game.ui.find_child("BoardEditor",true,false)
    if editor:
        var items: Array = editor.elements()
        items[-1].checked = true
        editor.setup(items)
    await press("SaveBoard")
    check(db.objects[board.id].meeting.elements[-1].get("checked",false),"Player can update an agent checklist")
    check(not ask("meetings",{"id":ids.board}).has("content"),"Player edits stay private")
    var art := {"title":"Survey","elements":[{"type":"sticky","x":55,"y":53,"text":"Map the beach"}]}
    check(ask("meeting_material",{"id":ids.board,"content":art}).get("saved",false),"Update an individual board")
    game.use(World.placed(db,ids.handout).id)
    await capture("brief")
    await press("CloseMeeting")
    game.open("phone", {"phone_tab":"island"})
    await capture("phone")
    var tile: Control = game.ui.find_child("PhoneToolMeetings",true,false)
    var tray: Control = game.ui.find_child("PhoneScroll",true,false)
    check(tile != null and tray != null and tile.is_visible_in_tree()
        and tray.get_global_rect().grow(1.).encloses(tile.get_global_rect()),"Meeting shortcut fits inside the phone tray")
    await press("PhoneToolMeetings")
    check(game.mode=="meetings","Open review library from phone")
    game.close_all()
    await check_recording(ids,request.slides)
    await game.enter_room("bay")
    check(room.prints.is_empty(),"Release inactive displays")
    await done()
