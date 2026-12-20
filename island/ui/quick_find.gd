extends Node
## One local palette for the whole game. Selecting a search result can open
## a tool. It cannot send a message, export a file or operate an appliance.
const U=preload("res://ui/paint.gd")
const Index=preload("res://core/find_index.gd")
const FROM=["","browser","editor","t3","phone","search","projects","computer","codex","chats","codex_tasks","board","drawer","bag","islands","tuner"]
const CHUNK:=18
var app
var ui
var db
var index:=Index.new()
var query:LineEdit
var list:VBoxContainer
var scroll:ScrollContainer
var count:Label
var action:Button
var rename:Button
var alias_box:LineEdit
var visit:Button
var chips:={}
var results:=[]
var buttons:Array[Button]=[]
var selected:=0
var filter:="All"
var filters:=Index.FILTERS
var corner:=""
var _activity:=[]
var _until_refresh:=0.

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    if app.feeds.nested:
        filters=Index.WORK_FILTERS
        app.pages.window_name=window_name
    app.pages.quick_find=present
    app.screen_change.connect(_changing)
    set_process(false)

func toggle():
    if app.busy or not app.initialized:return
    if app.mode=="quick_find":
        app.back()
    elif app.mode in FROM:
        app.open("quick_find")

func _changing(before:String,after:String):
    if before=="browser" and after=="quick_find":
        # Distinguish the new tab page from the last live page under it.
        if app.modules.browser.empty and app.trail and app.trail.back()[0]=="browser":
            app.trail.back()[1].start_page=true
    if before=="quick_find":
        set_process(false)
        _activity.clear()
        index.rows.clear()
        results.clear()
        chips.clear()
        buttons.clear()

func present(params:Dictionary):
    corner=params.get("corner","")
    var has_corners: bool = app.work_corners() != null
    if not has_corners or not db.projects.has(corner):corner=""
    if app.feeds.nested:app.modules.app_library.refresh()
    var choices: Array = Index.WORK_FILTERS if app.feeds.nested else Index.FILTERS
    filters=choices.filter(func(k):return (has_corners or k!="Corners") and (not corner or k not in ["Tools","Island"]))
    ui.dim(.38)
    var shell:=U.sheet(ui.overlay,U.PAPER,U.R_FRAME,U.XXL,U.XL)
    U.anchor(shell,Control.PRESET_CENTER,Vector2(910 if app.feeds.nested else 850,765))
    shell.name="QuickFind"
    var box:=U.col(shell,U.MD)
    var top:=U.row(box,U.GAP)
    U.texture(top,ui.badge("find"),U.BADGE)
    U.txt(top,"Quick find",U.TITLE,U.INK,U.HEAVY)
    U.key(top,"Ctrl  Alt  K",U.FOG,U.SOFT)
    U.gap(top)
    if corner:
        U.trim(U.txt(top,db.projects[corner].name,U.SMALL,U.PINE,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT),94.)
        U.button(top,"All corners",_everywhere,U.MINT,U.PINE,"close",U.TOOL).name="EveryCorner"
    else:
        U.trim(U.txt(top,"All corners" if app.feeds.nested and has_corners else db.project().name,U.SMALL,U.PINE,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT),94.)
    U.round_btn(top,"close","Go back    Esc",app.back,U.TOOL,U.FOG)
    var hint := "Search windows, apps, chats and files" if app.feeds.nested else "Find a tab, file, card, place or tool"
    if has_corners: hint = "Search windows, apps, chats, corners and files" if app.feeds.nested else "Find a corner, tab, file, card, place or tool"
    query=U.input(box,hint,params.get("query",""),U.HERO)
    query.name="Query"
    query.max_length=200
    U.type_size(query, U.LEAD)
    var categories:=U.row(box,U.SNUG)
    chips={}
    for k in filters:
        chips[k]=U.button(categories,k,choose.bind(k),U.FOG,U.PINE,"", U.COMPACT)
        chips[k].name="Filter"+k
    U.gap(categories)
    count=U.txt(categories,"",U.SMALL,U.SOFT)
    var pad:=U.sheet(box,U.WHITE,U.R_CARD,U.SM,U.SM)
    U.stretch(pad,true)
    scroll=U.scroll(pad)
    list=U.col(scroll,U.XS)
    U.stretch(list)
    var foot:=U.row(box,U.SM)
    U.key(foot,"↑ ↓",U.FOG,U.INK)
    U.txt(foot,"Move",U.SMALL,U.SOFT,U.REGULAR)
    U.gap(foot,U.XS)
    U.key(foot,"Tab",U.FOG,U.INK)
    U.txt(foot,"Filter",U.SMALL,U.SOFT,U.REGULAR)
    U.gap(foot)
    if app.feeds.nested:
        rename=U.button(foot,"Name",_name_result,U.FOG,U.PINE,"edit", U.ACTION)
        rename.name="NameWindow"
        rename.tooltip_text="Give this app a name you can find again"
    visit=U.button(foot,"Visit",follow.bind(true),U.MINT,U.PINE,"location", U.ACTION)
    visit.name="GoThere"
    visit.tooltip_text="Walk over to this object    Ctrl + Enter"
    action=U.button(foot,"Open",follow.bind(false),U.PINE,U.WHITE,"right", U.ACTION)
    action.name="OpenResult"
    action.tooltip_text="Open the highlighted match    Enter"
    index.rebuild(app)
    if app.feeds.nested:
        _activity=_state()
        _until_refresh=.35
        set_process(true)
    query.text_changed.connect(_find)
    query.text_submitted.connect(func(_v):follow(false))
    choose(params.get("filter","All"))
    query.grab_focus()
    query.caret_column=query.text.length()
    ui.set_window_panel(shell)

