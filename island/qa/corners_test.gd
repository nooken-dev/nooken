extends "res://qa/ui_test.gd"
## No linked folder, live site or desktop program is used. All work data lives
## under the unique QA island created by ui_test.gd.
const Layout = preload("res://ui/corner_order.gd")
var studio
var stamp: String

class Mock:
    var settings = {"project_order":["b","missing","a","a","c"]}
    var projects = {"a":{}, "b":{}, "c":{}}
    var active = "a"
    var writable = true
    func persist(_group, _data): return writable

func storage_rules():
    var fake = Mock.new()
    var layout = Layout.new()
    layout.read(fake)
    check(layout.slots == ["b","a","c","","",""], "Read older shortcut order and discard stale IDs")
    check(layout.assign(fake,"a",4), "Assign into a blank position")
    layout.read(fake)
    check(layout.slots == ["b","","c","","a",""], "Gaps survive reload")
    fake.writable=false
    var before=fake.settings.duplicate(true)
    check(not layout.assign(fake,"c",0) and not layout.put_away(fake,"b","a"), "Refused preference write is reported")
    check(fake.settings==before and layout.slots==before.corner_slots and layout.away.is_empty(), "Failed changes are not applied")
    fake.writable=true
    fake.settings.corner_slots=["b","b","missing","a","c","x","a"]
    fake.settings.corners_away={"b":3,"missing":4}
    layout.read(fake)
    check(layout.slots==["","","","a","c",""] and layout.away=={"b":3}, "Repair duplicate, missing and hidden slot entries")
    check(layout.bring_back(fake,"b") and layout.slots[3]=="a" and "b" not in layout.slots, "A restored project cannot take over an occupied key")

func settle():
    await create_timer(.24).timeout
    await RenderingServer.frame_post_draw

func bounds(node:Control, frame:Rect2, issues:Array):
    if not node.is_visible_in_tree():return
    if not frame.grow(2.).encloses(node.get_global_rect()):issues.append([node.get_class(),node.get_global_rect()])
    if node is ScrollContainer or node is TextEdit:return
    for child in node.get_children():
        if child is Control:bounds(child,frame,issues)

func scene(tag:String):
    await settle()
    var issues:=[]
    bounds(game.ui.overlay,root.get_visible_rect(),issues)
    check(issues.is_empty(),"Window fits · "+tag)
    if issues:print(issues.slice(0,6))
    root.get_texture().get_image().save_png(OUT+"corners_"+stamp+"_"+tag+".png")

func search_for(words:String):
    studio.find_box.grab_focus()
    studio.find_box.text=words
    studio.find_box.text_changed.emit(words)
    await process_frame
    await process_frame

func examples():
    var titles=["Tide calendar","Pattern library","Media shelf","Gardening journal","Market stand",
        "Island guide","Winter lights","Clouds & constellations","Lunch menu","Lighthouse keeper"]
    for i in titles.size():
        var id="demo%d"%i
        var folder=db.root.path_join("Corners").path_join("Cove %d"%i)
        DirAccess.make_dir_recursive_absolute(folder)
        var item=db.project_entry(titles[i],folder)
        item.style=i%6
        db.projects[id]=item
    var last=db.projects.demo9
    last.notes="Amber chart for the north headland."
    last.files=["notes.txt"]
    last.thread="synthetic thread"
    last.draft="Unsent example"
    var data=FileAccess.open(last.path.path_join("notes.txt"),FileAccess.WRITE)
    data.store_string("Original project notes")
    data.close()
    db.projects.studio.resume={"page":"codex"}
    db.profiles.sessions={"demo9":{"urls":["https://example.invalid/one","https://example.invalid/two"]}}
    check(db.persist("projects",db.projects) and db.persist("browser",db.profiles),"Create isolated project and tab fixtures")

