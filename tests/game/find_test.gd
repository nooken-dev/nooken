extends "res://qa/ui_test.gd"
const Cards=preload("res://features/board/cards.gd")
const Index=preload("res://runtime/find_index.gd")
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

func _retarget_row() -> void:
    var first: Button = searcher.buttons[0]
    var motion := InputEventMouseMotion.new()
    motion.position = searcher.buttons[1].get_global_rect().get_center()
    motion.global_position = motion.position
    root.push_input(motion,true)
    await process_frame
    check(searcher.buttons[1].is_hovered(),"Hover the second suggestion")
    await search("c")
    check(not searcher.buttons[1].is_hovered() and searcher.buttons[0] == first,
        "Typing clears the previous result's hover and tooltip without rebuilding adjacent hits")
    await search("footsteps")
    check(top().type == "setting" and searcher.buttons[0] == first,
        "Typing reuses the first hit even when a suggestion becomes a setting")
    await search("Seaside computer")
    var hit: Button = searcher.buttons[0]
    var contents := hit.get_parent().find_child("Contents",true,false)
    var labels := contents.find_children("*","Label",true,false)
    var travel := contents.find_children("*","Button",true,false)
    check(hit == first and hit.tooltip_text == top().title + "\n" + top().detail
        and hit.accessibility_name == top().action + " " + top().title + " · " + top().detail + " · " + top().tag
        and labels.size() == 3 and labels[0].text == top().title and labels[1].text == top().detail
        and labels[2].text == top().tag and travel.size() == 1
        and travel[0].accessibility_name == searcher.visit.text + " · " + top().title,
        "A reused hit shows the current labels, accessible name, tooltip and travel action")
    await search("")
    hit = searcher.buttons[0]
    check(hit == first and searcher.query.has_focus() and not searcher.visit.visible
        and hit.get_parent().find_children("*","Button",true,false).size() == 1
        and searcher.list.has_node("More"), "Clearing restores the suggestions without an old travel action")

func _ranking() -> void:
    var index := Index.new()
    var book := {"type":"thing", "title":"Chrome handbook", "tag":"Book", "detail":"Island"}
    var manual := {"type":"thing", "title":"Chrome manual", "tag":"Book", "detail":"Island"}
    var live := {"type":"window", "title":"Chrome", "tag":"Open", "detail":"Desk 2",
        "kind":"chrome", "app_name":"Google Chrome", "instance":0, "token":"live"}
    var recent := {"type":"window", "title":"Notes", "tag":"Recent", "detail":"Desk 1",
        "kind":"chrome", "app_name":"Chrome", "instance":1}
    var chrome := {"type":"launcher", "title":"Google Chrome", "tag":"App", "kind":"chrome", "detail":""}
    var code := {"type":"launcher", "title":"Visual Studio Code", "tag":"App", "kind":"editor", "detail":""}
    var guide := {"type":"app", "title":"Guide", "tag":"Tool", "page":"help", "detail":""}
    var archived := {"type":"archive", "title":"Chrome notes", "tag":"Archived", "detail":""}
    var setting := {"type":"setting", "title":"Gráficos", "tag":"Settings", "detail":"",
        "category":"graphics", "destination":""}
    # A high partial score must never outrank an exact match or a quick access row.
    index.add(book,"",300)
    index.add(live,"google chrome profile 1",62)
    index.add(recent,"chrome profile 2",15)
    index.add(chrome,"",25)
    index.add(code,"",25)
    index.add(guide,"",24)
    index.add(archived,"",-4)
    index.add(setting,"graphics",21)
    index.add(manual,"",300)
    var usage := preload("res://runtime/launcher_usage.gd").new()
    usage.setup({"settings":{"launcher_usage":{"app:chrome":{"weight":.25}, "app:editor":{"weight":.25},
        "tool:help":{"weight":.250000001}}}})
    var weights := usage.scores(0.)
    var home := index.find("", "All", weights)
    check(home == [guide,chrome,code,live,book,manual,recent,archived] and is_same(home[1],chrome)
        and guide.suggestion > chrome.suggestion and chrome.suggestion == .25
        and live.quick_access and not recent.quick_access and not live.suggestion,
        "Suggestions retain full precision, then rank and insertion order, ahead of running windows")
    check(index.find("  CHROME ", "All", weights) == [chrome,live,recent,book,manual,archived]
        and chrome.score == 202 and live.score == 263 and recent.score == 167 and book.score == 409
        and chrome.exact and not book.exact and not chrome.quick_access and not chrome.suggestion,
        "An exact launcher beats its windows and clears suggestion state while typing")
    check(index.find("c", "Web", weights) == [live,chrome,recent]
        and live.score == 173 and chrome.score == 74 and recent.score == 17 and not live.exact,
        "Single letters score prefixes, substrings and terms separately")
    check(index.find("chrome 2", "Windows") == [recent], "A desk number cannot substitute for a profile")
    check(index.find("google   chrome", "All") == [chrome,live] and chrome.score == 249 and live.exact,
        "Multiple words score individually and match the normalized app name")
    check(index.find("vsc", "Tools", weights) == [code] and code.score == 3, "Abbreviations retain the usage bonus")
    check(index.find("graphics", "Tools") == [setting] and setting.exact and setting.score == 171,
        "An untranslated category key still ranks as exact")
    check(index.find("  ", "Tools", usage.scores(1.)) == [chrome,code,guide]
        and not guide.suggestion and chrome.quick_access and not chrome.exact and chrome.score == 25,
        "Clearing the query respects decay below the suggestion threshold and restores base scores")
    var files := {"type":"command", "command":"files", "title":"Files", "tag":"Action", "detail":""}
    var nautilus := {"type":"launcher", "kind":"nautilus", "title":"Files", "tag":"App", "detail":""}
    index.add(files,"finder",23)
    index.add(nautilus,"finder",20)
    check(index.find("finder", "Tools") == [nautilus,files] and nautilus.exact and files.exact,
        "Finder matches both file manager aliases and prefers the installed app")

