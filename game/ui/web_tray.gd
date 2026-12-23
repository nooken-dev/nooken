extends RefCounted
## Only explicit Windows drops or pastes make a file available to a page.
## Selection is transient and scoped to one work corner.
const U=preload("res://ui/paint.gd")
const LIMIT=32
var browser
var app
var db
var search:LineEdit
var rows:VBoxContainer
var hint:Label
var tally:Button
var clear_btn:Button
var copy_btn:Button
var path_btn:Button
var grip:Button
var buttons:Dictionary={}
var chosen:Array=[]
var query:=""
var only:=false
var limit:=40
var origin:=Vector2.INF
var moving:=false
var project:=""

func setup(controller):
    browser=controller
    db=browser.db
    app=browser.app
    app.service.inventory_changed.connect(refresh)

func visible()->bool:
    return browser.focused and browser.side=="tray" and is_instance_valid(rows) and rows.is_inside_tree()

func prepare(id:=""):
    if project!=db.active or id:
        project=db.active
        query=""
        chosen.clear()
        only=false
        limit=40
    if db.objects.get(id,{}).has("asset"):chosen.append(id)

func panel(col:Control):
    prepare()
    origin=Vector2.INF
    search=U.input(col,L10n.text("Find a file, drive or place"),query,U.TOOL)
    search.text_changed.connect(_filter)
    search.text_submitted.connect(_first)
    var scroller=U.scroll(col,66)
    rows=U.col(scroller,U.SNUG)
    U.stretch(rows)
    var line=U.row(col,U.SNUG)
    tally=U.button(line,"",_view_selected,U.MINT,U.PINE,"", U.COMPACT)
    U.stretch(tally)
    clear_btn=U.button(line,L10n.text("Clear"),reset,U.FOG,U.INK,"close", U.COMPACT)
    grip=U.button(col,L10n.text("Drag files onto the page"),Callable(),U.PINE,U.WHITE,"move",U.LARGE,U.SM,U.R_CONTROL,U.SMALL)
    grip.mouse_default_cursor_shape=Control.CURSOR_DRAG
    grip.gui_input.connect(_pointer)
    grip.tooltip_text=L10n.text("Hold and drag here, then release over an upload area.")
    var actions=U.row(col,U.SM)
    copy_btn=U.button(actions,L10n.text("Copy files"),_send.bind("copy"),U.MINT,U.PINE,"copy",U.TOOL)
    copy_btn.tooltip_text=L10n.text("Paste into a site or another app with Ctrl + V")
    path_btn=U.button(actions,L10n.text("Copy path"),_send.bind("path"),U.WHITE,U.PINE,"file",U.TOOL)
    path_btn.tooltip_text=L10n.text("In the Windows file picker, paste into File name and press Enter")
    U.stretch(copy_btn)
    U.stretch(path_btn)
    hint=U.wrap(U.txt(col,"",U.CAPTION,U.SOFT,U.REGULAR))
    refresh()

func reset():
    chosen.clear()
    only=false
    _filter(query)

func _view_selected():
    only=not only
    search.clear()
    _filter("")

func _first(_label:String):
    if buttons:toggle(buttons.keys().front())

func _filter(text:String):
    query=text
    limit=40
    refresh()

func _more():
    limit+=40
    refresh()

