extends Node
## The same corner can be opened from any of its computers or directly from
## the phone. Project paths are explicit. Switching corners never moves a file.
const U=preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Art=U.Art
const Desktop=preload("res://ui/desktop_apps.gd")
const Apps=preload("res://desktop/linux_apps.gd")
const ID := "puffin.work_corners"
const MANIFEST := {"id":ID, "name":"Work Corners", "version":"1.0.0",
    "description":"Organize project folders, saved desks, app sets and shortcuts into work corners.", "permissions":[]}

var workspaces
const SWATCHES=[&"studio.corner_finish_1", &"studio.corner_finish_2", &"studio.corner_finish_3", &"studio.corner_finish_4", &"studio.corner_finish_5", &"studio.corner_finish_6"]
var app
var ui
var db
var corners:=preload("res://plugins/bundled/work_corners/corner_order.gd").new()
var order:Array=[]
var find_box:LineEdit
var tabs:HBoxContainer
var scroll:ScrollContainer
var rows:VBoxContainer
var pane:PanelContainer
var ready_tab:Button
var away_tab:Button
var put_btn:Button
var key_buttons:Array=[]
var viewing_away:=false
var selected:=""
var search_index:={}
var row_cache:={}
var name_box:LineEdit
var path_box:LineEdit
var folder_hint:Label
var note_box:TextEdit
var own_sites:=false
var site_options:HBoxContainer
var site_caption:Label
var site_locked:=false
var add_btn:Button
var save_btn:Button
var bind_btn:Button
var resume_btn:Button
var build_btn:Button
var house_btn:Button
var project_buttons:={}
var accent_id:=0
var chosen_path:=""
var revised:=""

func activate(controller, manager) -> void:
    app=controller;ui=app.ui;db=app.db
    manager.register_page(ID,"projects",projects)
    manager.register_page(ID,"corner_form",corner_form)
    manager.register_page(ID,"corner_sites",corner_sites)
    manager.add_hook(ID,&"hud_actions",_hud_actions)
    manager.add_hook(ID,&"find_tools",_find_tool)
    manager.add_hook(ID,&"phone_header",_phone_header)
    manager.add_hook(ID,&"agent_panels",func(): return ["projects","corner_desks","corner_preset"])
    _sort()
    if app.feeds.nested:
        workspaces=preload("res://plugins/bundled/work_corners/workspaces.gd").new()
        add_child(workspaces)
        workspaces.setup(self,manager)
        manager.add_hook(ID,&"desktop_profiles",func(): return workspaces.sessions)
        manager.add_hook(ID,&"dock_computers",workspaces.draw_dock_computers)
        manager.add_hook(ID,&"picker_profiles",workspaces.draw_picker_profiles)
        manager.add_hook(ID,&"desktop_find_entries",workspaces.index_personal)

func deactivate() -> void:
    pass

func draw_plugin_settings(page, parent: Control) -> void:
    page.link(parent,"Open Work Corners","work","projects").name="OpenWorkCorners"

func _hud_actions() -> Dictionary:
    return {"projects":["Work corners","work","M"]}

func _phone_header(parent: Control) -> void:
    var name: String = db.project().name
    var button := Layout.action(parent,name,"work",app.open.bind("projects"),U.TOOL)
    button.name = "PhoneCorners"
    button.tooltip_text = L10n.text("Switch work corner · ") + name

func _find_tool() -> Array:
    return ["Work corners","work","projects","project workspace new folder"]

func search_desks() -> Dictionary:
    var first_desk := {}
    for o in db.objects.values():
        if o.kind=="computer" and o.has("project") and not db.stored(o.id) and db.item_available(o.id):
            if not first_desk.has(o.project) or o.area==db.area:first_desk[o.project]=o.id
    return first_desk

func index_corner(index, key: String, name: String, desk: String, offset: int) -> void:
    var here: bool = key == db.active
    var info:Dictionary=last_view(key)
    var label:String=surface_title(info)
    var status:="Current corner" if here else ("Put away" if offset<0 else "Work corner")
    var verb:String=info.get("verb","Open" if workspaces and not info else "Resume")
    if workspaces and desk:
        var desk_sessions=workspaces.sessions
        var owner:String=desk_sessions.preferred(key)
        if desk_sessions.linked(owner) and not db.stored(desk_sessions.desk_id(owner)) and db.item_available(desk_sessions.desk_id(owner)):
            desk=desk_sessions.desk_id(owner)
    index.add({"type":"corner","tag":status,"title":name,"detail":verb+" "+label,"key":key,
        "symbol":"desk","visit":desk,"action":verb}, "project workspace "+db.projects[key].path.get_file(),30+offset)

func card_color(key: String) -> StringName:
    return SWATCHES[_accent(key)]

func use_project(key: String) -> bool:
    if not _wake(key): return false
    if key!=db.active:
        db.active=key
        db.remember()
        ui.refresh_bar()
    return true

func _sort():
    corners.read(db)
    order=corners.all

func _accent(key:String)->int:
    return posmod(int(db.projects[key].get("style",order.find(key))),6)

