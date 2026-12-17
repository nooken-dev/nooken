extends "res://qa/editor_test.gd"
const Cards=preload("res://board/cards.gd")
var searcher
var suffix:=""

func settle(t:=.22):
    await create_timer(t).timeout
    await RenderingServer.frame_post_draw

func invoke():
    for down in [true,false]:
        var k=InputEventKey.new()
        k.pressed=down
        k.keycode=KEY_K
        k.physical_keycode=KEY_K
        k.ctrl_pressed=true
        k.alt_pressed=true
        root.push_input(k,true)
        await process_frame
    await settle()

func search(q:String):
    searcher.query.text=q
    searcher.query.text_changed.emit(q)
    await settle(.08)

func top()->Dictionary:
    return searcher.results[0] if searcher.results else {}

func exercise():
    await boot()
    desk=game.modules.editor
    searcher=game.modules.quick_find
    suffix="_small" if root.size.x<1200 else ""
    save("tidal.ts","export const water = 'Tide tables'\n")
    db.projects.studio.files=[{"relative":"tidal.ts"}]
    db.profiles.stars=[{"url":"https://example.org/harbour","title":"Tidal annotations","folder":"Research"}]
    db.profiles.sessions.paper={"urls":["https://example.org/tide?secret=omit","https://example.org/ferry"],
        "titles":["Tidal and moon phases","Ferry timetable"],"current":1}
    var notes=Cards.empty()
    var card=Cards.new_card(db,"note")
    card.title="Tidal height observations"
    card.note="Unpublished details"
    Cards.place(notes,card,1)
    notes.page=0
    db.projects.paper.board=notes
    var pins=db.pin_sources("studio",[{"relative":"tidal.ts","cursor":{"line":1,"column":9}}])
    check(pins.has("pins"),"Create a project marker")
    var source=pins.pins[0].id
    await invoke()
    check(game.mode=="quick_find" and searcher.query.has_focus(),"Ctrl Alt K opens focused local search")
    if failures:await done();return
    check(searcher.buttons.size()==18 and searcher.results.size()>18,"Render a bounded first page")
    await capture("find_home"+suffix)
    await keyboard(KEY_DOWN)
    await keyboard(KEY_PAGEDOWN)
    await keyboard(KEY_PAGEDOWN)
    await keyboard(KEY_PAGEDOWN)
    await settle()
    check(searcher.selected==19 and searcher.buttons.size()==36 and searcher.scroll.scroll_vertical>0,"Paging extends the list and follows selection")
    await search("TIDAL")
    if game.feeds.nested:
        check(searcher.results.size()==4 and not searcher.results.any(func(item): return item.type=="tab"),"Linux indexes files, cards and saved links without importing private browser tabs")
    else:
        check(searcher.results.size()==5,"Project and island files, research, favorites and unvisited tabs share a search")
    check(not game.modules.browser.current_workspace and not desk.launched,"Searching does not instantiate an editor or browse to a web page")
    await capture("find_tide"+suffix)
    if game.feeds.nested:
        await keyboard(KEY_TAB)
        check(searcher.filter=="Windows" and not searcher.results,"Private browser tabs are not running windows")
        await keyboard(KEY_TAB)
        check(searcher.filter=="Chats" and not searcher.results,"Only matching chats and agents appear")
    await keyboard(KEY_TAB)
    check(searcher.filter=="Corners" and searcher.results.size()==1 and top().type=="card","Tab filters to work and research")
    await keyboard(KEY_TAB)
    check(searcher.filter=="Files" and searcher.results.size()==2,"Files group the live pin and project tab")
    await keyboard(KEY_TAB)
    if game.feeds.nested:
        check(searcher.filter=="Web" and searcher.results.size()==1 and top().type=="star","Filter to a saved web link")
        await search("moon FIELD")
        check(searcher.results.is_empty(),"An unvisited legacy tab stays out of the Linux palette")
    else:
        check(searcher.filter=="Web" and searcher.results.size()==2,"Filter to saved and live pages")
        await search("moon FIELD")
        check(top().get("key")=="paper" and not game.modules.browser.current_workspace,"Search words can span a browser title and corner")
    await search("secret=omit")
    check(searcher.results.is_empty() and searcher.action.disabled,"Private query strings do not create search hits")
    await click(searcher.chips.All)
    await search("Unpublished details")
    check(searcher.results.is_empty(),"Card titles are indexed without their bodies")
    await search("height observations")
    await keyboard(KEY_ENTER)
    await settle()
    check(db.active=="paper" and game.mode=="board" and game.modules.board.selected==card.uid and game.modules.board.current.page==1,"Open the intended card on a different sheet and work corner")
    game.close_all()
    await invoke()
    await search("seaside pin")
    check(top().get("id","")==source,"Pins are searchable by their project label")
    if game.feeds.nested:
        game.close_all()
        await _visit_room()
        await _find_worker()
        await done()
        return
    if failures:await done();return
    await click(searcher.action)
    check(game.mode=="editor" and db.active=="studio","Use the pin from another corner")
    var ok=await until(READY+" && ed.getValue().includes('Tide tables')",9500)
    check(ok==true and await until("ed.getPosition().column===9")==true,"Open a source marker at its exact position")
    if not ok:await done();return
    await js("ed.setValue('draft while looking elsewhere')")
    await desk.prepare_quit()
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'k',code:'KeyK',ctrlKey:true,altKey:true,cancelable:true}))")
    await settle(.46)
    check(game.mode=="quick_find" and not desk.showing,"Shortcut reaches the palette from the native editor")
    if game.mode!="quick_find":await done();return
    await keyboard(KEY_ESCAPE)
    await settle()
    check(game.mode=="editor" and await js("ed.getValue()==='draft while looking elsewhere'")==true and desk.dirty(),"Cancel returns to the same dirty buffer")
    game.close_all()
    await invoke()
    await search("tidal.ts workbench")
    check(top().get("type")=="code","Find a saved tab by name and tool")
    await keyboard(KEY_ENTER)
    await settle()
    check(game.mode=="editor" and await js("ed.getValue()==='draft while looking elsewhere'")==true,"Switch back to the existing model")
    game.close_all()
    game.equip("pocket_usb")
    await invoke()
    await search("Seaside computer")
    check(top().get("id","")=="shore" and searcher.visit.visible,"Show the computer and an alternate visit action")
    await keyboard(KEY_ENTER)
    check(game.mode=="item" and db.hand=="pocket_usb","Searching for a computer while holding a drive never inserts it automatically")
    game.close_all()
    game.equip("")
    await invoke()
    await search("Seaside computer")
    await keyboard(KEY_ENTER,true)
    if game.stage.flight.active:await game.stage.flight.finished
    await wait_for_walk()
    await settle()
    check(game.mode=="" and db.player.distance_to(Vector2(2.52,3.09))<2.5,"Ctrl Enter visits the object in the world")
    check(db.shelve({source:"bag"}).is_empty(),"Move a source marker into the archive")
    await invoke()
    await search("tidal.ts archived")
    check(top().get("type")=="archive","Find an archived link")
    await keyboard(KEY_ENTER)
    check(game.mode=="archive" and db.archive.has(source),"Jump to its filing card without automatically restoring")
    game.close_all()
    await invoke()
    await search("Pip prompt")
    await keyboard(KEY_ENTER)
    await settle()
    check(game.mode=="codex" and not game.service.running_id,"Open the agent app without starting a task")
    game.modules.studio.prompt.field.text="Recover this prompt"
    await invoke()
    await keyboard(KEY_ESCAPE)
    await settle()
    check(game.mode=="codex" and game.modules.studio.prompt.field.text=="Recover this prompt" and not game.service.running_id,"A prompt survives a quick search")
    await done()


