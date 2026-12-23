extends RefCounted
## A tab belongs to its work corner. Keep widgets separate from WebView
## lifetime, including when a video or an authentication popup is active.
const U=preload("res://ui/paint.gd")
var owner
var icons:Dictionary={}
var dragging:=-1
var position:=Vector2.ZERO
var destination:=-1
var menu_id:=-1
var query:LineEdit
var results:VBoxContainer
var matches:Array=[]
var mark:Panel
var hits:Array=[]
var shown:=0

func setup(browser):
    owner=browser

func accept(event:Dictionary):
    var img=Image.new()
    var bytes:PackedByteArray=Marshalls.base64_to_raw(event.png)
    if img.load_png_from_buffer(bytes)!=OK:return
    img.generate_mipmaps()
    if icons.size()>96:icons.erase(icons.keys().front())
    var id=int(event.id)
    icons[id]=ImageTexture.create_from_image(img)
    if owner.focused:
        for i in owner.state.tabs.size():
            if int(owner.state.tabs[i].id)==id and i<owner.tabs_ui.size():
                paint_icon(owner.tabs_ui[i].icon,owner.state.tabs[i],not owner.empty and int(owner.state.current)==i)
                break

func paint_icon(target: TextureRect, tab: Dictionary, active: bool) -> void:
    U.bind_appearance(target, ^"texture", icon.bind(tab, active))

func icon(tab:Dictionary,active:bool)->Texture2D:
    var which=int(tab.get("id",-1))
    if tab.get("pending",false) and not tab.get("pinned",false):return U.glyph_texture("moon",U.PINE if active else U.MINT)
    if not tab.get("loading",false) and icons.has(which):return icons[which]
    return U.glyph_texture("history" if tab.get("loading",false) else ("pin" if tab.get("pinned",false) else "browser"),U.PINE if active else U.MINT)

# Mute and close buttons still belong to the tab on a right or middle click.
func child_event(e:InputEvent,index:int):
    if e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE]:
        event(e,index)

func event(e:InputEvent,index:int):
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_MIDDLE and e.pressed:
            owner.close_tab(index)
        elif e.button_index==MOUSE_BUTTON_RIGHT and index<owner.state.tabs.size() and e.pressed:
            menu_id=int(owner.state.tabs[index].id)
            owner.panel("tab",true)
        elif e.button_index==MOUSE_BUTTON_LEFT:
            if e.pressed:
                dragging=index if index<owner.state.tabs.size() else -1
                position=e.global_position
                destination=-1
            else:
                if is_instance_valid(mark):mark.hide()
                if dragging>=0 and destination>=0 and destination!=dragging:
                    move.call_deferred(dragging,destination)
                dragging=-1
    elif e is InputEventMouseMotion and dragging==index and position.distance_to(e.global_position)>7.:
        var list=owner.tabs_ui
        destination=dragging
        var strip=owner.strip
        var x=e.global_position.x
        if x<strip.global_position.x+23:strip.scroll_horizontal-=14
        if x>strip.global_position.x+strip.size.x-23:strip.scroll_horizontal+=14
        for i in owner.state.tabs.size():
            var rect:Rect2=list[i].button.get_global_rect()
            if x<rect.get_center().x and i<dragging:destination=i;break
            if x>=rect.get_center().x and i>dragging:destination=i
        if not is_instance_valid(mark):
            mark=U.panel(owner.sheet,U.SUN,U.R_TRACK)
            mark.z_index=20
        mark.visible=destination!=dragging
        mark.size=Vector2(4,39)
        var rect:Rect2=list[destination].button.get_global_rect()
        mark.global_position=Vector2(rect.end.x-2 if destination>dragging else rect.position.x-2,rect.position.y)

func move(index:int,to:int):
    if not owner.focused:return
    owner.command("move_tab","%d,%d"%[index,to])
    owner.sync()
    owner._record()

func pin(index:int):
    if index<0 or index>=owner.state.tabs.size():return
    owner.command("pin_tab",str(index))
    owner.last_ui=""
    owner.sync()
    owner._record()
    if owner.side:owner.panel("")

func _switch(index:int):
    owner.panel("")
    owner._tab(index)

func _exit(index:int):
    owner.panel("")
    owner.close_tab(index)

func _first(_text:String):
    if matches:_open_result(matches.front())

func _duplicate(url:String):
    owner.panel("")
    owner.navigate(url,true)

