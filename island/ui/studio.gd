extends Node
## The same corner can be opened from any of its computers or directly from
## the phone. Project paths are explicit. Switching corners never moves a file.
const U=preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const Art=U.Art
const Desktop=preload("res://ui/desktop_apps.gd")
const Apps=preload("res://desktop/linux_apps.gd")
var workspaces
const SWATCHES=[&"studio.corner_finish_1", &"studio.corner_finish_2", &"studio.corner_finish_3", &"studio.corner_finish_4", &"studio.corner_finish_5", &"studio.corner_finish_6"]
var app
var ui
var db
var jobs
var prompt
var corners:=preload("res://ui/corner_order.gd").new()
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

func setup(controller):
    app=controller;ui=app.ui;db=app.db;jobs=app.service
    app.pages.merge({"projects":projects,"computer":computer,"corner_form":corner_form,"corner_sites":corner_sites})
    prompt=preload("res://ui/assistant.gd").new()
    add_child(prompt)
    prompt.setup(app,self)
    _sort()
    if app.feeds.nested:
        workspaces=preload("res://ui/corner_workspaces.gd").new()
        add_child(workspaces)
        workspaces.setup(self)

func send_prompt():prompt.send_prompt()

func _sort():
    corners.read(db)
    order=corners.all

func _accent(key:String)->int:
    return posmod(int(db.projects[key].get("style",order.find(key))),6)

func _bound(key:String):
    var result:=[]
    for item in db.objects.values():
        if item.kind=="computer" and item.get("project","")==key and not db.stored(item.id):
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

const SURFACES={"t3":"T3 Code","editor":"Workbench","browser":"Browser","codex":"Codex","reader":"PDF notes","table":"Table"}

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
    if page in ["browser","editor"] and params.get("companion",false):slot.companion=true
    if page=="browser" and params.get("paired",false):slot.paired=true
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
    if workspaces and page not in ["codex","table"]:
        return workspaces.plan(key,last)
    if not SURFACES.has(page) or not app.pages.has(page):return {}
    if page=="t3":
        var kind=last.get("native","t3")
        if not Desktop.title(kind):return {}
        return {"page":"t3"} if kind=="t3" else {"page":"t3","native":kind}
    if page in ["reader","table"] and not db.objects.has(last.get("id","")):return {}
    return last

func resume(key:String,fallback:=""):
    if not db.projects.has(key):return
    if workspaces:workspaces.refresh()
    var slot:Dictionary=last_view(key).duplicate()
    if workspaces:
        if slot.get("page")=="linux_set":
            workspaces.open_set(key)
            return
        if not slot:
            activate(key,"browser")
            return
    if not slot:
        activate(key,fallback if fallback in ["editor","codex","browser","t3"] else "browser")
        return
    var page:String=slot.page
    slot.erase("page")
    activate(key,page,slot)

func surface_title(slot:Dictionary)->String:
    if slot.get("page")=="linux_window":return Apps.name_of(slot)
    if slot.get("page")=="linux_set":return "app set"
    if workspaces and slot.get("page")=="codex":return "Pip chat"
    if slot.get("page")=="t3":return Desktop.title(slot.get("native","t3"))
    return SURFACES.get(slot.get("page",""),"Browser")

func _resume_action(row:Control,key:String)->Button:
    var last:=last_view(key)
    if not last:return null
    var title:String="split view" if last.get("paired",false) else surface_title(last)
    if last.has("reference"):title="comparison"
    if last.get("companion",false):title="with Codex"
    var button=U.button(row,last.get("verb","Resume")+" "+title,resume.bind(key),U.PINE,U.WHITE,"right",U.LARGE)
    button.tooltip_text="Pick up here with Ctrl + Space on the island"
    var n:int=corners.slots.find(key)
    if n>=0 and n<6:button.tooltip_text+="\nFrom any workspace    Ctrl + Shift + %d"%(n+1)
    U.stretch(button)
    return button

func activate_index(index:int,work:=false):
    if index<0 or index>=corners.COUNT:return
    var next:String=corners.slots[index]
    if not next:
        app.toast("Assign Ctrl + %d in Work corners."%(index+1),"work")
        return
    if work or SURFACES.has(app.mode):
        if next==db.active and SURFACES.has(app.mode):return
        resume(next,app.mode)
    else:activate(next)