func exercise():
    storage_rules()
    await boot()
    stamp=str(root.size.x)
    studio=game.modules.studio
    examples()
    var original=db.projects.demo9.duplicate(true)
    var sessions=db.profiles.sessions.duplicate(true)
    await keyboard(KEY_M)
    await scene("working")
    check(game.mode=="projects" and studio.project_buttons.size()==12,"Open a growing list from the island")
    check(studio.corners.slots.slice(0,2)==["studio","paper"],"Existing shortcuts retain their original projects")
    await click(studio.key_buttons[1])
    await settle()
    check(studio.corners.slots.slice(0,2)==["paper","studio"] and db.active=="studio","Reassign two occupied keys in one click")
    await click(studio.key_buttons[1])
    await settle()
    check(studio.corners.slots[1]=="" and studio.corners.slots[2]=="demo0","Release one key without shifting the rest")
    await click(studio.key_buttons[1])
    await settle()
    await search_for("cove")
    await keyboard(KEY_DOWN)
    check(studio.find_box.has_focus() and studio.selected=="demo1","Navigate matches with Down in the search box")
    await keyboard(KEY_UP)
    check(studio.selected=="demo0","Navigate back with Up")
    await search_for("cOVe 9")
    check(studio.selected=="demo9" and studio.project_buttons.size()==1,"Case-insensitive folder search")
    await search_for("Amber LIGHT")
    check(studio.selected=="demo9" and studio.find_box.has_focus(),"Combine names and notes without losing keyboard focus")
    await scene("filtered")
    await click(studio.key_buttons[1])
    await settle()
    check(studio.corners.slots[1]=="demo9" and "studio" not in studio.corners.slots,"Assign a project beyond the first six")
    await click(studio.put_btn)
    await settle()
    check(studio.project_buttons.is_empty() and not studio.selected,"No stale action buttons after removing the only match")
    await scene("empty")
    await click(studio.away_tab)
    await scene("stored")
    check(studio.selected=="demo9" and studio.put_btn.text=="Bring back" and studio.key_buttons.is_empty(),"Find a put-away project with the same search")
    var fresh=Layout.new()
    var saved=db.prefs("settings")
    fresh.read({"settings":saved,"projects":db.projects,"active":db.active})
    check(fresh.slots==studio.corners.slots and fresh.away.has("demo9") and fresh.slots[1]=="","Independent layout reads durable shortcut and archive state")
    await click(studio.put_btn)
    await settle()
    check(studio.selected=="demo9" and studio.corners.slots[1]=="demo9","Bring back with the previous key if free")
    check(db.projects.demo9==original and db.profiles.sessions==sessions,"Tab references, chat, note and file associations remain attached")
    check(FileAccess.get_file_as_string(original.path.path_join("notes.txt"))=="Original project notes","On-disk project contents are untouched")
    await search_for("Seaside")
    await click(studio.key_buttons[1])
    await settle()
    check(studio.corners.slots[1]=="studio","Return the original desk project to the second slot")
    await click(studio.put_btn)
    await settle()
    check(db.active=="paper" and studio.corners.away.has("studio") and db.prefs("settings").corner=="paper","Putting away the current corner saves a working fallback")
    check(db.objects.shore.project=="studio","Desk assignment survives putting away")
    game.close_all()
    await keyboard(KEY_2,true)
    check(db.active=="paper" and game.mode=="","An empty shortcut never selects another corner")
    game.use("shore")
    await settle()
    check(game.mode=="computer" and db.active=="studio" and studio.corners.slots[1]=="studio","Using the original desk brings back the same project")
    game.close_all()
    await keyboard(KEY_1,true)
    check(db.active=="paper","Ctrl + 1 uses the reassigned project")
    await keyboard(KEY_2,true,true)
    await settle()
    check(db.active=="studio" and game.mode=="codex" and not game.service.running_id,"Shift resumes the right surface without sending a prompt")
    game.close_all()
    game.open("projects",{"view":"demo9"})
    await settle()
    await click(studio.put_btn)
    await settle()
    studio.link_folder(original.path)
    await settle()
    check(studio.viewing_away and studio.selected=="demo9","Reopening the same folder reveals the archived project")
    await click(studio.ready_tab)
    await settle()
    await search_for("no such project")
    await scene("none")
    check(studio.project_buttons.is_empty() and studio.bind_btn==null,"Impossible query never operates on a hidden selection")
    await search_for("")
    for key in studio.corners.visible_keys(false):
        if key!=db.active:studio._put_away(key)
    await settle()
    check(studio.put_btn.disabled and studio.project_buttons.size()==1,"Keep one working corner available")
    await click(studio.away_tab)
    await settle()
    check(studio.project_buttons.size()==11 and db.projects.size()==12,"All completed projects remain addressable")
    game.close_all()
    for i in 240:
        var key="extra%d"%i
        var project=db.project_entry("Decorating the agency art and design studio %d"%i,db.root.path_join("Corners").path_join("History of the sea %d"%i))
        project.notes="Samples from our summer visit. ".repeat(100)
        db.projects[key]=project
    game.open("projects",{"view":"extra239"})
    await scene("many")
    var focused=studio.project_buttons["extra239"].get_global_rect()
    check(studio.scroll.get_global_rect().grow(1.).encloses(focused),"Requested deep project is automatically revealed in the list")
    var sibling=studio.project_buttons.extra230
    await search_for("design")
    check(studio.project_buttons.extra230==sibling,"Filtering reuses unchanged project cards")
    await search_for("design 239")
    check(studio.selected=="extra239" and studio.project_buttons.size()==1,"Narrow the project list to one deep match")
    await search_for("")
    await settle()
    check(studio.scroll.get_global_rect().grow(1.).encloses(studio.project_buttons["extra239"].get_global_rect()),"Clearing the query keeps the deep selection visible")
    game.close_all()
    var linked=db.objects.shore.project
    game.open("projects",{"bind":"shore"})
    await settle()
    await search_for("239")
    await keyboard(KEY_ENTER)
    check(game.mode=="projects" and db.objects.shore.project==linked,"Selecting a result does not silently reassign a desk")
    game.close_all()
    game.open("projects")
    await settle()
    await search_for("239")
    await keyboard(KEY_ENTER)
    check(db.active=="extra239" and game.mode=="","Enter switches to the selected match")
    await done()