func _visit_room():
    game.stage.arrive("bay",Vector2(-14.55,.024),0.)
    game.open("quick_find",{"query":"Shell Cottage","filter":"Island"})
    await settle()
    check(top().get("id","")=="cottage" and searcher.visit.visible and searcher.visit.text=="Travel inside",
        "Quick Find offers travel straight inside a distant house")
    await keyboard(KEY_ENTER,true)
    check(game.stage.flight.active,"Ctrl Enter opens the portal")
    if game.stage.flight.active:await game.stage.flight.finished
    check(db.area=="cottage","Quick Find lands inside the selected house")
    game.open("quick_find",{"query":"Shell Cottage","filter":"Island"})
    await settle()
    check(not searcher.visit.visible,"The current room has no travel button")
    await keyboard(KEY_ENTER,true)
    check(game.mode=="quick_find" and not game.stage.flight.active,"Ctrl Enter cannot retrigger travel to the current room")
    game.close_all()

func _find_worker():
    # Linux uses the separate native editor and application windows,
    # covered by linux_corners. Exercise its live agent index here.
    var events = preload("res://qa/turns_test.gd").Streams.new()
    events.real = db.native
    db.info.apps.codex=true
    var jobs = game.service
    var studio = game.modules.studio
    var id: String = jobs.chats.create("studio","Plan the tide timetable")
    studio.activate("studio","codex",{"chat":id})
    studio.prompt.field.text = "Check the schedule"
    db.native=events
    studio.prompt.send.pressed.emit()
    db.native=events.real
    var job: int = jobs.turn_id("studio")
    check(job==91001,"Create a controlled task for search")
    if not job: return
    studio.activate("paper")
    game.open("quick_find",{"filter":"Chats","query":"tide timetable"})
    await settle()
    check(top().get("tag")=="Working" and top().get("chat")==id,"Find running work in another corner")
    jobs._agent_step({"activity":"question","state":"Question",
        "question":{"request":"tide","questions":[{"id":"time","question":"When should we leave?","options":[],"isOther":true}]}},
        "studio",job)
    await settle(.6)
    check(top().get("tag")=="Needs input" and top().get("chat")==id,"An existing search result announces the question")
    await search("waiting")
    check(top().get("chat")==id,"Search for a question without its private contents")
    await keyboard(KEY_ENTER)
    await settle()
    check(game.mode=="pip_activity" and db.active=="studio" and studio.prompt.activity.id==job,"Enter opens the matching harness request")
    game.close_all()
    events.reply(1,{"error":"Task cancelled."},"failed")
    db.native=events
    jobs.timers=0.
    jobs._process(.05)
    db.native=events.real