func menu(stack:Control):
    var current=find_tab({"id":menu_id})
    if current<0:
        owner.panel("")
        return
    var tab:Dictionary=owner.state.tabs[current]
    U.wrap(U.txt(stack,owner._tab_title(tab)))
    U.wrap(U.txt(stack,tab.url.left(185),U.CAPTION,U.SOFT,U.REGULAR))
    owner._menu_item(stack,"Unpin tab" if tab.pinned else "Pin tab","pin",_menu_action.bind(menu_id,"pin"))
    if owner.state.tabs.size()>=2:
        owner._menu_item(stack,"Compare tabs" if current==int(owner.state.current) else "Read on the right","split",_menu_action.bind(menu_id,"compare"))
    owner._menu_item(stack,"Unmute tab" if tab.get("muted",false) else "Mute tab","mute" if tab.get("muted",false) else "volume",owner.toggle_sound.bind(int(tab.id)),"Ctrl M" if current==int(owner.state.current) else "")
    owner._menu_item(stack,"Duplicate tab","copy",_duplicate.bind(tab.url))
    owner._menu_item(stack,"Move to first position","left",_menu_action.bind(menu_id,"first"))
    owner._menu_item(stack,"Move to last position","right",_menu_action.bind(menu_id,"last"))
    owner._menu_item(stack,"All tabs","list",owner.panel.bind("tabs"))
    owner._menu_item(stack,"Close this tab","close",_menu_action.bind(menu_id,"close")).name="CloseMenuTab"

# Website popups and middle clicks can change the order with this menu open.
func _menu_action(id:int,action:String):
    if not owner.focused or owner.side!="tab" or id!=menu_id:return
    var index=find_tab({"id":id})
    if index<0:
        owner.panel("")
        owner.app.toast(L10n.text("This tab closed."),"browser")
        return
    match action:
        "pin":pin(index)
        "compare":owner.compare.start(index)
        "close":_exit(index)
        "first","last":
            owner.panel("")
            move(index,0 if action=="first" else owner.state.tabs.size()-1)

func find_tab(ref:Dictionary)->int:
    for i in owner.state.tabs.size():
        var candidate:Dictionary=owner.state.tabs[i]
        if ref.has("id"):
            if int(candidate.id)==int(ref.id):return i
        elif i==ref.index and candidate.url==ref.url:return i
    return -1

func _open_result(record:Dictionary):
    if owner.current_workspace!=record.corner:
        if owner.db.projects.has(record.corner):
            owner.app.open_project(record.corner,"browser",{"find_tab":record})
        return
    var index:=find_tab(record)
    if index<0:
        owner.panel("tabs",true)
        owner.app.toast(L10n.text("The tab has closed."),"browser")
        return
    _switch(index)

func listing(stack:Control):
    query=U.input(stack,L10n.text("Search tabs"),"",U.ACTION)
    results=U.col(stack,U.SNUG)
    U.stretch(results)
    query.text_submitted.connect(_first)
    query.text_changed.connect(_matches)
    _matches(query.text)
    if owner.state.visible:owner.command("address")
    query.grab_focus()

func _matches(value:String):
    U.clear(results)
    matches.clear()
    hits.clear()
    var term=value.to_lower().strip_edges()
    _search(owner.current_workspace,owner.state.tabs,term)
    shown=0
    _append()
    if not matches:U.txt(results,L10n.text("No tabs found."),U.SMALL,U.SOFT)

func _search(key:String,tabs:Array,term:String):
    for i in tabs.size():
        var t:Dictionary=tabs[i]
        if term and term not in (t.title+" "+t.url).to_lower():continue
        var record:={"index":i,"corner":key,"title":owner._tab_title(t),"url":t.url,"tab":t}
        if t.has("id"):record.id=int(t.id)
        matches.append(record)

func _append(button:Button=null):
    if is_instance_valid(button):
        button.hide()
        button.queue_free()
    # Avoid hundreds of new controls on every key press in a large session.
    for n in range(shown,mini(shown+32,matches.size())):
        var record:Dictionary=matches[n]
        var key:String=record.corner
        var t:Dictionary=record.tab
        var i:int=record.index
        var local:bool=key==owner.current_workspace
        var active:bool=local and i==int(owner.state.current) and not owner.empty
        var row=U.row(results,U.XS)
        var btn=U.button(row,"",_open_result.bind(record),U.MINT if active else U.WHITE,U.INK,"",U.HERO,0)
        U.stretch(btn)
        hits.append(btn)
        var content=U.row(btn,U.SM)
        U.fill(content,U.SM)
        U.texture(content,icon(t,true),U.ICON_MD)
        var text=U.col(content,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(text)
        U.trim(U.txt(text,record.title,U.SMALL,U.INK,U.HEAVY))
        U.trim(U.txt(text,t.url.get_slice("/",2),U.CAPTION,U.SOFT,U.REGULAR))
        btn.tooltip_text=t.url
        if local:
            U.round_btn(row,"pin",L10n.text("Unpin") if t.pinned else L10n.text("Pin tab"),_local_action.bind(record,true),U.DENSE,U.SUN if t.pinned else U.CLEAR,U.DARK)
            U.round_btn(row,"close",L10n.text("Close"),_local_action.bind(record,false),U.DENSE,U.CLEAR,U.INK)
        else:U.glyph(content,"right",U.ICON_SM,U.PINE)
        shown+=1
    if shown<matches.size():
        var more=U.button(results,L10n.text("More tabs"),Callable(),U.FOG,U.INK,"down",U.TOOL)
        more.pressed.connect(_append.bind(more))

func _local_action(record:Dictionary,pinning:bool):
    var index:=find_tab(record)
    if index<0:
        owner.panel("tabs",true)
        return
    if pinning:pin(index)
    else:_exit(index)

