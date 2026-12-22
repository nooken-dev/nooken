extends Node
## One local palette for the whole game. Selecting a search result can open
## a tool. It cannot send a message, export a file or operate an appliance.
const U=preload("res://ui/paint.gd")
const Index=preload("res://runtime/find_index.gd")
const FROM=["","browser","editor","t3","phone","search","projects","computer","codex","chats","codex_tasks","board","drawer","bag","islands","tuner"]
const CHUNK:=18
const ROWS:=7
var app
var ui
var db
var index:=Index.new()
var usage := preload("res://runtime/launcher_usage.gd").new()
var query:LineEdit
var list:VBoxContainer
var scroll:ScrollContainer
var count:Label
var action:Button
var rename:Button
var new_window:Button
var alias_box:LineEdit
var visit:Button
var picker:OptionButton
var results:=[]
var buttons:Array[Button]=[]
var selected:=0
var filter:="All"
var filters:=Index.FILTERS
var corner:=""
var launch_desk:=""
var _activity:=[]
var _until_refresh:=0.
var _covered_windows: Array[Window] = []

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    usage.setup(db)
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
        buttons.clear()
        if after!="quick_find":
            for window in _covered_windows:
                if not is_instance_valid(window) or window.is_queued_for_deletion(): continue
                var unfocusable := window.unfocusable
                window.unfocusable = true
                window.show()
                window.unfocusable = unfocusable
            _covered_windows.clear()

func cover_window(window: Window) -> void:
    _covered_windows.append(window)
    window.hide()

func present(params:Dictionary):
    # Embedded floating players draw above the game canvases and get input
    # first. Keep their sessions alive while the Launcher takes the screen.
    for window in app.get_viewport().get_embedded_subwindows():
        if window.always_on_top: cover_window(window)
    corner=params.get("corner","")
    var has_corners: bool = app.work_corners() != null
    launch_desk = params.get("owner", "")
    if not app.feeds.nested or not app.monitors.workspace.sessions.available(launch_desk): launch_desk = ""
    if not has_corners or not db.projects.has(corner):corner=""
    if app.feeds.nested:app.modules.app_library.refresh()
    var choices: Array = Index.WORK_FILTERS if app.feeds.nested else Index.FILTERS
    filters=choices.filter(func(k):return (has_corners or k!="Corners") and (not corner or k not in ["Tools","Island"]))
    ui.dim()
    U.bind_color(ui.shade,^"color",&"desktop.launcher_shade")
    var center := U.center(ui.overlay)
    center.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.fill(center,U.XL)
    var shell:=U.sheet(center,U.PAPER,U.R_DIALOG,U.XL,U.XL)
    shell.name="Launcher"
    U.bind_color(shell.get_theme_stylebox("panel"),^"border_color",U.PINE,"border")
    var box:=U.col(shell,U.MD)
    var top:=U.row(box,U.GAP)
    U.texture(top,ui.badge("launcher"),U.ICON_FEATURE)
    U.stretch(U.trim(U.txt(top,"Launcher",U.HEADING,U.INK,U.HEAVY)))
    if corner:
        U.round_btn(top,"close","Search all corners · "+db.projects[corner].name,_everywhere,U.COMPACT,U.MINT,U.PINE).name="EveryCorner"
    if app.feeds.nested:
        var keys = app.monitors.workspace.keys
        U.badge_button(top,"all_apps","All apps    "+keys.hint("app_library","Super + Alt + Space"),_all_apps,U.COMPACT).name="LaunchGrid"
        U.round_btn(top,"keyboard","Keyboard shortcuts    "+keys.prefix_hint("keys","K","/"),_keys,U.COMPACT,U.FOG,U.PINE)
    U.round_btn(top,"close","Dismiss    Esc",app.back,U.COMPACT).name="DismissPalette"
    var search := U.row(box,U.SM)
    query=U.input(search,"Search apps, windows, chats and files" if app.feeds.nested else "Search apps, tabs, chats and files",params.get("query",""),U.LARGE)
    query.name="LauncherQuery"
    query.accessibility_name="Search"
    query.max_length=200
    U.bind_appearance(query,^"theme_override_styles/focus",U.focus_ring.bind(U.R_SMALL,U.PINE,U.SELECT,true))
    picker=U.dropdown(search,"Filter launcher results")
    picker.name="LauncherFilter"
    U.min_width(picker,U.TILE_MD)
    U.min_height(picker,U.LARGE)
    for k in filters:
        var label:String=db.location_of(db.area).capitalize() if k=="Island" else k
        picker.add_item("Apps & tools" if k=="Tools" else label)
    picker.item_selected.connect(func(i: int): choose(filters[i]))
    scroll=U.scroll(box)
    list=U.col(scroll,U.SNUG)
    U.stretch(list)
    var foot:=U.row(box,U.SM)
    count=U.trim(U.txt(foot,"",U.CAPTION,U.SOFT,U.REGULAR))
    U.stretch(count)
    if app.feeds.nested:
        rename=U.round_btn(foot,"edit","Name this window",_name_result,U.COMPACT,U.FOG,U.PINE)
        rename.name="NameWindow"
        new_window=U.round_btn(foot,"plus","Open another window    Shift + Enter",follow.bind(false,true),U.COMPACT,U.FOG,U.PINE)
        new_window.name="OpenNewWindow"
    visit=U.button(foot,"Visit",follow.bind(true),U.MINT,U.PINE,"location",U.COMPACT)
    visit.name="GoThere"
    visit.tooltip_text="Walk over to this object    Ctrl + Enter"
    action=U.button(foot,"Open",follow.bind(false),U.PINE,U.WHITE,"right",U.COMPACT)
    action.name="OpenResult"
    action.tooltip_text="Open the highlighted match    Enter"
    var fit := func():
        shell.custom_minimum_size.x = minf(center.size.x,U.px(U.BOOK_WIDTH))
        var chrome := (top.get_combined_minimum_size().y + search.get_combined_minimum_size().y
            + foot.get_combined_minimum_size().y + 3. * U.px(U.MD) + 2. * U.px(U.XL))
        var row_height := U.control_size(U.ROW_SM)
        var rows := ROWS * row_height + (ROWS - 1) * U.px(U.SNUG)
        scroll.custom_minimum_size.y = clampf(center.size.y - chrome,row_height,rows)
    center.resized.connect(fit)
    U.watch_palette(shell,fit)
    fit.call()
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