func exercise():
    await boot()
    _ranking()
    var index = Index.new()
    for name in ["KiCad Schematic Editor (Standalone)", "Visual Studio Code", "Firefox"]:
        index.add({"type":"launcher", "tag":"App", "kind":name.to_lower(), "title":name, "detail":""}, "", 1)
    check(index.find("tidal","All").is_empty(), "Scattered letters across unrelated words do not match a file query")
    check(index.find("vsc","All").any(func(row): return row.title == "Visual Studio Code")
        and index.find("ff","All").any(func(row): return row.title == "Firefox")
        and index.find("schmtc","All").any(func(row): return row.title.begins_with("KiCad")),
        "Keep app initials and abbreviations within a word")
    prepare_pockets() # Leave space for the project marker alongside the starter items.
    searcher=game.modules.quick_find
    suffix="_small" if root.size.x<1200 else ""
    FileAccess.open(db.project().path.path_join("tidal.ts"),FileAccess.WRITE).store_string("export const water = 'Tide tables'\n")
    db.projects.studio.files=[{"relative":"tidal.ts"}]
    var notes=Cards.empty()
    var card=Cards.new_card(db,"note")
    card.title="Tidal height observations"
    card.note="Unpublished details"
    Cards.place(notes,card,1)
    notes.page=0
    var ref=Cards.new_card(db,"web")
    ref.title="Tidal annotations"
    ref.url="https://example.org/harbour"
    ref.quote=""
    Cards.place(notes,ref,0)
    db.projects.paper.board=notes
    var pins=db.pin_sources("studio",[{"relative":"tidal.ts","cursor":{"line":1,"column":9}}])
    check(pins.has("pins"),"Create a project marker")
    var source=pins.pins[0].id
    await invoke()
    check(game.mode=="quick_find" and searcher.query.has_focus(),"Ctrl Alt K opens focused local search")
    if failures:await done();return
    check(searcher.buttons.size()==18 and searcher.results.size()>18,"Render a bounded first page")
    check(searcher.action.icon != null and searcher.action.text == top().action,
        "Use an Enter icon and leave the action label free of shortcut characters")
    var action_rect: Rect2 = searcher.action.get_global_rect()
    await capture("find_home"+suffix)
    await _retarget_row()
    await keyboard(KEY_DOWN)
    await keyboard(KEY_PAGEDOWN)
    await keyboard(KEY_PAGEDOWN)
    await keyboard(KEY_PAGEDOWN)
    await settle()
    check(searcher.selected==19 and searcher.buttons.size()==36 and searcher.scroll.scroll_vertical>0,"Paging extends the list and follows selection")
    var letter := InputEventKey.new()
    letter.unicode = "c".unicode_at(0)
    letter.pressed = true
    root.push_input(letter,true)
    await settle(.08)
    check(searcher.selected == 0 and searcher.scroll.scroll_vertical == 0 and searcher.buttons.size() == 18
        and searcher.scroll.get_v_scroll_bar().max_value == searcher.list.size.y,
        "Typing after paging resets the selection, position and scroll range to the new first page")
    await search("TIDAL")
    check(searcher.list.get_child_count()==4 and searcher.query.has_focus(),
        "Narrowing the results removes extra hits and More without losing search focus")
    check(searcher.action.get_global_rect().is_equal_approx(action_rect),
        "The primary Launcher action stays put as the selected result changes")
    check(searcher.results.size()==4,"Search project files, island files and research cards")
    check(not game.pages.has("browser") and not game.pages.has("editor"),"Quick find leaves apps closed while searching")
    await capture("find_tide"+suffix)
    if game.feeds.nested:
        await keyboard(KEY_TAB)
        check(searcher.filter=="Windows" and not searcher.results,"Private browser tabs are not running windows")
        await keyboard(KEY_TAB)
        check(searcher.filter=="Agents" and not searcher.results,"Only matching agent apps and windows appear")
    await keyboard(KEY_TAB)
    check(searcher.filter=="Files" and searcher.results.size()==2,"Files group the live pin and project file")
    await keyboard(KEY_TAB)
    check(searcher.filter=="Web" and searcher.results.size()==1 and top().type=="card","Filter to a saved web reference")
    await search("secret=omit")
    check(searcher.results.is_empty() and searcher.action.disabled,"Private query strings do not create search hits")
    searcher.choose("All")
    await search("Unpublished details")
    check(searcher.results.is_empty(),"Card titles are indexed without their bodies")
    await search("height observations")
    await keyboard(KEY_ENTER)
    await settle()
    check(db.active=="paper" and game.mode=="board" and game.modules.board.selected==card.uid and game.modules.board.current.page==1,"Open the intended card on a another saved research board")
    game.close_all()
    await invoke()
    await search("seaside pin")
    check(top().get("id","")==source,"Pins are searchable by their project label")
    if game.feeds.nested:
        game.close_all()
        await _visit_room()
        await done()
        return
    if failures:await done();return
    await search("tidal.ts project file")
    check(top().get("type")=="code","Find a remembered file by name")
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
    db.projects.studio.chats = {"old":{"name":"Legacy tide thread"}}
    await invoke()
    await search("Legacy tide thread")
    check(searcher.results.is_empty(),"Retired chat records are preserved and omitted from search")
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