func _bound(key:String):
    var result:=[]
    for item in db.objects.values():
        if item.kind=="computer" and item.get("project","")==key and not db.stored(item.id) and db.item_available(item.id):
            result.append(item.id)
    result.sort_custom(func(a,b):
        var left:Dictionary=db.objects[db.outermost(a)]
        var right:Dictionary=db.objects[db.outermost(b)]
        if (left.area==db.area)!=(right.area==db.area):return left.area==db.area
        return a<b)
    return result

func _decorate(key:String,image:String,holder:Control,dim:=80):
    var n=_accent(key)
    var bg=U.sheet(holder,SWATCHES[n],U.R_GROUP,U.SNUG,U.SNUG)
    bg.size_flags_vertical=U.MID
    bg.mouse_filter=Control.MOUSE_FILTER_IGNORE
    U.texture(bg,Art.icon(image,n),dim)

const SURFACES={"t3":"T3 Code","browser":"Browser","reader":"PDF notes","table":"Table"}

# Save only a surface or a file locator. A native picker doesn't replace the
# last successful workspace until the user has actually joined a window.
func remember(page:String,params:Dictionary):
    var slot:={"page":page}
    if page=="linux_window" and app.feeds.nested:
        if not Apps.valid(params):return
        var owner: String = params.get("computer","")
        if not owner: owner = workspaces.sessions.portable(db.active)
        slot.merge({"owner":owner,"kind":params.kind,"instance":int(params.get("instance",0))})
    elif not SURFACES.has(page):return
    if page=="t3":
        var kind=params.get("native","t3")
        if not app.modules.t3.joined or not Desktop.title(kind):return
        if kind!="t3":slot.native=kind
    if page=="browser" and params.has("reference"):slot.reference=int(params.reference)
    if page in ["reader","table"]:
        if not db.objects.has(params.get("id","")):return
        slot.id=params.id
        if page=="reader" and params.get("notes",false):slot.notes=true
    if slot!=db.project().get("resume",{}):
        db.project().resume=slot
        db.persist("projects", db.projects, page == "linux_window")

func last_view(key:String)->Dictionary:
    var last:Dictionary=db.projects[key].get("resume",{})
    var page:String=last.get("page","")
    if workspaces and page!="table":
        return workspaces.plan(key,last)
    if not SURFACES.has(page) or not app.pages.has(page):return {}
    if page=="t3":
        var kind=last.get("native","t3")
        if not Desktop.title(kind):return {}
        return {"page":"t3"} if kind=="t3" else {"page":"t3","native":kind}
    if page in ["reader","table"] and not db.objects.has(last.get("id","")):return {}
    var view := last.duplicate()
    if page=="browser":
        view.erase("paired")
        view.erase("companion")
    return view

func resume(key:String,fallback:=""):
    if not db.projects.has(key):return
    if workspaces:workspaces.refresh()
    var slot:Dictionary=last_view(key).duplicate()
    if workspaces:
        if slot.get("page")=="linux_set":
            workspaces.open_set(key)
            return
        if not slot:
            switch_to(key,"browser")
            return
    if not slot:
        switch_to(key,fallback if fallback in ["browser","t3"] else "browser")
        return
    var page:String=slot.page
    slot.erase("page")
    switch_to(key,page,slot)

func surface_title(slot:Dictionary)->String:
    if slot.get("page")=="linux_window":return Apps.name_of(slot)
    if slot.get("page")=="linux_set":return "app set"
    if slot.get("page")=="t3":return Desktop.title(slot.get("native","t3"))
    return SURFACES.get(slot.get("page",""),"Browser")

func _resume_action(row:Control,key:String)->Button:
    var last:=last_view(key)
    if not last:return null
    var title:String=surface_title(last)
    if last.has("reference"):title="comparison"
    var button=U.button(row,last.get("verb","Resume")+" "+title,resume.bind(key),U.PINE,U.WHITE,"right",U.LARGE)
    button.tooltip_text=L10n.text("Pick up here with Ctrl + Space on the island")
    var n:int=corners.slots.find(key)
    if n>=0 and n<6:button.tooltip_text+=L10n.text("\nFrom any workspace    Ctrl + Shift + %d")%(n+1)
    U.stretch(button)
    return button

func activate_index(index:int,work:=false):
    if index<0 or index>=corners.COUNT:return
    var next:String=corners.slots[index]
    if not next:
        app.toast(L10n.text("Assign Ctrl + %d in Work corners.")%(index+1),"work")
        return
    if work or SURFACES.has(app.mode):
        if next==db.active and SURFACES.has(app.mode):return
        resume(next,app.mode)
    else:switch_to(next)

func switch_to(key:String,dest:="",values:={}):
    if not db.projects.has(key) or not _wake(key):return
    var different:bool=db.active!=key
    # Clear the old navigation trail before reopening the corner's app.
    if workspaces and app.monitors.is_focused():app.monitors.leave(true)
    app.close_all()
    db.active=key
    if workspaces:app.monitors.workspace.select_computer(workspaces.sessions.preferred(key))
    db.remember()
    ui.refresh_bar()
    if dest:app.open(dest,values,false)
    elif different:app.toast(L10n.text("Switched to ")+db.project().name,"work")