# While open, watch only already-cached client metadata and task counts.
# Rebuild when something visible changes. An arriving reply or a slow app
# must not move the keyboard selection to another conversation.
func _state()->Array:
    var state:=[app.service.turns.size(),app.service.update_count(),app.service.question_count(),app.feeds._has_apps,app.modules.crew.app_revision]
    if app.feeds.nested:state.append(preload("res://desktop/linux_apps.gd").revision)
    for item:Dictionary in app.feeds.clients.values():
        state.append([item.get("token"),item.get("state"),item.get("title"),item.get("suspended")])
    return state

func _identity(item:Dictionary)->Array:
    if item.type=="window":return [item.type,item.owner,item.kind,item.instance,item.get("token","")]
    if item.type=="launcher":return [item.type,item.owner,item.kind]
    if item.type=="chat":return [item.type,item.key,item.chat]
    return [item.type,item.get("key"),item.get("id"),item.get("card"),item.title]

func _process(dt:float):
    if app.mode!="quick_find":return
    _until_refresh-=dt
    if _until_refresh>0. or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):return
    _until_refresh=.35
    var state:=_state()
    if state==_activity:return
    _activity=state
    var keep:=_identity(results[selected]) if selected>=0 else []
    var old_scroll:=scroll.scroll_vertical
    var was_visible:=selected>=0 and scroll.get_global_rect().intersects(buttons[selected].get_global_rect())
    index.rebuild(app)
    _find(query.text)
    if not keep:return
    for n in results.size():
        if _identity(results[n])==keep:
            _select(n,false)
            scroll.set_deferred("scroll_vertical",old_scroll)
            if was_visible:_reveal.call_deferred(n)
            break

func _everywhere():
    app.args.erase("corner")
    app.redraw()

func choose(target:String):
    filter=target if target in filters else "All"
    for category in chips:
        var active: bool = category == filter
        U.style_button(chips[category],U.PINE if active else U.FOG,U.WHITE if active else U.PINE,U.R_SMALL,U.GAP)
        chips[category].tooltip_text="Search "+category.to_lower()
    _find(query.text)
    query.grab_focus()