func activate(key:String,dest:="",values:={}):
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
    elif different:app.toast("Switched to "+db.project().name,"work")

func _desk_action(id:String,key:String):
    if id:
        _attach(id,key)
        return
    activate(key)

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
    activate(key,"computer",{"id":id})
    app.toast("This computer now opens "+db.project().name,"laptop")

func projects(params:Dictionary):
    _sort()
    var bind:String=params.get("bind","")
    var help_text:="Choose which corner opens at this desk." if bind else "Pick a number to assign Ctrl + 1–6. Add Shift to resume your work."
    if workspaces:
        workspaces.refresh()
        help_text="The old corner keeps its windows and profiles. This desk opens the new corner separately." if bind else "Each corner is a workspace for one folder. Ctrl + 1–6 switches corners. Add Shift to resume."
    var root=ui.window("Assign this computer" if bind else "Work corners",1168 if workspaces else 1116,852 if workspaces else 798,help_text)
    var body=U.row(root,U.XL)
    U.stretch(body,true)
    var nav=U.col(body)
    nav.custom_minimum_size.x=365.
    find_box=U.input(nav,"Find by name, folder or note",params.get("query",""),U.LARGE)
    find_box.max_length=180
    find_box.tooltip_text="Search both lists. Use ↑ and ↓ to choose a match, then Enter to switch."
    find_box.gui_input.connect(_move_result)
    find_box.text_changed.connect(_filter)
    find_box.text_submitted.connect(_choose_result)
    tabs=U.row(nav,U.SNUG)
    scroll=U.scroll(nav)
    rows=U.col(scroll,U.SNUG)
    U.stretch(rows)
    if workspaces:
        U.button(nav,"Find windows & chats",app.open.bind("quick_find"),U.WHITE,U.PINE,"find",U.LARGE).name="FindWork"
    add_btn=U.button(nav,"New corner",app.open.bind("corner_form",{"bind":bind}),U.MINT,U.PINE,"plus",U.LARGE)
    pane=U.sheet(body,U.WHITE,U.R_DIALOG,U.XL,U.LG)
    U.stretch(pane,true)
    selected=params.get("view",db.active)
    viewing_away=params.get("away",selected in corners.away)
    search_index.clear()
    for key in order:
        var project:Dictionary=db.projects[key]
        search_index[key]=("%s\n%s\n%s"%[project.name,_path_label(project.path),project.get("notes","")]).to_lower().replace("\\","/")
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
    else:activate(selected)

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
    ready_tab=U.button(tabs,"Working   %d"%ready.size(),_show_list.bind(false),
        U.PINE if not viewing_away else U.FOG,U.WHITE if not viewing_away else U.INK,"work",U.TOOL)
    away_tab=U.button(tabs,"Put away   %d"%stored.size(),_show_list.bind(true),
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
    U.txt(col,"No matches here" if searching else "Nothing put away yet",U.HEADING,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    var hint:String
    if searching:
        hint="Try a different name, folder or note."
        if other_count:hint="There’s a match in your other list." if other_count==1 else "Your other list has %d matches."%other_count
    else:
        hint="Put away a finished corner to keep your list short. Its files, tabs and chats stay together."
    U.wrap(U.txt(col,hint,U.BODY,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    if other_count:
        var title="Go to Working" if viewing_away else "Go to Put away"
        U.button(col,title,_show_list.bind(not viewing_away),U.MINT,U.PINE,"right",U.LARGE)
    if searching:U.button(col,"Clear search",_clear_search,U.FOG,U.INK,"close",U.LARGE)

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
    line.tooltip_text=project.name+"\n"+_path_label(project.path)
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
    if jobs.turns.has(key) or jobs.unseen.has(key):
        if workspaces:tag="Pip   ·   "+("New reply" if jobs.unseen.has(key) and not jobs.turns.has(key) else jobs.summary(key))
        else:tag="Codex   ·   "+jobs.summary(key)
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
        U.trim(U.txt(row,"Using this corner brings it back.",U.SMALL))
        put_btn=U.button(row,"Bring back",_bring_back.bind(key),U.PINE,U.WHITE,"undo", U.TOOL)
        put_btn.tooltip_text="Return this corner without switching projects"
        return
    U.txt(row,"Ctrl  +",U.BODY,U.INK,U.HEAVY)
    var current:int=corners.slots.find(key)
    for i in corners.COUNT:
        var owner:String=corners.slots[i]
        var bg:Variant=SWATCHES[_accent(owner)] if owner else U.WHITE
        var chip=U.button(row,str(i+1),_assign_slot.bind(key,i),U.PINE if current==i else bg,
            U.WHITE if current==i else U.INK,"",U.TOOL,0,U.R_SMALL,U.BODY)
        U.min_width(chip, U.ACTION)
        key_buttons.append(chip)
        var tip="Assign Ctrl + %d"%(i+1)
        if current==i:tip="Clear Ctrl + %d"%(i+1)
        elif owner:tip+="   ·   "+("Swap with " if current>=0 else "Reassign from ")+db.projects[owner].name
        chip.tooltip_text=tip+"\nCtrl + Shift + %d resumes the assigned corner."%(i+1)
    U.gap(row)
    put_btn=U.button(row,"Put away",_put_away.bind(key),&"studio.shortcuts_button",U.INK,"folder", U.TOOL)
    var ready:Array=corners.visible_keys(false)
    put_btn.disabled=ready.size()<=1
    if put_btn.disabled:put_btn.tooltip_text="Keep one working corner. Create or bring back another first."
    elif key==db.active:
        ready.erase(key)
        put_btn.tooltip_text="Keep files, tabs and chats. Switch to "+db.projects[ready[0]].name+"."
    else:put_btn.tooltip_text="Remove from Working. Keep files, tabs, chats and desk links."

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
        activate(current,"projects",{"view":current,"bind":app.args.get("bind","")})
    else:
        _refresh(true)
    app.toast("Corner put away. Its files and desks are still here.","folder")

func _wake(key:String)->bool:
    if corners.bring_back(db,key):return true
    app.toast(db.warning,"help")
    return false

func _bring_back(key:String):
    if not _wake(key):return
    viewing_away=false
    selected=key
    _refresh(true)
    app.toast("Back on your Working list","work")

func _details(key:String,bind:String):
    var content=U.col(pane)
    var stack=db.projects[key]
    var top=U.row(content,U.LG)
    _decorate(key,"desk",top,67)
    var heading=U.col(top,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(heading)
    U.trim(U.txt(heading,stack.name,U.TITLE,U.INK,U.HEAVY))
    var description=U.trim(U.txt(heading,_path_label(stack.path),U.SMALL,U.SOFT,U.REGULAR))
    description.tooltip_text=stack.path
    if workspaces and not bind:
        var settings=U.button(top,"Settings",app.open.bind("corner_settings",{"key":key}),U.FOG,U.PINE,"settings", U.TOOL)
        settings.name="CornerSettings"
        settings.tooltip_text="See what is shared, change apps, desk keys and Pip settings"
    U.round_btn(top,"edit","Edit this corner",app.open.bind("corner_form",{"key":key,"bind":bind}),U.ACTION,U.FOG)
    var destinations=_bound(key)
    if workspaces:workspaces.details(content,key)
    else:_counts(content,key,stack,destinations)
    _shortcuts(content,key)
    _work_apps(content,key,true)
    if workspaces:workspaces.preset_bar(content,key)
    var memo=U.sheet(content,&"studio.details_panel",U.R_CARD,U.LG,U.MD)
    U.stretch(memo,true)
    var pad=U.col(memo,U.SNUG)
    var head=U.row(pad,U.SNUG)
    U.glyph(head,"note",U.ICON_MD,U.SOFT)
    U.txt(head,"For next time",U.BODY,U.INK,U.HEAVY)
    U.gap(head)
    U.round_btn(head,"edit","Edit project note",app.open.bind("corner_form",{"key":key,"bind":bind,"notes":true}),U.DENSE,U.CLEAR)
    var note=U.scroll(pad)
    var text:String=stack.get("notes","")
    if not text:
        text="Browser and T3 profiles stay with this desk. Project files and Pip chats are shared across this corner’s desks." if workspaces else "Leave yourself a note here. Your browser tabs, files and Codex chat will be waiting when you come back."
    U.wrap(U.txt(note,text,U.BODY,U.SOFT if not stack.get("notes","") else U.INK,U.REGULAR))
    var travel=U.row(content,U.SM)
    if destinations:
        var one=destinations.size()==1
        var desk_label:="Visit desk" if one else "Visit a desk"
        if one and not app.modules.travel.label(destinations[0]):desk_label="Use desk"
        var button=U.button(travel,desk_label,visit.bind(key,destinations[0]) if one else app.open.bind("corner_sites",{"key":key}),U.FOG,U.INK,"location",U.LARGE)
        U.stretch(button)
    build_btn=U.button(travel,"Build workstation",build_corner.bind(key),U.MINT,U.PINE,"build",U.LARGE)
    U.stretch(build_btn)
    house_btn=U.button(travel,"Build home",build_home.bind(key),U.MINT,U.PINE,"home", U.ACTION)
    house_btn.tooltip_text="Build a furnished project home on this island"
    var label:String="Assign to this computer" if bind else ("Return to island" if key==db.active else "Switch to this corner")
    var actions=U.row(content,U.SM)
    var last=last_view(key)
    var can_resume:bool=not bind and not last.is_empty() and last.get("page")!="linux_set"
    bind_btn=U.button(actions,label,_desk_action.bind(bind,key),U.FOG if can_resume else U.PINE,U.INK if can_resume else U.WHITE,"check" if bind else "right",U.HERO,U.MD,U.R_CARD,U.BODY)
    U.stretch(bind_btn)
    resume_btn=_resume_action(actions,key) if can_resume else null


func _counts(content:Control,key:String,stack:Dictionary,destinations:Array):
    var bar=U.row(content,U.SM)
    var urls:Dictionary=db.profiles.get("sessions",{}).get(key,{})
    var tabs:int=urls.get("urls",[]).size()
    var n:int=stack.files.size()
    U.badge(bar,"%d browser tab%s"%[tabs,"" if tabs==1 else "s"],U.SEA)
    var editor=app.modules.get("editor")
    if editor and editor.edits.get(key,false):
        U.badge(bar,"Unsaved code",U.SUN,U.INK)
    elif editor and editor.kept.has(key):
        U.badge(bar,"Kept drafts",U.SUN,U.INK)
    else:
        U.badge(bar,"%d file%s open"%[n,"" if n==1 else "s"],U.MINT)
    U.badge(bar,"%d desk%s"%[destinations.size(),"" if destinations.size()==1 else "s"],U.FOG,U.INK)

func _reveal(control:int,target:int):
    if is_instance_id_valid(control) and is_instance_id_valid(target):
        var scroll=instance_from_id(control)
        var child=instance_from_id(target)
        if scroll.is_inside_tree() and scroll.is_ancestor_of(child):
            scroll.ensure_control_visible(child)

func _path_label(folder:String)->String:
    if folder.replace("\\","/").begins_with(db.root.replace("\\","/")+"/"):
        return "On this island   /   "+folder.get_file()
    return folder

func visit(key:String,id:String):
    activate(key)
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
    activate(key,"build",{"kind":"station"})

func build_home(key:String):
    if not db.projects.has(key):return
    activate(key)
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
    U.button(root,"Build another workstation",build_corner.bind(key),U.PINE,U.WHITE,"build",U.LARGE)

func _work_apps(parent:Control,key:String,compact:=false,computer_id:=""):
    var row:=U.row(parent,U.SM)
    if workspaces:
        var owner:String=workspaces.sessions.for_desk(computer_id) if computer_id else workspaces.sessions.portable(key)
        var web := Apps.choice(app.monitors.workspace.browser(owner))
        for entry in [[web[0],"Browser"],["t3","T3"],["editor","Code"],["terminal","Terminal"],["codex","Codex"],["opencode","OpenCode"],["claude","Claude"]]:
            var item := Apps.choice(entry[0])
            var title: String = "Claude" if item[0]=="claude" else item[1]
            var params := {"kind":item[0],"owner":owner}
            var tile := _work_tile(row,item[2],title,activate.bind(key,"linux_app",params),U.WHITE,compact)
            tile.name = "Desk"+entry[1]
            tile.tooltip_text = "Open or resume "+title+" on "+app.monitors.workspace.title(owner)
            if item[0] in Apps.FOLDER_APPS:tile.tooltip_text+="\nStarts in "+db.projects[key].path
        return
    if OS.get_name()=="macOS":
        var claude:=_work_tile(row,"claude","Claude",activate.bind(key,"claude"),U.FOG,compact)
        claude.name="DeskClaude"
        claude.tooltip_text="Open Claude Code in "+db.projects[key].name
    for native:String in Desktop.APPS:
        var entry:Dictionary=Desktop.APPS[native]
        var route:=activate.bind(key,"t3",Desktop.options(native,computer_id))
        var tile:=_work_tile(row,entry.badge,entry.title,route,SWATCHES[_accent(key)],compact)
        tile.name="Desk"+entry.key
        tile.tooltip_text=entry.tip
    for entry in [["browser","Browser","browser","Web"],["editor","Code","editor","Code"],["agent","Codex","codex","Codex"]]:
        var tile:=_work_tile(row,entry[0],entry[1],activate.bind(key,entry[2]),U.FOG,compact)
        tile.name="Desk"+entry[3]
        tile.tooltip_text="Open "+("the island browser" if entry[2]=="browser" else entry[1])+" in "+db.projects[key].name

func _work_tile(row:Control,icon:String,title:String,route:Callable,color:Variant,compact:bool)->Button:
    var tile:=U.button(row,"",route,color,U.INK,"",U.TILE_SM if compact else U.TILE_MD,0,U.R_CARD)
    tile.accessibility_name=title
    U.stretch(tile)
    var col:=U.col(tile,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.fill(col,U.XXS)
    U.texture(col,ui.badge(icon),U.BADGE if compact else U.EMBLEM).size_flags_horizontal=U.MID
    U.txt(col,title,U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    return tile

func _launch(which:String):
    var result=JSON.parse_string(db.native.launch(which,db.project().path))
    if result.has("error"):app.toast(result.error,"help")
    else:app.toast("Opening desktop application","launch")

func computer(params:Dictionary):
    var id:String=params.id
    if not db.objects.has(id):app.close_all();return
    var pc:Dictionary=db.objects[id]
    var key:String=pc.get("project",db.active)
    if not db.projects.has(key):key=db.active
    if not _wake(key):
        app.back()
        return
    if key!=db.active:
        db.active=key
        db.remember()
        ui.refresh_bar()
    var owner:String=workspaces.sessions.for_desk(id) if workspaces else id
    if workspaces:app.monitors.workspace.select_computer(owner)
    var machine_name:String=app.monitors.workspace.title(owner) if workspaces else db.title(id)
    var root=ui.window(machine_name,736,752 if app.feeds.nested else 812,db.location(id),true)
    var card=U.sheet(root,SWATCHES[_accent(key)],U.R_GROUP,U.MD,U.MD)
    var row=U.row(card,U.LG)
    if app.modules.screens.has_shot(key):
        U.round_btn(row,"close","Clear the still from all computers in this corner",app.modules.screens.clear.bind(key),U.TOOL,U.WHITE,U.PINE)
        U.texture(row,app.modules.screens.shots.get(key),98,76)
    else:U.texture(row,Art.item(db,pc),95)
    var label=U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(label)
    U.txt(label,"Work corner",U.SMALL,U.SOFT,U.REGULAR)
    U.trim(U.txt(label,db.project().name,U.HEADING,U.DARK,U.HEAVY))
    U.trim(U.txt(label,_path_label(db.project().path),U.SMALL,U.SOFT,U.REGULAR)).tooltip_text=db.project().path
    var screens:=U.button(row,"PC apps",app.open_desktop,U.PINE,U.WHITE,"laptop", U.TOOL)
    screens.name="OpenMonitors"
    screens.tooltip_text="Open Windows apps    F8"
    if app.feeds.nested:
        screens.pressed.disconnect(app.open_desktop)
        screens.pressed.connect(app.open.bind("app_library",{"computer":id}))
        screens.text="All apps"
        screens.icon=U.Ink.line("grid",U.WHITE)
        screens.tooltip_text="Search installed Linux apps on this computer"
    if app.pages.has("board"):U.round_btn(row,"pin","Research board",app.open.bind("board"),U.LARGE,U.WHITE)
    U.round_btn(row,"work","Assign a different corner",app.open.bind("projects",{"bind":id}),U.LARGE,U.WHITE)
    _work_apps(root,key,false,id)
    _desktop_choice(root,id,Desktop.first(pc))
    var tray=U.sheet(root,U.WHITE,U.R_CARD,U.LG,U.MD)
    var usb=U.row(tray)
    var inside:Array=db.inside(id)
    U.texture(usb,Art.icon("usb",int(inside[0].style) if inside else 2),78)
    var sub=U.col(usb,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(sub)
    U.trim(U.txt(sub,db.title(inside[0].id) if inside else "USB port",U.LEAD,U.INK,U.HEAVY))
    U.trim(U.txt(sub,"%d items on drive"%db.inside(inside[0].id).size() if inside else "Insert a drive from your pockets",U.SMALL,U.SOFT,U.REGULAR))
    U.button(usb,"Open" if inside else "Insert",app.open.bind("storage",{"id":inside[0].id if inside else id}),U.FOG,U.INK,"right")
    var nav=U.row(root,U.SM)
    if app.pages.has("drawer"):
        U.stretch(U.button(nav,"Project files",app.open.bind("drawer",{"id":inside[0].id} if inside else {}),U.FOG,U.INK,"folder",U.LARGE))
    else:U.stretch(U.button(nav,"Assign corner",app.open.bind("projects",{"bind":id}),U.FOG,U.INK,"work",U.LARGE))
    var keyboard=""
    var chair=""
    for item in db.objects.values():
        if item.get("computer","")!=id or item.holder:continue
        if item.kind=="keyboard":keyboard=item.id
        if item.kind in ["chair","desk_chair"]:chair=item.id
    if keyboard:U.stretch(U.button(nav,"Keycaps",app.open.bind("customize",{"id":keyboard}),U.FOG,U.INK,"paint",U.LARGE))
    if chair and app.stage.nodes.has(chair):U.stretch(U.button(nav,"Stand" if app.stage.sit==chair else "Take a seat",_sit.bind(chair),U.MINT,U.PINE,"laptop",U.LARGE))
    U.gap(root)
    if app.feeds.nested:
        var space = app.monitors.workspace
        var open: Array = space.windows_at(owner)
        var details := U.row(root,U.GAP)
        var message := "This computer’s own app profiles" if not open else ("%d open window%s" % [open.size(),"" if open.size()==1 else "s"])
        U.stretch(U.txt(details,message,U.SMALL,U.SOFT))
        U.button(details,"Pip chat",activate.bind(key,"codex"),U.FOG,U.PINE,"agent", U.TOOL).name="DeskPip"
        if workspaces._set_for(key):
            U.button(details,"Open set",workspaces.open_set.bind(key,owner),U.MINT,U.PINE,"split", U.TOOL).name="DeskOpenSet"
        else:
            U.button(details,"Set up apps",app.open.bind("corner_preset",{"key":key}),U.WHITE,U.PINE,"settings", U.TOOL).name="DeskPreset"
        var actions:=U.row(root,U.SM)
        U.stretch(U.button(actions,"Back to island",app.close_all,U.FOG,U.INK,"home",U.LARGE))
        U.stretch(U.button(actions,"Resume windows" if open else "Choose an app",space.switch_to.bind(owner),U.PINE,U.WHITE,"split",U.LARGE))
        return
    U.txt(root,"Open on Windows",U.SMALL,U.SOFT)
    var external=U.row(root,U.SM)
    if db.info.apps.editor:U.stretch(U.button(external,db.info.apps.editor,_launch.bind("editor"),U.WHITE,U.INK,"launch"))
    U.stretch(U.button(external,"Project folder",_open_folder.bind(db.project().path),U.WHITE,U.INK,"folder"))
    var actions=U.row(root,U.SM)
    var returning:bool=not last_view(key).is_empty()
    U.stretch(U.button(actions,"Back to island",app.close_all,U.FOG if returning else U.PINE,U.INK if returning else U.WHITE,"home",U.LARGE))
    resume_btn=_resume_action(actions,key)

func _desktop_choice(parent:Control,id:String,current:String):
    var strip:=U.row(parent,U.SNUG)
    U.glyph(strip,"pin",U.ICON_MD,U.PINE)
    U.txt(strip,"Open first",U.SMALL,U.DARK,U.HEAVY)
    U.gap(strip,U.XS)
    for kind:String in [""]+Desktop.APPS.keys():
        if app.feeds.nested and kind=="wechat":continue
        var active:=kind==current
        var title:=Desktop.title(kind) if kind else "Menu"
        if app.feeds.nested and kind=="browser":title=Apps.choice(app.monitors.workspace.browser(workspaces.sessions.for_desk(id)))[1]
        var button:=U.button(strip,title,_pin_desktop.bind(id,kind),U.PINE if active else U.FOG,
            U.WHITE if active else U.INK,"check" if active else "",U.TOOL)
        button.name="PinDesktop"+(Desktop.APPS[kind].key if kind else "Menu")
        button.accessibility_name="Open "+title+" first"+(" · Selected" if active else "")
        button.tooltip_text="Return to the computer menu" if not kind or active else "Open "+title+" first on this computer"
        U.stretch(button)

func _pin_desktop(id:String,kind:String):
    if db.objects.get(id,{}).get("kind")!="computer" or (kind and kind not in Desktop.APPS):return
    var machine:Dictionary=db.objects[id].duplicate(true)
    var current:=Desktop.first(machine)
    if kind==current:
        if not kind:return
        kind=""
    machine.erase("open_t3")
    machine.erase("open_native")
    if kind=="t3":machine.open_t3=true
    elif kind:machine.open_native=kind
    var issue:String=db.change({"put":[machine]},true)
    if issue:
        app.toast(issue,"help")
        return
    app.redraw()
    var label:String=Apps.choice(app.monitors.workspace.browser(workspaces.sessions.for_desk(id)))[1] if workspaces and kind=="browser" else Desktop.title(kind)
    app.toast(label+" opens first. Right-click for Computer menu." if kind else "This computer opens its menu.","laptop")

func _sit(id:String):
    app.close_all()
    app.use_world(id)

func _open_folder(path:String):
    if workspaces:return
    if not DirAccess.dir_exists_absolute(path):app.toast("This folder isn’t available.","help");return
    if OS.shell_open(path)!=OK:app.toast("Couldn’t open the project folder.","help")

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
        folder_hint.text="Workbench uses this folder. Save to link it in place." if revised else "Workbench saves directly in this folder. Codex starts in read-only mode."
        return
    var path:=_folder_key(chosen_path)
    folder_hint.text="New app sessions start here. Save to link this folder in place. Open apps keep their current folder." if revised else "Terminal, Codex CLI, Claude Code and OpenCode start here. Pip starts read-only. Linking a folder keeps the original files in place."
    U.font_color(folder_hint,U.SOFT)
    if not path:return
    for id in db.projects:
        if id==revised:continue
        var other:=_folder_key(db.projects[id].path)
        if other and (path.begins_with(other) or other.begins_with(path)):
            var term:="also uses this folder" if other==path else "uses an overlapping folder"
            folder_hint.text="%s %s. Editing shared files changes them in both corners." % [db.projects[id].name,term]
            U.font_color(folder_hint,&"studio.explain_folder_text")
            return

func link_folder(path:String):
    var folder=path.simplify_path().trim_suffix("/")
    if not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder):
        app.toast("Choose a project folder you can open.","folder")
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
    var root := book.setup(app,"Edit work corner" if updating else "New work corner",
        "Keep the same project and history." if updating else "Link a folder you work in, or start with an empty one.")
    U.separation(root,U.MD)
    U.txt(root,"Name",U.BODY,U.INK,U.HEAVY)
    name_box=U.input(root,"e.g. Tide clock",initial.get("name",params.get("folder","").get_file()),U.LARGE)
    name_box.max_length=42
    U.txt(root,"Project folder",U.BODY,U.INK,U.HEAVY)
    chosen_path=initial.get("path",params.get("folder",""))
    var row=U.row(root,U.SNUG)
    path_box=U.input(row,"Create a new folder on this island",chosen_path)
    path_box.editable=false
    path_box.clear_button_enabled=false
    path_box.tooltip_text=chosen_path
    path_box.set_deferred("caret_column",chosen_path.length())
    var browse:=U.button(row,"Browse",_pick_path,U.MINT,U.PINE,"folder",U.LARGE)
    browse.name="BrowseCornerFolder"
    browse.tooltip_text="Choose a project folder"
    if updating and not workspaces:
        U.round_btn(row,"launch","Open project folder",func():_open_folder(chosen_path),U.ACTION,U.FOG,U.PINE)
    if not updating:
        U.round_btn(row,"close","Start with an empty folder",_set_path.bind(""),U.TOOL,U.FOG)
    folder_hint=U.wrap(U.txt(root,"",U.SMALL,U.SOFT,U.REGULAR))
    _explain_folder()
    U.txt(root,"Corner colour",U.BODY,U.INK,U.HEAVY)
    var paints=U.row(root)
    accent_id=_accent(revised) if updating else order.size()%6
    _paints(paints)
    own_sites=initial.get("separate_sites",false)==true
    if workspaces:
        var profiles=U.col(U.sheet(root,U.WHITE,U.R_CARD,U.LG,U.MD),U.XS)
        U.txt(profiles,"What stays separate",U.BODY,U.INK,U.HEAVY)
        U.wrap(U.txt(profiles,"Portable desktops share browser sign-ins and app profiles. Physical computers keep their own profiles. The folder, Pip chats and app set belong to the corner.",U.SMALL,U.PINE,U.REGULAR))
        U.wrap(U.txt(profiles,"All corners use the same Linux account, file permissions and command-line logins. Choose different folders to keep projects apart.",U.SMALL,U.SOFT,U.REGULAR))
    else:
        site_locked=updating and not app.modules.browser.can_change_profile(revised)
        var sites=U.row(root,U.SNUG)
        U.txt(sites,"Website sign-ins",U.BODY,U.INK,U.HEAVY)
        U.gap(sites)
        site_options=U.row(sites,U.SNUG)
        site_caption=U.wrap(U.txt(root,"",U.SMALL,U.SOFT,U.REGULAR))
        _choose_sites(own_sites)
    U.txt(root,"Note to self",U.BODY,U.INK,U.HEAVY)
    note_box=U.text_box(root,"Where did you leave off?",U.EDIT_SHORT)
    note_box.text=initial.get("notes","")
    U.stretch(note_box,true)
    save_btn=U.button(book.footer(),"Save changes" if updating else "Create corner",save_form,U.PINE,U.WHITE,"check",U.LARGE)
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
        var btn=U.button(site_options,"Separate" if separate else "Shared",_choose_sites.bind(separate),
            U.PINE if active else U.FOG,U.WHITE if active else U.INK,"check" if active else "",U.TOOL)
        btn.name="SeparateSites" if separate else "SharedSites"
        btn.disabled=site_locked and not active
    if site_locked:
        site_caption.text="To switch, close this corner’s tabs and finish browser transfers first."
    else:
        site_caption.text="Only this corner uses these cookies and history. Favorites are shared." if own else "Use the same accounts and history as other shared corners."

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
        app.toast("Give your corner a name.","note")
        return
    var key:String=revised if revised else db.native.uid()
    var path=chosen_path
    if not path:
        var leaf=title.validate_filename().strip_edges().left(38).strip_edges().trim_suffix(".")
        if not leaf:leaf="Corner"
        path=db.root.path_join("Corners").path_join(leaf+" - "+key.left(5))
        if DirAccess.make_dir_recursive_absolute(path)!=OK:
            app.toast("Couldn’t create a project folder.","help")
            return
    if not DirAccess.dir_exists_absolute(path) or not path.is_absolute_path():
        app.toast("Choose a project folder you can open.","help")
        return
    var before:Dictionary=db.projects.get(key,{})
    if before and jobs.turns.has(key) and _folder_key(path)!=_folder_key(before.path):
        app.toast("Let this corner’s chat finish before changing its folder.","agent")
        return
    var item:Dictionary=before.duplicate(true) if before else db.project_entry(title,path)
    item.path=path
    item.name=title
    item.notes=note_box.text.strip_edges().left(32768)
    item.style=accent_id
    if not workspaces and before and before.get("separate_sites",false)!=own_sites and not app.modules.browser.can_change_profile(key):
        app.toast("Close this corner’s browser tabs before switching sign-ins.","help")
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
    else:activate(key,"projects",{"view":key})
    app.toast("Corner updated" if before else "Ready to work · "+title,"work")