func _desk_action(id:String,key:String):
    if id:
        _attach(id,key)
        return
    switch_to(key)

func _attach(id:String,key:String):
    if not db.objects.has(id) or not db.projects.has(key):return
    var obj:Dictionary=db.objects[id].duplicate(true)
    if obj.kind!="computer":return
    if obj.name=="" or (db.projects.has(obj.get("project","")) and obj.name==db.projects[obj.project].name):
        obj.name=db.projects[key].name
    if workspaces:
        # Reserve the old profile before the object mutation, including against
        # an unexpected shutdown between the prop change and the next save.
        workspaces.sessions.for_desk(id)
        if not db.persist("settings",db.settings):app.toast(db.warning,"help");return
    obj.project=key
    var err=db.change({"put":[obj]},true)
    if err:app.toast(err,"help");return
    switch_to(key,"computer",{"id":id})
    app.toast(L10n.text("This computer now opens ")+db.project().name,"laptop")

func projects(params:Dictionary):
    _sort()
    var bind:String=params.get("bind","")
    var help_text:=L10n.text("Choose which corner opens at this desk.") if bind else L10n.text("Pick a number to assign Ctrl + 1–6. Add Shift to resume your work.")
    if workspaces:
        workspaces.refresh()
        help_text=L10n.text("The old corner keeps its windows and profiles. This desk opens the new corner separately.") if bind else L10n.text("Each corner is a workspace for one folder. Ctrl + 1–6 switches corners. Add Shift to resume.")
    var root=ui.window("Assign this computer" if bind else "Work corners",1168 if workspaces else 1116,852 if workspaces else 798,help_text)
    var body=U.row(root,U.XL)
    U.stretch(body,true)
    var nav=U.col(body)
    nav.custom_minimum_size.x=365.
    find_box=U.input(nav,L10n.text("Find by name, folder or note"),params.get("query",""),U.LARGE)
    find_box.max_length=180
    find_box.tooltip_text=L10n.text("Search both lists. Use ↑ and ↓ to choose a match, then Enter to switch.")
    find_box.gui_input.connect(_move_result)
    find_box.text_changed.connect(_filter)
    find_box.text_submitted.connect(_choose_result)
    tabs=U.row(nav,U.SNUG)
    scroll=U.scroll(nav)
    rows=U.col(scroll,U.SNUG)
    U.stretch(rows)
    if workspaces:
        U.button(nav,L10n.text("Launcher"),app.open.bind("launcher"),U.WHITE,U.PINE,"find",U.LARGE).name="FindWork"
    add_btn=U.button(nav,L10n.text("New corner"),app.open.bind("corner_form",{"bind":bind}),U.MINT,U.PINE,"plus",U.LARGE)
    pane=U.sheet(body,U.WHITE,U.R_DIALOG,U.XL,U.LG)
    U.stretch(pane,true)
    selected=params.get("view",db.active)
    viewing_away=params.get("away",selected in corners.away)
    search_index.clear()
    for key in order:
        var project:Dictionary=db.projects[key]
        search_index[key]=("%s\n%s\n%s"%[project.name,db.project_path_label(project.path),project.get("notes","")]).to_lower().replace("\\","/")
    _refresh(true)

func _filter(query:String):
    app.args.query=query
    scroll.scroll_vertical=0
    _refresh()

func _move_result(event:InputEvent):
    if not event is InputEventKey or not event.pressed or event.ctrl_pressed or event.alt_pressed:return
    if event.keycode not in [KEY_UP,KEY_DOWN] or not project_buttons:return
    find_box.accept_event()
    var keys:=project_buttons.keys()
    var next:=keys.find(selected)+(1 if event.keycode==KEY_DOWN else -1)
    _inspect(keys[clampi(next,0,keys.size()-1)])

func _choose_result(_query:String):
    if not selected:return
    if app.args.get("bind",""):bind_btn.grab_focus()
    else:switch_to(selected)

func _show_list(hidden:bool):
    if hidden==viewing_away:return
    viewing_away=hidden
    selected=""
    scroll.scroll_vertical=0
    _refresh(true)

func _matches(hidden:bool,words:PackedStringArray)->Array:
    var result:=[]
    for key in corners.visible_keys(hidden):
        var found:=true
        for word in words:
            if not search_index[key].contains(word):
                found=false
                break
        if found:result.append(key)
    return result

func _refresh(rebuild:=false):
    var words=find_box.text.strip_edges().to_lower().replace("\\","/").split(" ",false)
    var ready:=_matches(false,words)
    var stored:=_matches(true,words)
    var matches:=stored if viewing_away else ready
    if selected not in matches:
        selected=db.active if db.active in matches else (matches[0] if matches else "")
    app.args.view=selected
    app.args.away=viewing_away
    U.clear(tabs)
    ready_tab=U.button(tabs,L10n.text("Working   %d")%ready.size(),_show_list.bind(false),
        U.PINE if not viewing_away else U.FOG,U.WHITE if not viewing_away else U.INK,"work",U.TOOL)
    away_tab=U.button(tabs,L10n.text("Put away   %d")%stored.size(),_show_list.bind(true),
        U.PINE if viewing_away else U.FOG,U.WHITE if viewing_away else U.INK,"folder",U.TOOL)
    U.stretch(ready_tab)
    U.stretch(away_tab)
    _show_rows(matches,rebuild)
    U.clear(pane)
    key_buttons.clear()
    put_btn=null
    bind_btn=null
    resume_btn=null
    build_btn=null
    if not matches:
        _empty(not words.is_empty(),ready.size() if viewing_away else stored.size())
        return
    _details(selected,app.args.get("bind",""))