func refresh():
    if not visible():return
    chosen=chosen.filter(func(id):return db.objects.get(id,{}).has("asset"))
    if not chosen:only=false
    var list=[]
    var needle=query.strip_edges().to_lower()
    for o in db.objects.values():
        if not o.has("asset") or (only and o.id not in chosen):continue
        var where:String=db.location(o.id)
        var name:String=db.title(o.id)
        var filename:String=o.filename
        if needle and needle not in (name+" "+filename+" "+where+" "+db.spec(o.id).name).to_lower():continue
        var rank=0 if o.id in chosen else (1 if db.outermost(o.id)=="bag" else (2 if o.area==db.area else 3))
        list.append({"id":o.id,"place":where,"name":filename,"alias":name,"rank":rank})
    list.sort_custom(func(a,b):return a.rank<b.rank if a.rank!=b.rank else a.name.naturalnocasecmp_to(b.name)<0)
    U.clear(rows)
    buttons.clear()
    if not list:U.wrap(U.txt(rows,L10n.text("No matches here.") if needle else L10n.text("Drop files into the game to add them to your island."),U.SMALL,U.SOFT,U.REGULAR))
    for i in mini(list.size(),limit):
        var info=list[i]
        var o:Dictionary=db.objects[info.id]
        var btn=U.button(rows,"",toggle.bind(info.id),U.WHITE,U.INK,"",U.ROW_MD,0,U.R_CONTROL)
        btn.tooltip_text=info.alias+"\n"+info.name+"\n"+info.place
        var line=U.row(btn,U.SM)
        U.fill(line,U.SM)
        U.texture(line,U.Art.item(db,o),U.ICON_HERO)
        var labels=U.col(line,U.HAIR,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(labels)
        U.trim(U.txt(labels,info.name,U.SMALL,U.DARK))
        U.trim(U.txt(labels,info.place,U.CAPTION,U.PINE,U.REGULAR))
        var mark=U.glyph(line,"check",U.ICON,U.PINE)
        buttons[o.id]={"button":btn,"mark":mark}
        _mark(o.id)
    if list.size()>limit:U.button(rows,L10n.text("Show more"),_more)
    _update()

func _mark(id:String):
    if not buttons.has(id):return
    var entry=buttons[id]
    entry.mark.modulate.a=1. if id in chosen else 0.
    entry.button.add_theme_stylebox_override("normal",U.plate(U.MINT if id in chosen else U.WHITE,U.R_SMALL))

func toggle(id:String):
    if id in chosen:chosen.erase(id)
    elif chosen.size()>=LIMIT:
        hint.text=L10n.text("Choose up to %d files at a time.")%LIMIT
        return
    elif db.objects.get(id,{}).has("asset"):chosen.append(id)
    if only:refresh()
    else:
        _mark(id)
        _update()

func _update():
    var n=chosen.size()
    tally.text=L10n.text("Show all files") if only else ("%d selected  ·  Review"%n if n else "Select files")
    for btn in [tally,clear_btn,grip,copy_btn,path_btn]:btn.disabled=n==0
    path_btn.text=L10n.text("Copy paths") if n>1 else L10n.text("Copy path")
    hint.text=L10n.text("Only a drop or paste shares files with a site.") if not n else L10n.text("On sites with a file picker, paste the path into File name.")

func assets()->Array:
    return chosen.map(func(id):return db.objects.get(id,{}).get("asset",""))

func _pointer(event:InputEvent):
    if moving or not chosen:return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        origin=event.position if event.pressed else Vector2.INF
    if event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_LEFT and origin.is_finite() and event.position.distance_to(origin)>=6.:
        origin=Vector2.INF
        _send.call_deferred("drag")

func _send(mode:String):
    if not visible() or not chosen or moving or project!=db.active:return
    if mode=="drag" and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):return
    moving=true
    var response:Dictionary=JSON.parse_string(db.native.handoff(mode,JSON.stringify(assets())))
    moving=false
    if mode=="drag":
        # OLE consumes mouse-up while its modal drop loop owns the pointer.
        if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
            var release=InputEventMouseButton.new()
            release.button_index=MOUSE_BUTTON_LEFT
            release.position=app.get_viewport().get_mouse_position()
            release.global_position=release.position
            release.pressed=false
            Input.parse_input_event(release)
        if is_instance_valid(grip):grip.self_modulate=U.color(&"button_up_modulate")
    if not visible():return
    if response.has("error"):
        hint.text=response.error
        return
    match mode:
        "drag":hint.text=L10n.text("Drop accepted. Check the page to finish.") if response.dropped else L10n.text("No drop. Try Copy files, then Ctrl + V.")
        "copy":
            hint.text=L10n.text("Files copied. Use Ctrl + V to paste where supported.")
            if not browser.empty:browser.command("focus")
        "path":
            DisplayServer.clipboard_set(response.path)
            hint.text=L10n.text("Copied. Paste into File name in the Windows file picker.")