func _all_apps():
    app.open("app_library",{"owner":launch_desk})

func _keys():
    app.back()
    app.monitors.workspace.palette.open()

func follow_focus():
    var on: bool = not app.work_focus.active
    app.back()
    app.monitors.workspace.set_focus(on)

func choose(target:String):
    filter=target if target in filters else "All"
    picker.select(filters.find(filter))
    _find(query.text)
    query.grab_focus()

func _find(value:String):
    if app.mode!="quick_find":return
    app.args.query=value
    app.args.filter=filter
    results=index.find(value,filter,corner,usage.scores())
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
        U.txt(list,"No matches. Try a shorter name or another filter.",U.SMALL,U.SOFT,U.REGULAR)
        visit.visible=false
        if app.feeds.nested:
            rename.visible=false
            new_window.visible=false
        action.disabled=true
        action.text="Open"
        return
    _append()
    _select(0,false)

func _symbol(r:Dictionary)->Texture2D:
    if r.type in ["file","thing"]:
        var obj:Dictionary=db.objects.get(r.id,{})
        if obj:return U.Art.item(db,obj)
    var symbol:String=r.get("symbol","find")
    if r.has("kind"): return app.monitors.controls._icon(symbol)
    return U.Art.icon(symbol) if symbol in U.Art.IDS else ui.badge(symbol)

func _append(more:Button=null):
    if more and is_instance_valid(more):
        list.remove_child(more)
        more.queue_free()
    var until:=mini(results.size(),buttons.size()+CHUNK)
    var space = app.monitors.workspace if app.feeds.nested else null
    var keys: Dictionary = space.app_keys.assignments() if space else {}
    for n in range(buttons.size(),until):
        var r:Dictionary=results[n]
        # Size the hit area from the padded contents, including larger theme fonts.
        var hit := U.pad(list,0,0)
        var btn:=U.button(hit,"",_open.bind(n),U.CLEAR,U.INK,"",U.ROW_SM,0,U.R_CONTROL)
        U.stretch(btn,true)
        btn.name="Hit"+str(n)
        btn.tooltip_text=r.title+"\n"+r.detail
        var row:=U.row(U.pad(hit,U.MD,U.SM),U.MD)
        row.name="Contents"
        if r.type=="command":
            U.glyph(row,r.symbol,U.ICON_LG,U.PINE)
        else:
            U.texture(row,_symbol(r),U.ICON_LG)
        var labels:=U.col(row,U.XXS)
        U.stretch(labels)
        labels.size_flags_vertical=U.MID
        U.trim(U.txt(labels,r.title,U.SMALL,U.INK,U.HEAVY))
        U.trim(U.txt(labels,r.detail,U.CAPTION,U.SOFT,U.REGULAR))
        var badge:Variant=U.SEA if r.type in ["tab","star"] else &"desktop.launcher_tag"
        if r.type=="corner" or r.tag in ["Open","Working","Starting"]:badge=U.MINT
        if r.tag in ["Detached","Minimized","New reply","Needs input"]:badge=U.SUN
        if r.type=="chat" and r.tag=="Pip chat":badge=U.SEA
        btn.accessibility_name=r.action+" "+r.title+" · "+r.detail+" · "+r.tag
        if r.type=="file" and db.objects.get(r.id,{}).get("kind")=="code_pin":badge=&"quick_find.append_paint"
        U.badge(row,r.tag.left(25),badge,U.INK,U.CAPTION)
        if _shortcut_app(r):
            space.app_keys.bind_button(row,btn,r.kind,keys.get(r.kind,""))
        if r.type=="window":
            U.round_btn(row,"edit","Name "+r.title,_name_result.bind(n),U.COMPACT,U.FOG,U.PINE).name="NameHit"+str(n)
        var travel_label: String = app.modules.travel.label(r.get("visit",""))
        if travel_label:
            U.round_btn(row,"location",travel_label+" · "+r.title,_go.bind(n),U.COMPACT,U.MINT,U.PINE)
        buttons.append(btn)
    if until<results.size():
        var next:=U.button(list,"More results",Callable(),U.FOG,U.INK,"down", U.TOOL)
        next.name="More"
        next.pressed.connect(_append.bind(next))