func _find(value:String):
    if app.mode!="quick_find":return
    app.args.query=value
    app.args.filter=filter
    results=index.find(value,filter,corner)
    U.clear(list)
    buttons.clear()
    scroll.scroll_vertical=0
    if filter=="Windows" and results:
        var running:=0
        for hit:Dictionary in results:
            if hit.has("token"):running+=1
        count.text="%d running  ·  %d recent"%[running,results.size()-running]
    else:
        count.text="%d match%s"%[results.size(),"" if results.size()==1 else "es"]
    selected=-1
    if not results:
        var placeholder:=U.center(list)
        placeholder.custom_minimum_size.y=320.
        var help:=U.col(placeholder,U.SM,BoxContainer.ALIGNMENT_CENTER)
        U.texture(help,U.Art.icon("puffin"),95).size_flags_horizontal=U.MID
        U.txt(help,"Nothing here yet",U.HEADING,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        U.txt(help,"Try another corner or search all corners." if corner else "Try a shorter name or switch to All.",U.SMALL,U.SOFT,U.REGULAR)
        U.button(help,"Search all corners" if corner else "Clear search",_everywhere if corner else _clear,U.MINT,U.PINE,"find",U.TOOL)
        visit.visible=false
        if app.feeds.nested:rename.visible=false
        action.disabled=true
        action.text="Open"
        return
    _append()
    _select(0,false)

func _clear():
    query.text=""
    choose("All")

func _symbol(r:Dictionary)->Texture2D:
    if r.type in ["file","thing"]:
        var obj:Dictionary=db.objects.get(r.id,{})
        if obj:return U.Art.item(db,obj)
    var symbol:String=r.get("symbol","find")
    return U.Art.icon(symbol) if symbol in U.Art.IDS else ui.badge(symbol)

func _append(more:Button=null):
    if more and is_instance_valid(more):
        list.remove_child(more)
        more.queue_free()
    var until:=mini(results.size(),buttons.size()+CHUNK)
    for n in range(buttons.size(),until):
        var r:Dictionary=results[n]
        var btn:=U.button(list,"",_open.bind(n),U.WHITE,U.INK,"",U.ROW_MD,0,U.R_CONTROL)
        U.stretch(btn)
        btn.name="Hit"+str(n)
        btn.tooltip_text=r.title+"\n"+r.detail
        var row:=U.row(btn)
        U.fill(row,U.SNUG)
        U.texture(row,_symbol(r),U.BADGE)
        var labels:=U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(labels)
        U.trim(U.txt(labels,r.title,U.BODY,U.INK,U.HEAVY))
        U.trim(U.txt(labels,r.detail,U.SMALL,U.SOFT,U.REGULAR))
        var badge:Variant=U.SEA if r.type in ["tab","star"] else U.FOG
        if r.type=="corner" or r.tag in ["Open","Working","Starting"]:badge=U.MINT
        if r.tag in ["Detached","Minimized","New reply","Needs input"]:badge=U.SUN
        if r.type=="chat" and r.tag=="Pip chat":badge=U.SEA
        btn.accessibility_name=r.action+" "+r.title+" · "+r.detail+" · "+r.tag
        if r.type=="file" and db.objects.get(r.id,{}).get("kind")=="code_pin":badge=&"quick_find.append_paint"
        U.badge(row,r.tag.left(25),badge,U.INK,U.CAPTION)
        if r.type=="window":
            U.round_btn(row,"edit","Name "+r.title,_name_result.bind(n),U.TOOL,U.FOG,U.PINE).name="NameHit"+str(n)
        var travel_label:String=app.modules.travel.label(r.get("visit",""))
        if travel_label:
            U.round_btn(row,"location",travel_label+" · "+r.title,_go.bind(n),U.TOOL,U.MINT,U.PINE)
        else:
            var next:=U.glyph(row,"right",U.ICON,U.SOFT)
            U.min_width(next, U.TOOL)
        U.gap(row,U.XXS)
        buttons.append(btn)
    if until<results.size():
        var next:=U.button(list,"More results",Callable(),U.FOG,U.INK,"down", U.TOOL)
        next.name="More"
        next.pressed.connect(_append.bind(next))

func _select(n:int,reveal:=true):
    if not results:return
    n=clampi(n,0,results.size()-1)
    while n>=buttons.size():_append(list.get_node_or_null("More"))
    if selected>=0 and selected<buttons.size():buttons[selected].add_theme_stylebox_override("normal",U.plate(U.WHITE,U.R_CONTROL))
    selected=n
    buttons[n].add_theme_stylebox_override("normal",U.plate(U.MINT,U.R_CONTROL,0,0,0,U.TEAL,U.FOCUS))
    action.text=results[n].action+"    ↵"
    action.disabled=false
    if app.feeds.nested:rename.visible=results[n].type=="window"
    var travel_label:String=app.modules.travel.label(results[n].get("visit",""))
    visit.visible=not travel_label.is_empty()
    visit.text=travel_label
    visit.tooltip_text=travel_label+"    Ctrl + Enter"
    if reveal:
        query.grab_focus()
        _reveal.call_deferred(n)

func _reveal(n:int):
    if app.mode=="quick_find" and n==selected and n<buttons.size():
        scroll.ensure_control_visible(buttons[n])

func _go(n:int):
    _select(n,false)
    follow(true)

func _open(n:int):
    _select(n,false)
    follow(false)

func shortcut(e:InputEventKey)->bool:
    match e.keycode:
        KEY_UP,KEY_DOWN,KEY_PAGEDOWN,KEY_PAGEUP:
            var step:=6 if e.keycode in [KEY_PAGEDOWN,KEY_PAGEUP] else 1
            _select(selected+(-step if e.keycode in [KEY_UP,KEY_PAGEUP] else step))
        KEY_TAB:
            if not e.echo:choose(filters[posmod(filters.find(filter)+(-1 if e.shift_pressed else 1),filters.size())])
        KEY_ENTER,KEY_KP_ENTER:
            if not e.echo:follow(e.ctrl_pressed)
        KEY_ESCAPE:
            if not e.echo:app.back()
        _:
            return false
    return true


func _name_result(n:=-1):
    if n>=0:_select(n,false)
    if selected<0 or selected>=results.size() or results[selected].type!="window":return
    var item:Dictionary=results[selected]
    app.open("window_name",{"owner":item.owner,"kind":item.kind,"instance":item.instance})

func window_name(params:Dictionary):
    var space=app.monitors.workspace
    var name_text:=Index.Apps.name_of(params)
    var root=ui.window("Name this window",626,350,name_text+"   ·   "+space.title(params.owner))
    alias_box=U.input(root,"e.g. Release checks",space.sessions.nickname(params),U.HERO)
    alias_box.name="WindowLabel"
    alias_box.max_length=36
    alias_box.text_submitted.connect(func(_text):_save_name())
    U.wrap(U.txt(root,"Use this name in the dock and Quick find. It stays with "+name_text+" on this computer when you reopen it. Clear the name to use the app title again.",U.SMALL,U.SOFT,U.REGULAR))
    U.gap(root)
    var row=U.row(root,U.GAP,BoxContainer.ALIGNMENT_END)
    U.button(row,"Cancel",app.back,U.FOG,U.INK,"",U.LARGE)
    U.button(row,"Save name",_save_name,U.PINE,U.WHITE,"check",U.LARGE).name="SaveWindowName"
    alias_box.grab_focus()
    alias_box.select_all()

func _save_name():
    if app.mode!="window_name":return
    var space=app.monitors.workspace
    if not space.sessions.name_app(app.args,alias_box.text):
        app.toast(db.warning if db.warning else "Couldn’t save the window name.","help")
        return
    space.refresh_dock()
    app.back()

func _no_more():
    index.rebuild(app)
    _find(query.text)
    app.toast("That result changed. Please choose again.","find")

func follow(go:bool):
    if app.mode!="quick_find" or selected<0 or selected>=results.size():return
    var r:Dictionary=results[selected]
    var key:String=r.get("key",db.active)
    if not db.projects.has(key):_no_more();return
    var corners = app.work_corners()
    if go:
        var id:String=r.get("visit","")
        if not id:return
        if not db.objects.has(id) or db.stored(id):_no_more();return
        if not app.modules.travel.label(id):return
        var project:String=db.objects[id].get("project","")
        if corners and app.feeds.nested and db.objects[id].kind=="computer" and db.projects.has(project):
            corners.visit(project,id)
        else:app.modules.pockets.visit(id)
        return
    match r.type:
        "window":
            var space=app.monitors.workspace
            if r.has("token"):
                var live:Dictionary=space.find_window(r.token)
                if not live or live.computer!=r.owner:_no_more();return
                space.attach(r.token)
            else:
                if r.owner and space.sessions.corner(r.owner)!=key:_no_more();return
                space.launch(r.kind,r.owner,false,-1,{"instance":r.instance})
        "launcher":app.monitors.workspace.launch(r.kind,r.owner)
        "personal":app.open("linux_apps",{"owner":""})
        "chat":
            if not db.projects[key].get("chats",{}).has(r.chat):_no_more();return
            if r.tag=="Needs input": app.modules.prompt.monitor.view_chat(key,r.chat)
            else: app.open_project(key,"codex",{"chat":r.chat})
        "corner":
            if corners: corners.resume(key)
        "card":
            if not Index.Boards.find(Index.Boards.read(db,key),r.card):_no_more();return
            app.open_project(key,"board",{"card":r.card})
            if app.mode=="board" and app.modules.board.selected!=r.card:
                app.modules.board._reveal(r.card)
        "folder":app.open_project(key,"drawer")
        "code":app.open_project(key,"editor",{"relative":r.relative})
        "tab":
            var browser=app.modules.browser
            if r.target.has("id"):
                var active=browser.state if browser.current_workspace==key else browser._other_sessions().get(key,{})
                var found:=false
                for t in active.get("tabs",[]):
                    if int(t.id)==r.target.id:found=true;break
                if not found:_no_more();return
            var last:Dictionary=corners.last_view(key) if corners else db.projects[key].get("resume",{})
            var opts={"find_tab":r.target}
            if last.get("page","")=="browser":
                opts.companion=last.get("companion",false)
            app.open_project(key,"browser",opts)
        "star":
            if app.modules.browser.saved_index(r.url)<0:_no_more();return
            app.open_project(key,"browser",{"url":r.url})
        "archive":
            if not db.archive.has(r.id):_no_more();return
            app.open("archive",{"ids":[r.id]},false)
        "thing","file":
            if not db.objects.has(r.id):_no_more();return
            if r.type=="thing":
                if app.feeds.nested and db.objects[r.id].kind=="computer":app.open("computer",{"id":r.id},false)
                else:app.open("item",{"id":r.id},false)
            else:
                app.close_all()
                app.modules.keypad.actions.run(key,{"action":"item","target":r.id})
        "app":
            var options:={"address":true} if r.page=="browser" else {}
            if r.has("native"):options.native=r.native
            app.open(r.page,options,false)

