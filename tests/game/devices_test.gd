extends SceneTree
## Exercise the saved dashboard using a disposable island and a browser stub.
const App=preload("res://runtime/island.gd")
const U=preload("res://ui/paint.gd")
var OUTPUT := ProjectSettings.globalize_path("res://../target/devices").simplify_path()+"/"
var game
var db
var devices
var bad:=0
var checked:=0
var opened_urls: Array[String] = []
var path:=OUTPUT.path_join("case-%s-%s"%[Time.get_ticks_usec(),randi()])

func _initialize():
    call_deferred("run")

func check(condition:bool,message:String):
    checked+=1
    if condition:print("PASS ",message)
    else:
        bad+=1
        printerr("FAIL ",message)

func boot():
    game=App.new()
    game.feeds.nested=false
    game.qa_path=path
    root.add_child(game)
    await game.started
    for i in 100:
        if not game.service.first_install:break
        await create_timer(.05).timeout
    await create_timer(.62).timeout
    db=game.db
    devices=game.modules.devices
func run():
    DirAccess.make_dir_recursive_absolute(path)
    await boot()
    game.shell_open_browser = func(url): opened_urls.append(url); return OK
    await network_console()
    print("DEVICE QA: ",checked," checks, ",bad," failures")
    game.quittable=true
    await game.shutdown()
    quit(1 if bad else 0)

func settle():
    await create_timer(.29).timeout
    if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw

func capture(tag:String):
    await settle()
    if DisplayServer.get_name() != "headless": root.get_texture().get_image().save_png(OUTPUT+tag+".png")
    var bounds:=root.get_visible_rect()
    var overflow:=[]
    _bounds(game.ui.overlay,bounds,overflow)
    check(overflow.is_empty(),"Visible controls stay in viewport · "+tag)
    if overflow:print(overflow.slice(0,4))

func _bounds(node:Control,rect:Rect2,overflow:Array):
    if not node.is_visible_in_tree():return
    if not rect.grow(1.).encloses(node.get_global_rect()):
        overflow.append([node.get_class(),node.get_global_rect()])
    if node is ScrollContainer:
        for child in node.get_children():
            if not child is ScrollBar and child is Control and child.size.x>node.size.x+1.:
                overflow.append(["content wider than scroll area",child.size,node.size])
        return
    for kid in node.get_children():
        if kid is Control:_bounds(kid,rect,overflow)

func find_button(key:String)->Button:
    for btn in game.ui.overlay.find_children("*","Button",true,false):
        if btn.is_visible_in_tree() and key in [btn.text,btn.tooltip_text,btn.accessibility_name]: return btn
    return null

func click(key:String):
    await settle()
    var target:=find_button(key)
    check(target!=null,"Find "+key)
    if target:await press(target)

func press(control:Control):
    var target := control
    var parent := control.get_parent()
    while parent:
        if parent is ScrollContainer:
            parent.ensure_control_visible(target)
            target = parent
        parent = parent.get_parent()
    await process_frame
    var p:=control.get_global_rect().get_center()
    var motion:=InputEventMouseMotion.new()
    motion.position=p
    motion.global_position=p
    root.push_input(motion,true)
    await process_frame
    # Send each button tap in one frame, as the shared UI test helper does.
    # A focus restore between press and release otherwise cancels the tap.
    for down in [true,false]:
        var e:=InputEventMouseButton.new()
        e.button_index=MOUSE_BUTTON_LEFT
        e.pressed=down
        e.position=p
        e.global_position=p
        root.push_input(e,true)
        if not down: await process_frame

func device_fields() -> Array:
    # The directory can stay open beside the connection form.
    return game.ui.overlay.find_children("*","LineEdit",true,false).filter(
        func(edit:LineEdit): return edit.is_visible_in_tree() and edit.name != "DirectorySearch")

func fields(label:String,address:String):
    var edits:=device_fields()
    check(edits.size()==2,"Name and address fields present")
    if edits.size()!=2:return
    edits[0].text=label
    edits[1].text=address

func network_console():
    game.close_all()
    var object:Dictionary=db.create("hub","fixture_console",Vector2(.20,2.42))
    var issue:String=db.change({"put":[object]})
    check(issue.is_empty(),"Place a network console using the spatial database")
    if issue:return
    game.use(object.id)
    await capture("console-empty")
    check(not find_button("Add dashboard") and devices.links.save("hub", "", "Weather station", "https://unit.invalid/", "").has("error"),
        "Dashboard creation is unavailable")
    var address:="https://unit.invalid/weather"
    var uid: String = db.native.uid()
    db.devices.hubs.append({"id": uid, "type": "dashboard", "name": "Weather station", "url": address})
    game.redraw()
    await click("Link dashboard")
    check(game.mode == "device_detail" and devices.links.linked(object.id) == uid, "An existing dashboard can still link to a console")
    check(game.stage.nodes[object.id].get_node("Screen").material_override!=null,"Persistent link indicator on the console")
    await capture("dashboard")
    var device_bounds:Rect2=game.ui._window_panel.get_global_rect()
    var link_button:=find_button("Manage links")
    var reading:=devices.details.find_child("DeviceReadout",true,false) as ScrollContainer
    check(link_button and reading and reading.get_global_rect().encloses(link_button.get_global_rect()),
        "Manage links is visible with the dashboard action without scrolling")
    game.open("devices")
    await click("Weather station")
    var before: String = game.mode
    await click("Open dashboard")
    check(opened_urls == [address] and game.mode==before,
        "Dashboard opens the configured address in the default browser")
    await click("Edit dashboard")
    fields("Tide gauge",address)
    await click("Save")
    var saved:Dictionary=db.prefs("devices")
    check(saved.hubs.size()==1 and saved.hubs[0].name=="Tide gauge" and saved.bindings[object.id]==uid,"Renaming the dashboard persists without breaking its link")
    game.close_all()
    game.use(object.id)
    check(devices.selected==uid,"Reopening a console selects its own dashboard")
    await click("Manage links")
    await settle()
    check(game.mode=="device_link" and game.ui._window_panel.get_global_rect()==device_bounds,
        "The linked console keeps its frame when managing links")
    await click("Unlink")
    check(not devices.links.linked(object.id),"Console unlinked")
    check(game.stage.nodes[object.id].get_node("Screen").material_override==null,"An unlinked console restores its original display")
    await click("Link dashboard")
    await click("Edit dashboard")
    await click("Remove")
    await click("Remove device")
    saved=db.prefs("devices")
    check(not saved.hubs and not saved.bindings[object.id],"Delete a dashboard and its stored link")