func _select(n:int,reveal:=true):
    if not results:return
    n=clampi(n,0,results.size()-1)
    while n>=buttons.size():_append(list.get_node_or_null("More"))
    if n!=selected:
        if selected>=0:U.style_button(buttons[selected],U.CLEAR,U.INK,U.R_CONTROL)
        selected=n
        U.style_button(buttons[n],U.MINT,U.INK,U.R_CONTROL,0,U.PINE,true,U.FOCUS)
    action.text=results[n].action+"    ↵"
    action.disabled=false
    if app.feeds.nested:
        rename.visible=results[n].type=="window"
        new_window.visible=results[n].type=="window" and _can_open_new(results[n])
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

func _open(n:int):
    _select(n,false)
    follow(false)

func _go(n:int):
    _select(n,false)
    follow(true)

func shortcut(e:InputEventKey)->bool:
    if e.meta_pressed or e.alt_pressed:return false
    if query.has_focus() and selected>=0 and _shortcut_app(results[selected]) and app.monitors.workspace.app_keys.context_event(e):
        app.monitors.workspace.app_keys.edit(results[selected].kind)
        return true
    match e.keycode:
        KEY_UP,KEY_DOWN,KEY_PAGEDOWN,KEY_PAGEUP:
            var step:=6 if e.keycode in [KEY_PAGEDOWN,KEY_PAGEUP] else 1
            _select(selected+(-step if e.keycode in [KEY_UP,KEY_PAGEUP] else step))
        KEY_TAB:
            if not e.echo:choose(filters[posmod(filters.find(filter)+(-1 if e.shift_pressed else 1),filters.size())])
        KEY_ENTER,KEY_KP_ENTER:
            if not e.echo:follow(e.ctrl_pressed,e.shift_pressed)
        KEY_ESCAPE:
            if not e.echo:app.back()
        _:
            return false
    return true


func _shortcut_app(item: Dictionary) -> bool:
    return app.feeds.nested and item.type in ["launcher","window"] and Index.Apps.available(item.kind)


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
    U.wrap(U.txt(root,"Use this name in the dock and Launcher. It stays with "+name_text+" on this computer when you reopen it. Clear the name to use the app title again.",U.SMALL,U.SOFT,U.REGULAR))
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

func _can_open_new(item: Dictionary) -> bool:
    return (item.type=="window" or (item.type=="launcher" and item.kind not in Index.Apps.GAME_VIEWS)) \
        and Index.Apps.available(item.kind)


func follow(go:bool,fresh:=false):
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
    if fresh and r.type!="launcher":
        if _can_open_new(r): app.monitors.workspace.launch(r.kind,r.owner,true,-1,{"external":true})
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
        "launcher":app.monitors.workspace.launch(r.kind,r.owner,_can_open_new(r))
        "command":
            var space = app.monitors.workspace
            match r.command:
                "grid": _all_apps()
                "keys": _keys()
                "files": space.keys.open_files(launch_desk)
                "focus": follow_focus()
                _:
                    space.set_layout(r.command)
                    app.back()
        "personal":
            if corners: app.open("linux_apps",{"owner":""})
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
                var workspace: String = key if corners else app.desktop_workspace()
                var active=browser.state if browser.current_workspace==workspace else browser._other_sessions().get(workspace,{})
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
            if app.mode==r.page: usage.use(r.usage_key)