func _empty(searching:bool,other_count:int):
    var middle=U.center(pane)
    var col=U.col(middle,U.LG,BoxContainer.ALIGNMENT_CENTER)
    col.custom_minimum_size.x=385
    U.texture(col,ui.badge("find" if searching else "work"),126)
    U.txt(col,L10n.text("No matches here") if searching else L10n.text("Nothing put away yet"),U.HEADING,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    var hint:String
    if searching:
        hint=L10n.text("Try a different name, folder or note.")
        if other_count:hint=L10n.text("There’s a match in your other list.") if other_count==1 else L10n.text("Your other list has %d matches.")%other_count
    else:
        hint="Put away a finished corner to keep your list short. Its files and app profiles stay available."
    U.wrap(U.txt(col,hint,U.BODY,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    if other_count:
        var title=L10n.text("Go to Working") if viewing_away else L10n.text("Go to Put away")
        U.button(col,title,_show_list.bind(not viewing_away),U.MINT,U.PINE,"right",U.LARGE)
    if searching:U.button(col,L10n.text("Clear search"),_clear_search,U.FOG,U.INK,"close",U.LARGE)

func _clear_search():
    find_box.clear()
    _filter("")
    find_box.grab_focus()

# Keep the cards while typing. Only the previous and next selection need
# fresh styling. Rebuild the list when the actual keyboard order changes.
func _show_rows(matches:Array,rebuild:bool):
    if rebuild:
        U.clear(rows)
        row_cache.clear()
        for key in corners.visible_keys(viewing_away):
            row_cache[key]=_row(key)
    project_buttons.clear()
    for key in matches:project_buttons[key]=row_cache[key]
    for key in row_cache:
        var line:Button=row_cache[key]
        line.visible=project_buttons.has(key)
        if not line.visible or line.get_meta("highlighted")==(key==selected):continue
        var at=line.get_index()
        rows.remove_child(line)
        line.queue_free()
        line=_row(key)
        row_cache[key]=line
        rows.move_child(line,at)
        project_buttons[key]=line
    if selected:_reveal_match(scroll.get_instance_id(),project_buttons[selected].get_instance_id())

func _reveal_match(container:int,target:int):
    # Wait for the new scroll range before revealing a result deep in the list.
    await get_tree().process_frame
    if app.mode!="projects" or not project_buttons.has(selected):return
    if project_buttons[selected].get_instance_id()!=target:return
    _reveal.call_deferred(container,target)

func _row(key:String)->Button:
    var project:Dictionary=db.projects[key]
    var current:bool=key==selected
    var line=U.button(rows,"",_inspect.bind(key),U.PINE if current else U.WHITE,U.INK,"",U.ROW_LG,0,U.R_CONTROL)
    line.tooltip_text=project.name+"\n"+db.project_path_label(project.path)
    U.stretch(line)
    line.set_meta("highlighted",current)
    var row=U.row(line)
    U.fill(row,U.GAP)
    _decorate(key,"computer",row,44)
    var column=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(column)
    U.trim(U.txt(column,project.name,U.LEAD,U.WHITE if current else U.INK,U.HEAVY))
    var slot:int=corners.slots.find(key)
    var tag:String="Ctrl + %d"%(slot+1) if slot>=0 else ("Put away" if viewing_away else "No shortcut")
    var folder:String=project.path.replace("\\","/").trim_suffix("/").get_file()
    if key==db.active:tag+="   ·   Current"
    elif folder and folder!=project.name:
        tag=tag+"   ·   "+folder if slot>=0 or viewing_away else folder
    if workspaces:
        var count:int=workspaces.count_for(key)
        if count:tag+="   ·   "+("%d open"%count)
    U.trim(U.txt(column,tag,U.SMALL,U.MINT if current else U.SOFT,U.REGULAR))
    U.glyph(row,"right",U.ICON_SM,U.MINT if current else U.SOFT)
    return line

func _inspect(key:String):
    if key==selected:return
    selected=key
    _refresh()

func _shortcuts(content:Control,key:String):
    var block=U.sheet(content,&"studio.shortcuts_panel",U.R_CARD,U.MD,U.GAP)
    var row=U.row(block,U.SM,BoxContainer.ALIGNMENT_CENTER)
    if viewing_away:
        U.glyph(row,"folder",U.ICON,U.SOFT)
        U.trim(U.txt(row,L10n.text("Using this corner brings it back."),U.SMALL))
        put_btn=U.button(row,L10n.text("Bring back"),_bring_back.bind(key),U.PINE,U.WHITE,"undo", U.TOOL)
        put_btn.tooltip_text=L10n.text("Return this corner without switching projects")
        return
    U.txt(row,L10n.text("Ctrl  +"),U.BODY,U.INK,U.HEAVY)
    var current:int=corners.slots.find(key)
    for i in corners.COUNT:
        var owner:String=corners.slots[i]
        var bg:Variant=SWATCHES[_accent(owner)] if owner else U.WHITE
        var chip=U.button(row,str(i+1),_assign_slot.bind(key,i),U.PINE if current==i else bg,
            U.WHITE if current==i else U.INK,"",U.TOOL,0,U.R_SMALL,U.BODY)
        U.min_width(chip, U.ACTION)
        key_buttons.append(chip)
        var tip=L10n.text("Assign Ctrl + %d")%(i+1)
        if current==i:tip=L10n.text("Clear Ctrl + %d")%(i+1)
        elif owner:tip+="   ·   "+(L10n.text("Swap with ") if current>=0 else L10n.text("Reassign from "))+db.projects[owner].name
        chip.tooltip_text=tip+L10n.text("\nCtrl + Shift + %d resumes the assigned corner.")%(i+1)
    U.gap(row)
    put_btn=U.button(row,L10n.text("Put away"),_put_away.bind(key),&"studio.shortcuts_button",U.INK,"folder", U.TOOL)
    var ready:Array=corners.visible_keys(false)
    put_btn.disabled=ready.size()<=1
    if put_btn.disabled:put_btn.tooltip_text=L10n.text("Keep one working corner. Create or bring back another first.")
    elif key==db.active:
        ready.erase(key)
        put_btn.tooltip_text=L10n.text("Keep files and app profiles. Switch to ")+db.projects[ready[0]].name+"."
    else:put_btn.tooltip_text=L10n.text("Remove from Working. Keep files, app profiles and desk links.")

func _assign_slot(key:String,index:int):
    var old:int=corners.slots.find(key)
    var other:String=corners.slots[index]
    if not corners.assign(db,key,index):
        app.toast(db.warning,"help")
        return
    _refresh(true)
    var msg="Ctrl + %d   ·   "%(index+1)+db.projects[key].name
    if old==index:msg="Ctrl + %d is free."%(index+1)
    elif old>=0 and other:msg="Swapped Ctrl + %d and Ctrl + %d."%[old+1,index+1]
    app.toast(msg,"work")

func _put_away(key:String):
    var ready:Array=corners.visible_keys(false)
    ready.erase(key)
    if not ready:return
    var current:String=ready[0] if key==db.active else db.active
    if not corners.put_away(db,key,current):
        app.toast(db.warning,"help")
        return
    if key==db.active:
        switch_to(current,"projects",{"view":current,"bind":app.args.get("bind","")})
    else:
        _refresh(true)
    app.toast(L10n.text("Corner put away. Its files and desks are still here."),"folder")

func _wake(key:String)->bool:
    if corners.bring_back(db,key):return true
    app.toast(db.warning,"help")
    return false

func _bring_back(key:String):
    if not _wake(key):return
    viewing_away=false
    selected=key
    _refresh(true)
    app.toast(L10n.text("Back on your Working list"),"work")

func _details(key:String,bind:String):
    var column:=U.col(pane)
    # App tiles can wrap to a second row. Scroll the details together so the
    # note stays readable and the corner actions remain within reach.
    var details:=U.scroll(column)
    var content:=U.col(U.stretch(U.pad(details,U.SNUG,U.SNUG),true))
    var stack=db.projects[key]
    var top=U.row(content,U.LG)
    _decorate(key,"desk",top,67)
    var heading=U.col(top,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(heading)
    U.trim(U.txt(heading,stack.name,U.TITLE,U.INK,U.HEAVY))
    var description=U.trim(U.txt(heading,db.project_path_label(stack.path),U.SMALL,U.SOFT,U.REGULAR))
    description.tooltip_text=stack.path
    if workspaces and not bind:
        var settings=U.button(top,L10n.text("Settings"),app.open.bind("corner_settings",{"key":key}),U.FOG,U.PINE,"settings", U.TOOL)
        settings.name="CornerSettings"
        settings.tooltip_text=L10n.text("See what is shared, change apps, desk keys and Pip settings")
    U.round_btn(top,"edit",L10n.text("Edit this corner"),app.open.bind("corner_form",{"key":key,"bind":bind}),U.ACTION,U.FOG)
    var destinations=_bound(key)
    if workspaces:workspaces.details(content,key)
    else:_counts(content,key,destinations)
    _shortcuts(content,key)
    app.modules.computer.work_apps(content,key,true)
    if workspaces:workspaces.preset_bar(content,key)
    var memo=U.sheet(content,&"studio.details_panel",U.R_CARD,U.LG,U.MD)
    U.stretch(memo,true)
    var pad=U.col(memo,U.SNUG)
    var head=U.row(pad,U.SNUG)
    U.glyph(head,"note",U.ICON_MD,U.SOFT)
    U.txt(head,L10n.text("For next time"),U.BODY,U.INK,U.HEAVY)
    U.gap(head)
    U.round_btn(head,"edit",L10n.text("Edit project note"),app.open.bind("corner_form",{"key":key,"bind":bind,"notes":true}),U.DENSE,U.CLEAR)
    var text:String=stack.get("notes","")
    if not text:
        text="App profiles stay with this desk. Project files are shared across the corner’s desks." if workspaces else "Leave yourself a note here. Your browser tabs and files will be waiting when you come back."
    U.wrap(U.txt(pad,text,U.BODY,U.SOFT if not stack.get("notes","") else U.INK,U.REGULAR))
    var travel=U.row(column,U.SM)
    if destinations:
        var one=destinations.size()==1
        var desk_label:="Visit desk" if one else "Visit a desk"
        if one and not app.modules.travel.label(destinations[0]):desk_label="Use desk"
        var button=U.button(travel,desk_label,visit.bind(key,destinations[0]) if one else app.open.bind("corner_sites",{"key":key}),U.FOG,U.INK,"location",U.LARGE)
        U.stretch(button)
    build_btn=U.button(travel,L10n.text("Build workstation"),build_corner.bind(key),U.MINT,U.PINE,"build",U.LARGE)
    U.stretch(build_btn)
    house_btn=null
    if db.kind_available("house"):
        house_btn=U.button(travel,L10n.text("Build home"),build_home.bind(key),U.MINT,U.PINE,"home", U.ACTION)
        house_btn.tooltip_text=L10n.text("Build a furnished project home on this island")
    var label:String=L10n.text("Assign to this computer") if bind else (L10n.text("Return to ")+db.location_of(db.area) if key==db.active else L10n.text("Switch to this corner"))
    var actions=U.row(column,U.SM)
    var last=last_view(key)
    var can_resume:bool=not bind and not last.is_empty() and last.get("page")!="linux_set"
    bind_btn=U.button(actions,label,_desk_action.bind(bind,key),U.FOG if can_resume else U.PINE,U.INK if can_resume else U.WHITE,"check" if bind else "right",U.HERO,U.MD,U.R_CARD,U.BODY)
    U.stretch(bind_btn)
    resume_btn=_resume_action(actions,key) if can_resume else null


func _counts(content:Control,key:String,destinations:Array):
    var bar=U.row(content,U.SM)
    var urls:Dictionary=db.profiles.get("sessions",{}).get(key,{})
    var tabs:int=urls.get("urls",[]).size()
    U.badge(bar,L10n.text("%d browser tab%s")%[tabs,"" if tabs==1 else "s"],U.SEA)
    U.badge(bar,L10n.text("%d desk%s")%[destinations.size(),"" if destinations.size()==1 else "s"],U.FOG,U.INK)

func _reveal(control: int, target: int) -> void:
    if is_instance_id_valid(control) and is_instance_id_valid(target):
        var scroll=instance_from_id(control)
        var child=instance_from_id(target)
        if scroll.is_inside_tree() and scroll.is_ancestor_of(child):
            scroll.ensure_control_visible(child)

func visit(key:String,id:String):
    switch_to(key)
    if db.active!=key:return
    if workspaces:
        var desk_id:=id
        for obj:Dictionary in db.objects.values():
            if obj.kind=="computer" and obj.get("on","")==id and obj.get("project","")==key:
                desk_id=obj.id
                break
        if db.objects.get(desk_id,{}).get("kind")=="computer" and db.objects[desk_id].get("project","")==key:
            app.monitors.workspace.select_computer(workspaces.sessions.for_desk(desk_id))
    await app.modules.travel.visit(id)

func build_corner(key:String):
    switch_to(key,"build",{"kind":"station"})

func build_home(key:String):
    if not db.projects.has(key) or not db.kind_available("house"):return
    switch_to(key)
    if db.active!=key:return
    if not db.outdoors(db.area):app.stage.go_to(db.area)
    app.open("build",{"kind":"project_home"})

func corner_sites(params:Dictionary):
    var key:String=params.key
    var root=ui.window("Visit a desk",635,664,db.projects[key].name)
    var list=U.col(U.scroll(root))
    U.stretch(list)
    for id in _bound(key):
        var row=U.button(list,"",visit.bind(key,id),U.WHITE,U.INK,"",U.TILE_SM,0,U.R_CARD)
        var box=U.row(row,U.GAP)
        U.fill(box,U.GAP)
        U.texture(box,Art.item(db,db.objects[id]),78)
        var text=U.col(box,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(text)
        U.trim(U.txt(text,app.monitors.workspace.title(workspaces.sessions.for_desk(id)) if workspaces else db.title(id),U.LEAD,U.INK,U.HEAVY))
        U.trim(U.txt(text,db.location(db.outermost(id)),U.SMALL,U.SOFT,U.REGULAR))
        U.glyph(box,"right",U.ICON,U.PINE)
    U.button(root,L10n.text("Build another workstation"),build_corner.bind(key),U.PINE,U.WHITE,"build",U.LARGE)

# The Windows presenter supplies UNC paths for Linux folders. Compare
# components on the Linux side so "Bay" and "bay" remain distinct on ext4.
func _folder_key(path:String)->String:
    if not path:return ""
    if workspaces and preload("res://desktop/platform.gd").hosted():
        path=db.native._linux(path)
    if not path:return ""
    var value:=path.replace("\\","/").simplify_path().trim_suffix("/")+"/"
    if not workspaces or (value.begins_with("/mnt/") and value.length()>6 and value[6]=="/"):
        return value.to_lower()
    return value

func _explain_folder():
    if not is_instance_valid(folder_hint):return
    if not workspaces:
        folder_hint.text=L10n.text("Save to link this folder in place.") if revised else L10n.text("Project files stay in this folder.")
        return
    var path:=_folder_key(chosen_path)
    folder_hint.text=L10n.text("New app sessions start here. Save to link this folder in place. Open apps keep their current folder.") if revised else L10n.text("Terminal, Codex CLI, Claude Code and OpenCode start here. Linking a folder keeps the original files in place.")
    U.font_color(folder_hint,U.SOFT)
    if not path:return
    for id in db.projects:
        if id==revised:continue
        var other:=_folder_key(db.projects[id].path)
        if other and (path.begins_with(other) or other.begins_with(path)):
            var term:="also uses this folder" if other==path else "uses an overlapping folder"
            folder_hint.text=L10n.text("%s %s. Editing shared files changes them in both corners.") % [db.projects[id].name,term]
            U.font_color(folder_hint,&"studio.explain_folder_text")
            return

func link_folder(path:String):
    var folder=path.simplify_path().trim_suffix("/")
    if not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder):
        app.toast(L10n.text("Choose a project folder you can open."),"folder")
        return
    if app.mode=="corner_form" and not revised:
        _set_path(folder)
        return
    for id in db.projects:
        var existing:=_folder_key(db.projects[id].path)
        if existing and existing==_folder_key(folder):
            app.open("projects",{"view":id})
            return
    # The form explains that editing changes this folder in place. Only
    # pressing Create links it to the game. A drop never copies the directory.
    app.open("corner_form",{"folder":folder})

func corner_form(params:Dictionary):
    revised=params.get("key","")
    var updating:bool=db.projects.has(revised)
    var initial:Dictionary=db.projects[revised] if updating else {}
    var book := Book.new()
    var root := book.setup(app,L10n.text("Edit work corner") if updating else L10n.text("New work corner"),
        "Keep the same project and history." if updating else "Link a folder you work in, or start with an empty one.")
    U.separation(root,U.MD)
    U.txt(root,L10n.text("Name"),U.BODY,U.INK,U.HEAVY)
    name_box=U.input(root,L10n.text("e.g. Tide clock"),initial.get("name",params.get("folder","").get_file()),U.LARGE)
    name_box.max_length=42
    U.txt(root,L10n.text("Project folder"),U.BODY,U.INK,U.HEAVY)
    chosen_path=initial.get("path",params.get("folder",""))
    var row=U.row(root,U.SNUG)
    path_box=U.input(row,L10n.text("Create a new folder on this island"),chosen_path)
    path_box.editable=false
    path_box.clear_button_enabled=false
    path_box.tooltip_text=chosen_path
    path_box.set_deferred("caret_column",chosen_path.length())
    var browse:=U.button(row,L10n.text("Browse"),_pick_path,U.MINT,U.PINE,"folder",U.LARGE)
    browse.name="BrowseCornerFolder"
    browse.tooltip_text=L10n.text("Choose a project folder")
    if updating and not workspaces:
        U.round_btn(row,"launch",L10n.text("Open project folder"),func():app.modules.computer.open_folder(chosen_path),U.ACTION,U.FOG,U.PINE)
    if not updating:
        U.round_btn(row,"close",L10n.text("Start with an empty folder"),_set_path.bind(""),U.TOOL,U.FOG)
    folder_hint=U.wrap(U.txt(root,"",U.SMALL,U.SOFT,U.REGULAR))
    _explain_folder()
    U.txt(root,L10n.text("Corner colour"),U.BODY,U.INK,U.HEAVY)
    var paints=U.row(root)
    accent_id=_accent(revised) if updating else order.size()%6
    _paints(paints)
    own_sites=initial.get("separate_sites",false)==true
    if workspaces:
        var profiles=U.col(U.sheet(root,U.WHITE,U.R_CARD,U.LG,U.MD),U.XS)
        U.txt(profiles,L10n.text("What stays separate"),U.BODY,U.INK,U.HEAVY)
        U.wrap(U.txt(profiles,L10n.text("Portable desktops share browser sign-ins and app profiles. Physical computers keep their own profiles. The folder and app set belong to the corner."),U.SMALL,U.PINE,U.REGULAR))
        U.wrap(U.txt(profiles,L10n.text("All corners use the same Linux account, file permissions and command-line logins. Choose different folders to keep projects apart."),U.SMALL,U.SOFT,U.REGULAR))
    else:
        site_locked=updating and not app.modules.browser.can_change_profile(revised)
        var sites=U.row(root,U.SNUG)
        U.txt(sites,L10n.text("Website sign-ins"),U.BODY,U.INK,U.HEAVY)
        U.gap(sites)
        site_options=U.row(sites,U.SNUG)
        site_caption=U.wrap(U.txt(root,"",U.SMALL,U.SOFT,U.REGULAR))
        _choose_sites(own_sites)
    U.txt(root,L10n.text("Note to self"),U.BODY,U.INK,U.HEAVY)
    note_box=U.text_box(root,L10n.text("Where did you leave off?"),U.EDIT_SHORT)
    note_box.text=initial.get("notes","")
    U.stretch(note_box,true)
    save_btn=U.button(book.footer(),L10n.text("Save changes") if updating else L10n.text("Create corner"),save_form,U.PINE,U.WHITE,"check",U.LARGE)
    U.stretch(save_btn)
    save_btn.name="SaveCorner"
    name_box.text_submitted.connect(func(_v):save_form())
    if params.get("notes",false):note_box.grab_focus()
    else:name_box.grab_focus()

func _choose_sites(own:bool):
    own_sites=own
    U.clear(site_options)
    for separate in [false,true]:
        var active=separate==own_sites
        var btn=U.button(site_options,L10n.text("Separate") if separate else L10n.text("Shared"),_choose_sites.bind(separate),
            U.PINE if active else U.FOG,U.WHITE if active else U.INK,"check" if active else "",U.TOOL)
        btn.name="SeparateSites" if separate else "SharedSites"
        btn.disabled=site_locked and not active
    if site_locked:
        site_caption.text=L10n.text("To switch, close this corner’s tabs and finish browser transfers first.")
    else:
        site_caption.text=L10n.text("Only this corner uses these cookies and history. Favorites are shared.") if own else L10n.text("Use the same accounts and history as other shared corners.")

func _paints(row:Control):
    U.clear(row)
    for i in SWATCHES.size():
        var choice=U.button(row,"",_dye.bind(row,i),SWATCHES[i],U.DARK,"check" if i==accent_id else "",U.LARGE,0,U.R_CONTROL,U.BODY,false)
        U.stretch(choice)
        choice.tooltip_text=["Harbour","Apricot","Ink","Wisteria","Tide","Sunflower"][i]

func _dye(row:Control,ix:int):
    accent_id=ix
    _paints(row)

func _pick_path():
    var current:=chosen_path if chosen_path and DirAccess.dir_exists_absolute(chosen_path) else ""
    app.file_dialog(FileDialog.FILE_MODE_OPEN_DIR,"Choose a project folder",_picked_path.bind(weakref(path_box)),
        "",PackedStringArray(),current)

func _picked_path(path:String,field:WeakRef):
    if is_instance_valid(path_box) and field.get_ref()==path_box:_set_path(path)

func _set_path(path:String):
    if not is_instance_valid(path_box) or app.mode!="corner_form":return
    chosen_path=path if preload("res://desktop/platform.gd").wayland() else path.replace("\\","/")
    path_box.text=chosen_path
    path_box.tooltip_text=chosen_path
    path_box.caret_column=chosen_path.length()
    _explain_folder()
    if not name_box.text.strip_edges():name_box.text=chosen_path.get_file().left(42)

func save_form():
    if app.mode!="corner_form":return
    var title=name_box.text.strip_edges()
    if not title:
        name_box.grab_focus()
        app.toast(L10n.text("Give your corner a name."),"note")
        return
    var key:String=revised if revised else db.native.uid()
    var path=chosen_path
    if not path:
        var leaf=title.validate_filename().strip_edges().left(38).strip_edges().trim_suffix(".")
        if not leaf:leaf="Corner"
        path=db.root.path_join("Corners").path_join(leaf+" - "+key.left(5))
        if DirAccess.make_dir_recursive_absolute(path)!=OK:
            app.toast(L10n.text("Couldn’t create a project folder."),"help")
            return
    if not DirAccess.dir_exists_absolute(path) or not path.is_absolute_path():
        app.toast(L10n.text("Choose a project folder you can open."),"help")
        return
    var before:Dictionary=db.projects.get(key,{})
    var item:Dictionary=before.duplicate(true) if before else db.project_entry(title,path)
    item.path=path
    item.name=title
    item.notes=note_box.text.strip_edges().left(32768)
    item.style=accent_id
    if not workspaces and before and before.get("separate_sites",false)!=own_sites and not app.modules.browser.can_change_profile(key):
        app.toast(L10n.text("Close this corner’s browser tabs before switching sign-ins."),"help")
        return
    if own_sites:item.separate_sites=true
    else:item.erase("separate_sites")
    db.projects[key]=item
    if not db.persist("projects",db.projects):
        if before:db.projects[key]=before
        else:db.projects.erase(key)
        app.toast(db.warning,"help")
        return
    if before and before.name!=title:
        var batch:=[]
        for entry in db.objects.values():
            if entry.kind=="computer" and entry.get("project","")==key and entry.name==before.name:
                var update=entry.duplicate(true)
                update.name=title
                batch.append(update)
        if batch:
            var issue=db.change({"put":batch})
            if issue:app.toast(issue,"help")
    _sort()
    if app.args.get("bind",""):
        _attach(app.args.bind,key)
        return
    if before:
        db.remember()
        ui.refresh_bar()
        app.back()
    else:switch_to(key,"projects",{"view":key})
    app.toast(L10n.text("Corner updated") if before else L10n.text("Ready to work · ")+title,"work")


