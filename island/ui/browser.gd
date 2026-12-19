extends Node
## The webpage itself is a child WebView2, including native text selection,
## keyboard focus, forms, media controls, devtools, site storage and downloads.
## There is no JavaScript bridge between a site and the rest of the island.
const U=preload("res://ui/paint.gd")
const PAPER=&"browser.chrome_background"
const LEDGE=&"browser.chrome_ledge"
const TOP=&"browser.chrome_bar"
var app
var ui
var db
var data:Dictionary
# Session URLs are always organized per project. Signed-in site data and
# activity either share the original profile or belong to a single corner.
var activity:Dictionary
var known_profiles:Dictionary={"":true}
var state:Dictionary={"events":[],"tabs":[],"visible":false,"workspace":"","current":0,"pip":null}
var host:int
var sheet:Control
var dock:Control
var rail:PanelContainer
var tabs:HBoxContainer
var strip:ScrollContainer
var address:LineEdit
var start_button:Button
var favorites_button:Button
var downloads_button:Button
var tray_button:Button
var star:Button
var go_back:Button
var go_next:Button
var lock:Button
var refresh_btn:Button
var zoom:Button
var pop:Button
var agent:Button
var menu:Button
var start:Control
var search:LineEdit
var landing=preload("res://ui/browser_home.gd").new()
var tabs_ui:=[]
var site_info=preload("res://ui/browser_site.gd").new()
var tray=preload("res://ui/web_tray.gd").new()
var downloads=preload("res://ui/downloads.gd").new()
var bookmarks=preload("res://ui/bookmarks.gd").new()
var compare=preload("res://ui/browser_compare.gd").new()
var tab_tools=preload("res://ui/browser_tabs.gd").new()
var focused:=false
var empty:=true
var side:=""
var hint:Label
var scale_mode:=false
var every:=0.
var last_bounds:=Rect2i()
var last_ui:=""
var current_workspace:=""
var started:={}
var pip:Window
var history_time:=0.
var url_seen:=""
var _needs_save:=false
var _switching:=false
var _brand:Button
var hints=preload("res://ui/browser_hints.gd").new()
var favorite_url:=""
var edit_favorite:LineEdit
var _ready_to_poll:=false
var find_bar:PanelContainer
var find_text:LineEdit
var find_match:Label
var match_case:Button
var with_case:=false
var pending_find:=-1.
var browser_full:=false
var was_mode:=Window.MODE_WINDOWED
var page_full:=false
var split_ratio:=.49
var pane_width:=0.
var pane_pixels:=0
var paired:=false
var split_pane:Control
var sash:Panel
var split_btn:Button
var dragging:=false
var top:Panel
var bar:HBoxContainer

func setup(controller):
    app=controller;ui=app.ui;db=app.db
    data=db.profiles
    add_child(hints)
    hints.setup(self)
    tab_tools.setup(self)
    compare.setup(self)
    bookmarks.setup(self)
    downloads.setup(self)
    tray.setup(self)
    site_info.setup(self)
    landing.setup(self)
    data.merge({"provider":"DuckDuckGo","suggestions":true,"stars":[],"visits":[],"deliveries":[],"sessions":{},"closed":[],"history_on":true})
    host=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE) if OS.get_name()=="Windows" else 0
    command("provider",data.provider)
    if not data.has("zooms"):data.zooms={}
    activity=data
    command("zooms",JSON.stringify(data.zooms))
    app.pages.browser=show_browser
    app.screen_change.connect(_change)
    app.tick.connect(_tick)
    app.service.agent_changed.connect(_task_status)

func profile_for(corner:String)->String:
    return corner if db.projects.get(corner,{}).get("separate_sites",false)==true else ""

func profile_activity(profile:String)->Dictionary:
    if not profile:return data
    if not data.has("corners"):data.corners={}
    if not data.corners.has(profile):
        data.corners[profile]={"visits":[],"deliveries":[],"closed":[],"history_on":data.history_on,"zooms":{}}
    return data.corners[profile]

func can_change_profile(corner:String)->bool:
    if not corner:return true
    if state.get("pip") and state.pip.workspace==corner:return false
    if state.get("downloads",[]).any(func(item):return item.workspace==corner):return false
    if state.get("clearing",false) or state.get("printing",0)>0:return false
    if current_workspace==corner and state.tabs:return false
    return data.sessions.get(corner,{}).get("urls",[]).is_empty()

func _change(previous:String,next:String):
    if previous!="browser":return
    compare.forget()
    hints.close()
    dragging=false
    if app.modules.has("editor"):app.modules.editor.leave_split()
    paired=false
    if browser_full:_fullscreen(false,true)
    if is_instance_valid(find_bar) and find_bar.visible:_end_find()
    focused=false
    if state.visible:command("hide")
    _record()
    _save()
    side=""
    sheet=null;address=null;agent=null;search=null
    dock=null;start=null;rail=null;tabs=null

func active_tab()->Dictionary:
    if state.tabs.is_empty():return {}
    return state.tabs[int(state.current)]

func _record():
    if not current_workspace or _switching or not started.get(current_workspace,false):return
    _store_deck(current_workspace,state)

func _other_sessions(known:Dictionary={})->Dictionary:
    if not current_workspace:return {}
    var snapshot=known if known.has("others") else command("other_tabs")
    var others:Dictionary=snapshot.get("others",{})
    for key in others:
        if db.projects.has(key):_store_deck(key,others[key])
    return others

func _store_deck(workspace:String,deck:Dictionary):
    var docs:=[]
    var silent:=[]
    var titles:=[]
    var pins:=0
    var index:=0
    for i in deck.tabs.size():
        var tab:Dictionary=deck.tabs[i]
        if _http(tab.url):
            if i<=int(deck.current):index=docs.size()
            docs.append(tab.url)
            silent.append(tab.get("muted",false))
            titles.append(_tab_title(tab))
            if tab.get("pinned",false):pins+=1
    if state.get("pip") and state.pip.workspace==workspace and _http(state.pip.url):
        var slot=clampi(int(state.pip.index),0,pins) if state.pip.pinned else clampi(int(state.pip.index),pins,docs.size())
        docs.insert(slot,state.pip.url)
        silent.insert(slot,state.pip.get("muted",false))
        titles.insert(slot,_tab_title(state.pip))
        if state.pip.pinned:pins+=1
        if slot<=index and docs.size()>1:index+=1
    var session={"urls":docs,"titles":titles,"current":index,"pins":pins}
    if silent.has(true):session.muted=silent
    if data.sessions.get(workspace)!=session:
        data.sessions[workspace]=session
        _needs_save=true

func _save():
    if _needs_save:
        if db.persist("browser",data):_needs_save=false

func _http(url:String)->bool:
    return url.begins_with("https://") or url.begins_with("http://")

func shutdown():
    hints.shutdown()
    if _ready_to_poll:_other_sessions()
    _record()
    _save()
    if pip:
        command("pip_back")
        _close_float()
    db.native.web(host,"shutdown","",Rect2i())
    _ready_to_poll=false

func _tick(dt):
    if not _ready_to_poll:return
    every-=dt
    history_time-=dt
    if focused:
        hints.update()
        if is_instance_valid(sheet) and pane_pixels!=get_window().size.x:
            _layout()
    if focused and dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):dragging=false
    if focused and is_instance_valid(dock) and not empty:
        var area=U.pixel_rect(dock)
        if area!=last_bounds:command("resize")
    if focused and pending_find>=0.:
        pending_find-=dt
        if pending_find<0.:_run_find()
    if every>0.:return
    every=.065 if focused or pip else .47
    command("status")
    downloads.sync()
    if focused:sync()
    if history_time<0.:
        _record();_save()
        history_time=1.

func command(action:String,value:String="",window:Window=null,area:=Rect2i())->Dictionary:
    var bounds=last_bounds
    if focused and is_instance_valid(dock):bounds=U.pixel_rect(dock)
    if bounds.size.x<=1:bounds=Rect2i(0,105,get_window().size.x,get_window().size.y-105)
    last_bounds=bounds
    if area.size.x>0:bounds=area
    var handle=host
    if window:
        bounds=Rect2i(Vector2i.ZERO,window.size)
        handle=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE,window.get_window_id())
    var response:Dictionary=JSON.parse_string(db.native.web(handle,action,value,bounds))
    if response.has("error"):
        app.toast(response.error,"help")
        return response
    state=response
    app.sound.set_playback("browser",state.get("audible",false))
    for event in state.events:
        _event.call_deferred(event)
    return response

func _event(event:Dictionary):
    var action:String=event.cmd
    if action=="zoom_saved":
        var prefs=profile_activity(event.get("profile",""))
        if is_equal_approx(float(event.value),1.):prefs.zooms.erase(event.site)
        else:prefs.zooms[event.site]=event.value
        _needs_save=true
        return
    if action=="icon":
        tab_tools.accept(event)
        return
    if action=="error":
        app.toast(event.error,"help")
        return
    if action=="pip_closed":
        if not state.get("pip"):_close_float()
        _other_sessions()
        _record()
        return
    if action in ["opened","closed"]:
        _record()
        if focused:
            if is_instance_valid(find_bar) and find_bar.visible:_end_find()
            sync()
        return
    if action=="cleared":
        if event.ok:
            var records=profile_activity(event.get("profile",""))
            records.visits.clear()
            records.zooms.clear()
            records.closed.clear()
            records.deliveries.clear()
            _needs_save=true
            _save()
            app.toast("Cookies, site data and history cleared.","check")
        else:app.toast("Could not finish clearing browser data.","help")
        return
    if action=="site_state":
        site_info.accept(event)
        return
    if action=="download":
        downloads.receive(event)
        return
    if action=="pip_back":restore_popup();return
    if not focused:return
    # A deferred accelerator still belongs to the pane that received it.
    # Never apply a queued Close to whichever document is selected now.
    if event.has("source"):
        if event.get("workspace","")!=current_workspace:return
        if event.get("reference",false):
            if not state.get("reference") or event.source!=compare.target or event.source!=state.reference.id:return
        elif empty or not state.visible or event.source!=active_tab().get("id"):return
    if action=="photograph":
        app.modules.web_photo.take(int(event.get("source",-1)))
        return
    if action=="clip":
        if active_tab().get("url")==event.url:_on_clip(event)
        return
    if event.get("reference",false):
        compare.key(action)
        return
    if action=="new" and event.has("url"):
        navigate(event.url,true)
        return
    perform(action)

func _task_status(_key):
    if not focused or not is_instance_valid(agent):return
    var busy:bool=app.service.running_id!=0
    # Keep the right-hand controls in place while a turn starts or ends.
    agent.text="Codex"
    agent.tooltip_text=app.service.status_title(db.active)+"    ·    Ctrl + Shift + J"
    U.glyph_icon(agent,"agent",U.SUN if busy else U.WHITE)
    U.font_color(agent,U.SUN if busy else U.WHITE)

func show_browser(params:Dictionary):
    _switching=true
    focused=true
    paired=false
    split_ratio=clampf(float(db.project().get("split_ratio",.49)),.34,.64)
    empty=false
    last_ui=""
    side=""
    scale_mode=false
    _compose()
    _switching=false
    var profile=profile_for(db.active)
    if current_workspace!=db.active or profile!=state.get("profile",""):
        _record()
        _switching=true
        var status=command("workspace_local" if profile else "workspace",db.active)
        if status.has("error") or status.get("profile","")!=profile:
            # Never navigate a protected corner in the previous profile.
            _switching=false
            app.close_all()
            app.toast(status.get("error","The requested website profile could not be opened."),"help")
            return
        current_workspace=db.active
        activity=profile_activity(profile)
        if not known_profiles.has(profile):
            command("zooms",JSON.stringify(activity.zooms))
            known_profiles[profile]=true
        url_seen=""
        if not started.get(current_workspace,false):
            var old:Dictionary=data.sessions.get(current_workspace,{})
            var urls:Array=old.get("urls",[])
            if not state.tabs and urls:
                var restored=command("restore",JSON.stringify(old))
                started[current_workspace]=not restored.has("error")
            else:started[current_workspace]=true
        _switching=false
    _ready_to_poll=true
    _layout()
    if params.has("receive"):
        var sent:Dictionary=command("receive_tab",JSON.stringify(params.receive))
        if not sent.has("error"):
            _other_sessions(sent)
            _record()
            _save()
            app.toast("Moved tab to "+db.project().name,"work")
    var requested:Dictionary=params.get("find_tab",{})
    var tab_index:int=tab_tools.find_tab(requested) if requested else -1
    if params.get("url",""):
        navigate(params.url,true)
    elif params.get("start_page",false):new_home()
    elif state.tabs:
        var shown=command("tab",str(tab_index)) if tab_index>=0 else command("show")
        if shown.has("error"):new_home()
        else:
            sync()
            if not params.get("address",false):command("focus")
    else:new_home()
    if params.get("address",false):focus_address()
    if params.get("tray_file"):tray.prepare(params.tray_file)
    if params.get("panel"):panel(params.panel)
    if params.get("paired",false):toggle_split()
    # Returning from another app should not open the same link a second time.
    app.args={"paired":paired}
    if not paired and params.has("reference") and state.tabs.size()>1:compare.start(int(params.reference))
    app.modules.island_view.bind_work("browser",top.find_child("IslandViewButton",true,false))
    if params.get("companion",false):app.modules.studio.prompt.desk.open()

func _compose():
    sheet=U.layer(ui.overlay)
    sheet.mouse_filter=Control.MOUSE_FILTER_STOP
    var chrome=U.panel(sheet,PAPER,0)
    U.fill(chrome)
    top=U.panel(sheet,TOP,0)
    U.fill(top)
    top.anchor_bottom=0
    top.offset_bottom=50.
    var topline=U.row(top,U.SNUG)
    U.fill(topline,U.XS)
    U.gap(topline,U.XS)
    var home_btn=U.button(topline,"Island",app.close_all,U.GHOST,U.WHITE,"home",U.TOOL)
    home_btn.tooltip_text="Return to Puffin Bay · Ctrl + Shift + Q"
    var island_view=app.modules.island_view.control(topline)
    island_view.name="IslandViewButton"
    _brand=U.button(topline,db.project().name.left(18),app.open.bind("projects"),U.CLEAR,U.MINT,"work",U.TOOL,U.SM)
    _brand.tooltip_text="Switch work corners   ·   "+("Separate website sign-ins" if profile_for(db.active) else "Shared website sign-ins")
    if profile_for(db.active):
        U.glyph_icon(_brand,"lock",U.SUN)
        U.font_color(_brand,U.SUN)
    strip=U.scroll(topline,0,true)
    strip.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    strip.mouse_default_cursor_shape=Control.CURSOR_ARROW
    tabs=U.row(strip,U.XS)
    strip.gui_input.connect(_scroll_tabs)
    U.round_btn(topline,"plus","New tab    Ctrl + T",new_home,U.COMPACT,U.GHOST,U.WHITE)
    U.round_btn(topline,"down","Search tabs   Ctrl + Shift + A",panel.bind("tabs"),U.COMPACT,U.GHOST,U.WHITE)
    split_btn=U.round_btn(topline,"split","Open Workbench beside the browser",toggle_split,U.COMPACT,U.GHOST,U.WHITE)
    U.button(topline,"Code",app.open.bind("editor"),U.CLEAR,U.WHITE,"terminal", U.COMPACT).tooltip_text="Workbench    Ctrl + Shift + K"
    agent=U.button(topline,"Codex",app.modules.studio.prompt.desk.toggle,U.GHOST,U.WHITE,"agent", U.COMPACT)
    agent.tooltip_text="Show Codex beside the page    Ctrl + Shift + J"
    U.gap(topline,U.XS)
    bar=U.row(sheet,U.XS)
    U.fill(bar)
    bar.anchor_bottom=0
    bar.offset_top=50.;bar.offset_bottom=108.;bar.offset_left=12.;bar.offset_right=-12.
    go_back=U.round_btn(bar,"back","Back    Alt + Left",perform.bind("back"),U.TOOL,U.CLEAR)
    go_next=U.round_btn(bar,"forward","Forward    Alt + Right",perform.bind("forward"),U.TOOL,U.CLEAR)
    refresh_btn=U.round_btn(bar,"reload","Reload    Ctrl + R",perform.bind("reload"),U.TOOL,U.CLEAR)
    start_button=U.round_btn(bar,"home","Start page",new_home,U.TOOL,U.CLEAR)
    U.gap(bar,U.XXS)
    lock=U.round_btn(bar,"browser","Site information",panel.bind("site"),U.COMPACT,LEDGE)
    address=U.input(bar,"Search the web or type an address","",U.TOOL)
    U.type_size(address, U.BODY)
    address.select_all_on_focus=true
    hints.attach(address)
    address.text_submitted.connect(_typed)
    address.gui_input.connect(_address_event)
    zoom=U.button(bar,"100%",perform.bind("normal"),LEDGE,U.INK,"", U.COMPACT)
    zoom.tooltip_text="Reset zoom   Ctrl + 0"
    star=U.round_btn(bar,"pin","Save favorite    Ctrl + D",favorite,U.TOOL,U.CLEAR)
    pop=U.round_btn(bar,"pip","Picture in picture or float this tab    Ctrl + Shift + P",popout,U.ACTION,LEDGE,U.PINE)
    favorites_button=U.round_btn(bar,"bookmark","Favorites    Ctrl + Shift + O",panel.bind("favorites"),U.TOOL,U.CLEAR)
    downloads_button=U.round_btn(bar,"download","Downloads    Ctrl + J",panel.bind("downloads"),U.TOOL,U.CLEAR)
    downloads.attach(downloads_button)
    tray_button=U.round_btn(bar,"upload","File tray    Ctrl + Shift + U",panel.bind("tray"),U.TOOL,U.CLEAR)
    menu=U.round_btn(bar,"more","Browser menu",panel.bind("menu"),U.TOOL,U.CLEAR)
    bookmarks.attach(sheet)
    dock=U.layer(sheet)
    dock.mouse_filter=Control.MOUSE_FILTER_STOP
    dock.offset_top=108.
    rail=U.sheet(sheet,PAPER,0,U.XL,U.MD)
    U.fill(rail)
    rail.anchor_left=1.
    rail.offset_left=-389.
    rail.offset_top=106.
    rail.visible=false
    _create_find()
    split_pane=U.layer(sheet)
    split_pane.mouse_filter=Control.MOUSE_FILTER_STOP
    split_pane.visible=false
    split_pane.offset_top=108.
    compare.compose(split_pane)
    sash=U.panel(sheet,U.DARK,0)
    sash.mouse_filter=Control.MOUSE_FILTER_STOP
    sash.mouse_default_cursor_shape=Control.CURSOR_HSIZE
    sash.gui_input.connect(_drag)
    sash.visible=false
    sash.anchor_bottom=1.
    sash.offset_top=108.
    var handle=U.panel(sash,U.MINT,U.R_TRACK)
    U.anchor(handle,Control.PRESET_CENTER,Vector2(4.,57.))
    _task_status("")
    sheet.resized.connect(_resize_chrome)

func _resize_chrome():
    if focused and is_instance_valid(sheet):
        if compare.active() or paired:_layout()
        elif empty:_fit_home()

func _layout():
    top.visible=not browser_full
    bar.visible=not browser_full
    rail.visible=not side.is_empty() and not browser_full
    var chat=app.modules.studio.prompt.desk
    var docked:bool=chat.active("browser")
    var comparison:bool=compare.active() and not browser_full and not rail.visible and not find_bar.visible and not docked
    var gutter:float=chat.size+chat.BAR if docked else 0.
    pane_pixels=get_window().size.x
    pane_width=maxf(sheet.size.x-gutter,1.)
    var density:float=maxf(float(pane_pixels)/maxf(sheet.size.x,1.),.25)
    var simultaneous:bool=docked and paired and _fits_chat(chat)
    var split:bool=(paired or comparison) and not browser_full and not rail.visible and (not docked or simultaneous)
    var ratio:float=split_ratio
    if simultaneous:
        # Keep the saved split, clamping it only for this view so dragging
        # Codex and resizing the window never crushes the editor or page.
        var first_width:float=clampf(pane_width*ratio,maxf(395.,442./density)+6.,pane_width-maxf(477.,502./density)-6.)
        ratio=first_width/pane_width
    var inset:=ratio*gutter
    # Give each address box the same vertical space. On a narrow half
    # keep navigation, site info and the menu, and hide duplicate shortcuts.
    bar.anchor_right=split_ratio if comparison else 1.
    bar.offset_right=-14. if comparison else -12.
    var wide:bool=not comparison or sheet.size.x*split_ratio>814.
    start_button.visible=wide
    favorites_button.visible=wide
    downloads_button.visible=wide
    tray_button.visible=wide
    pop.visible=not comparison or sheet.size.x*split_ratio>626.
    dock.anchor_right=ratio if split else 1.
    dock.offset_right=-389. if rail.visible else (-6.-inset if split else -gutter)
    bookmarks.strip.visible=data.get("favorites_bar",false) and not browser_full and not comparison and not find_bar.visible
    dock.offset_top=0. if browser_full else (165. if find_bar.visible else (149. if bookmarks.strip.visible else 108.))
    rail.offset_top=dock.offset_top
    split_pane.anchor_left=ratio
    split_pane.offset_left=6.-inset
    split_pane.offset_right=-gutter
    split_pane.offset_top=50. if comparison else dock.offset_top
    sash.anchor_left=ratio
    sash.anchor_right=ratio
    sash.offset_left=-6.-inset
    sash.offset_right=6.-inset
    sash.offset_top=split_pane.offset_top
    sash.visible=split
    split_pane.visible=split
    app.modules.island_view.layout()
    if docked:app.modules.studio.prompt.desk.layout()
    elif state.visible:command("resize")
    if split and paired:
        if not app.modules.editor.join_split(split_pane):
            paired=false
            _layout()
            return
    elif app.modules.has("editor"):app.modules.editor.leave_split()
    if compare.active():compare.sync()
    split_btn.add_theme_stylebox_override("normal",U.plate(U.TEAL if paired else U.GHOST,U.R_CARD))
    split_btn.tooltip_text="Hide the side editor" if paired else "Open Workbench beside the browser"
    if docked and not simultaneous:split_btn.tooltip_text="Show Workbench in place of Codex"
    if empty:_fit_home()

func _fits_chat(chat)->bool:
    var free:float=sheet.size.x-chat.size-chat.BAR
    return free>=906. and free*get_window().size.x/maxf(sheet.size.x,1.)>=970.

func _drag(event:InputEvent):
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        dragging=event.pressed
        if not dragging:db.persist("projects",db.projects)
        elif event.double_click:
            _move_split(.49)
            dragging=false
            db.persist("projects",db.projects)
    if event is InputEventMouseMotion and dragging:
        _move_split(sheet.get_local_mouse_position().x/maxf(pane_width,1.))

func _move_split(ratio:float):
    split_ratio=clampf(ratio,.34,.64)
    db.project().split_ratio=split_ratio
    _layout()

func toggle_split():
    if not focused or not app.modules.has("editor"):return
    var chat=app.modules.studio.prompt.desk
    if chat.active("browser") and not _fits_chat(chat):
        chat.close()
        if paired:return
    if side:panel("")
    if compare.active():compare.forget()
    paired=not paired
    _layout()
    app.args={"paired":paired}
    if chat.active("browser"):app.args.companion=true
    app.modules.studio.remember("browser",app.args)
    if not paired and not empty:command("focus")

func _fit_home():
    landing.fit()

func _scroll_tabs(event:InputEvent):
    if event is InputEventMouseButton and event.pressed:
        if event.button_index==MOUSE_BUTTON_WHEEL_UP:strip.scroll_horizontal-=130
        elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN:strip.scroll_horizontal+=130

func _address_event(event):
    if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and not address.has_focus():
        address.select_all.call_deferred()

func _typed(value:String):
    navigate(value,false)

func focus_address():
    if browser_full:_fullscreen(false,true)
    if state.visible:command("address")
    address.grab_focus()
    address.select_all()

func new_home():
    hints.close()
    if browser_full:_fullscreen(false,true)
    _end_find()
    if state.visible:command("hide")
    empty=true
    side=""
    _layout()
    if not is_instance_valid(start):
        start=U.layer(dock)
    start.show()
    landing.draw(start)
    address.text=""
    last_ui=""
    sync()
    # Let an explicit address or panel request in this same frame take priority.
    search.grab_focus()

func navigate(value:String,new_tab:=false):
    hints.close()
    var text=value.strip_edges()
    if text.is_empty():
        focus_address()
        return
    _end_find()
    var fresh:bool=new_tab or empty or not state.tabs
    var result=command("new" if fresh else "go",text)
    if result.has("error"):return
    if not state.visible:command("show")
    empty=false
    if is_instance_valid(start):start.hide()
    if side and side not in ["history","favorites","tray"]:panel("")
    address.release_focus()
    sync()
    command("focus")

func _tab_title(tab:Dictionary)->String:
    return tab.title.strip_edges().left(164) if tab.title and tab.title!="Opening…" else tab.url.get_slice("/",2).left(128)
func _tab_width(count:int)->float:
    return clampf((maxf(500.,strip.size.x)-count*4.)/maxf(1.,count),157.,254.)

func _make_tabs():
    U.clear(tabs)
    tabs_ui.clear()
    var count=state.tabs.size()+int(empty)
    for i in count:
        var home:bool=i>=state.tabs.size()
        var current:bool=home or (int(state.current)==i and not empty)
        var beside:bool=not home and compare.target==int(state.tabs[i].id)
        var bg=PAPER if current else (U.MINT if beside else &"browser.tab_idle")
        var color=U.INK if current or beside else U.WHITE
        var title="New tab" if home else _tab_title(state.tabs[i])
        var pinned:bool=not home and state.tabs[i].get("pinned",false)
        var chip=U.button(tabs,"",_tab.bind(i),bg,color,"",U.TOOL,0)
        chip.custom_minimum_size.x=46. if pinned else _tab_width(count)
        chip.tooltip_text=title if home else title+"\n"+state.tabs[i].url.left(136)
        var row=U.row(chip,U.SNUG)
        U.fill(row,U.XS)
        if pinned:row.alignment=BoxContainer.ALIGNMENT_CENTER
        else:U.gap(row,U.XS)
        var icon=U.texture(row,null,U.ICON_MD)
        tab_tools.paint_icon(icon,{} if home else state.tabs[i],current)
        var label=U.trim(U.txt(row,title,U.SMALL,color))
        label.visible=not pinned
        var audio=null
        if not home:
            audio=U.round_btn(row,"volume","Mute tab",toggle_sound.bind(int(state.tabs[i].id)),U.MINI,U.CLEAR,color)
            audio.visible=false
            audio.gui_input.connect(tab_tools.child_event.bind(i))
        if not pinned:
            var closer=U.round_btn(row,"close","Close tab   Ctrl + W",close_tab.bind(i),U.MINI,U.CLEAR,color)
            closer.gui_input.connect(tab_tools.child_event.bind(i))
        chip.gui_input.connect(tab_tools.event.bind(i))
        if current:_reveal_tab.call_deferred(chip.get_instance_id())
        tabs_ui.append({"button":chip,"icon":icon,"label":label,"audio":audio,"muted":null,"loading":false if home else state.tabs[i].loading})

func _reveal_tab(uid:int):
    if not is_instance_id_valid(uid):return
    var chip=instance_from_id(uid)
    if is_instance_valid(chip) and focused and is_instance_valid(strip) and strip.is_ancestor_of(chip):strip.ensure_control_visible(chip)

func sync():
    if not focused or not is_instance_valid(dock):return
    site_info.sync()
    if compare.active():compare.sync()
    var full:bool=not empty and state.get("full",false)
    if full!=page_full:
        page_full=full
        _fullscreen(full)
    if find_bar.visible:
        var result:Array=state.get("find",[0,0])
        find_match.text="%d of %d"%result if find_text.text else "Find"
    if not empty and not state.tabs:
        new_home()
        return
    var tab:Dictionary={} if empty else active_tab()
    # Updating a playing page’s title must not destroy a button mid-click.
    var signature=str(compare.target)+"|"+str(empty)+"|"+str(state.current)
    for t in state.tabs:signature+="|"+str(int(t.id))
    if last_ui!=signature:
        last_ui=signature
        _make_tabs()
    else:
        for i in state.tabs.size():
            var t:Dictionary=state.tabs[i]
            var row:Dictionary=tabs_ui[i]
            var title:=_tab_title(t)
            if row.label.text!=title:
                row.label.text=title
                row.button.tooltip_text=title+"\n"+t.url.left(136)
            if row.loading!=t.loading:
                row.loading=t.loading
                tab_tools.paint_icon(row.icon,t,not empty and int(state.current)==i)
    var normal_width:=_tab_width(tabs_ui.size())
    if empty and tabs_ui:tabs_ui.back().button.custom_minimum_size.x=normal_width
    for i in state.tabs.size():
        var sound_tab:Dictionary=state.tabs[i]
        var chip:Dictionary=tabs_ui[i]
        var active_sound:bool=sound_tab.get("muted",false) or sound_tab.get("audible",false)
        var width:float=(72. if active_sound else 46.) if sound_tab.get("pinned",false) else normal_width
        if not is_equal_approx(chip.button.custom_minimum_size.x,width):chip.button.custom_minimum_size.x=width
        chip.audio.visible=active_sound
        if active_sound and chip.muted!=sound_tab.muted:
            chip.muted=sound_tab.muted
            chip.audio.tooltip_text="Unmute tab" if chip.muted else "Mute tab"
            U.glyph_icon(chip.audio,"mute" if chip.muted else "volume",U.PINE if (int(state.current)==i and not empty) or int(sound_tab.id)==compare.target else U.WHITE)
    var url:String=tab.get("url","")
    if not address.has_focus() and address.text!=url:
        address.text=url
        address.caret_column=0
    go_back.disabled=not state.get("back",false) and (not empty or state.tabs.is_empty())
    go_next.disabled=empty or not state.get("forward",false)
    refresh_btn.disabled=empty
    var busy:bool=not empty and tab.get("loading",false)
    U.glyph_icon(refresh_btn,"close" if busy else "reload",U.INK)
    refresh_btn.tooltip_text="Stop loading" if busy else "Reload    Ctrl + R"
    star.disabled=empty
    pop.disabled=empty and not has_popout()
    var saved:=saved_index(url)!=-1
    U.glyph_icon(star,"pin",&"browser.bookmark_saved" if saved else U.INK,saved)
    U.glyph_icon(lock,"lock" if url.begins_with("https://") else "browser",U.PINE)
    var zoom_factor:float=tab.get("zoom",1.)
    zoom.text="%d%%"%roundi(zoom_factor*100.)
    zoom.visible=not is_equal_approx(zoom_factor,1.) and (not compare.active() or sheet.size.x*split_ratio>742.)
    if url and url!=url_seen and not tab.get("loading",true) and not tab.get("pending",false):
        url_seen=url
        if activity.history_on and _http(url):
            activity.visits.push_front({"title":_tab_title(tab),"url":url,"time":Time.get_unix_time_from_system()})
            if activity.visits.size()>700:activity.visits.resize(700)
            _needs_save=true
        _record()

func _tab(index:int):
    _end_find()
    hints.close()
    address.release_focus()
    if index>=state.tabs.size():
        new_home()
        return
    var response=command("tab",str(index))
    if response.has("error"):return
    if is_instance_valid(start):start.hide()
    empty=false
    sync()
    command("focus")

func close_tab(index:int):
    # A removed reference resolves to -1. Passing it to WebView would close
    # the current tab instead.
    if index<0:return
    _end_find()
    if index>=state.tabs.size():
        if state.tabs:_tab(int(state.current))
        else:app.close_all()
        return
    var tab:Dictionary=state.tabs[index]
    var active:bool=not empty and index==int(state.current)
    if command("close",str(index)).has("error"):return
    if activity.history_on and _http(tab.url):
        activity.closed.push_front(tab.url)
        if activity.closed.size()>22:activity.closed.pop_back()
    _needs_save=true
    if not state.tabs or empty:new_home()
    else:
        if active:
            hints.close()
            address.release_focus()
        sync()
        if active and not side:command("focus")
    _record()

func saved_index(url:String)->int:
    if not url:return -1
    for i in data.stars.size():
        if data.stars[i].url==url:return i
    return -1

func favorite():
    if empty or not state.tabs:return
    var tab:Dictionary=active_tab()
    var n=saved_index(tab.url)
    if n<0 and _http(tab.url):
        data.stars.push_front({"url":tab.url,"title":_tab_title(tab)})
        app.toast("Favorite saved","pin")
    elif n>=0:data.stars.remove_at(n)
    _needs_save=true
    _save()
    bookmarks.rebuild()
    if side=="favorites":panel("favorites",true)
    sync()


func pin_to_island():
    if empty or not state.tabs:return
    var t:Dictionary=active_tab()
    var item:Dictionary=db.create("link","",Vector2.ZERO,0.,int(data.stars.size())%6)
    item.name=_tab_title(t).left(85)
    item.url=t.url
    var problem:String=db.change({"put":[db.at_slot(item,"bag")]})
    if problem:app.toast(problem,"help");return
    app.sound.cue("pickup")
    app.toast("Web compass saved to pockets","browser")

func _visit_saved(url:String):
    panel("")
    navigate(url,true)

func _remove_saved(index:int):
    data.stars.remove_at(index)
    bookmarks.rebuild()
    _needs_save=true
    _save()
    panel("favorites",true)
    if empty:
        new_home()
        panel("favorites",true)

func _download(row:Dictionary):
    if FileAccess.file_exists(row.path):
        app.service.queue_import(PackedStringArray([row.path]))
        app.toast("Sending a fresh copy to pockets","download")
    else:app.toast("That download is unavailable.","help")

func _erase_history():
    activity.visits.clear()
    activity.closed.clear()
    _needs_save=true
    _save()
    panel("history",true)

func _clear_data():
    var result=command("forget")
    if result.has("error"):return
    panel("")
    app.toast("Clearing this browser’s site data","check")

func _history_toggle():
    activity.history_on=not activity.history_on
    _needs_save=true;_save()
    panel("menu",true)

func _menu_item(parent:Control,text:String,key:String,action:Callable,shortcut_text:="")->Button:
    var c=U.button(parent,"",action,&"browser.photo_tool",U.INK,"",U.ACTION,U.XS)
    var row=U.row(c)
    U.fill(row,U.GAP)
    U.glyph(row,key,U.ICON_MD,U.PINE)
    U.trim(U.txt(row,text,U.SMALL)).name="MenuTitle"
    if shortcut_text:U.txt(row,shortcut_text,U.CAPTION,U.SOFT,U.REGULAR)
    return c

func panel(view:String,force:=false):
    if view and browser_full:_fullscreen(false,true)
    if view and app.modules.studio.prompt.desk.active("browser"):app.modules.studio.prompt.desk.close()
    side="" if view==side and not force else view
    U.clear(rail)
    _layout()
    if not side:
        return
    var col=U.col(rail)
    var header=U.row(col,U.GAP)
    var titles={"personalize":"Start page","home_reset":"Restore shortcuts?","home_photo":"Island photos","shortcut":"Edit shortcut" if landing.slot>=0 else "Add shortcut","tabs":"Open tabs","tab":"Tab options","move_tab":"Move to corner","copy_link":"Review link","rename":"Edit favorite","prefs":"Preferences","menu":"Browser","favorites":"Favorites","downloads":"Downloads","tray":"File tray","history":"History","site":"Current site","clear":"Clear site data?"}
    U.trim(U.txt(header,titles.get(side,""),U.HEADING,U.INK,U.HEAVY))
    U.round_btn(header,"close","Close panel",panel.bind(""),U.COMPACT,LEDGE)
    if side=="tray":
        tray.panel(col)
        return
    var scroller=U.scroll(col,60)
    var stack=U.col(scroller,U.SNUG)
    U.stretch(stack)
    if side=="personalize":landing.panel(stack)
    elif side=="home_photo":landing.photos(stack,col)
    elif side=="home_reset":landing.restore(stack)
    elif side=="shortcut":landing.editor(stack)
    elif side=="tabs":tab_tools.listing(stack)
    elif side=="tab":tab_tools.menu(stack)
    elif side=="move_tab":tab_tools.corners(stack)
    elif side=="copy_link":tab_tools.review_copy(stack)
    elif side=="menu":
        var z=U.row(U.sheet(stack,U.WHITE,U.R_SMALL,U.SM,U.SNUG),U.SM)
        U.round_btn(z,"minus","Zoom out   Ctrl + −",perform.bind("smaller"),U.COMPACT,LEDGE)
        U.stretch(U.button(z,zoom.text,perform.bind("normal"),PAPER,U.INK,"",U.TOOL,U.SNUG))
        U.round_btn(z,"plus","Zoom in   Ctrl + +",perform.bind("larger"),U.COMPACT,LEDGE)
        _menu_item(stack,"Take a page photo","camera",perform.bind("photograph"),"Ctrl Shift X").disabled=empty
        _menu_item(stack,"Search tabs","list",panel.bind("tabs"),"Ctrl Shift A")
        _menu_item(stack,"Quick find","find",app.modules.quick_find.toggle,"Ctrl Alt K")
        _menu_item(stack,"Move tab to corner","work",tab_tools.choose_corner.bind(active_tab())).disabled=empty
        _menu_item(stack,"Favorites","bookmark",panel.bind("favorites"),"Ctrl Shift O")
        if empty:_menu_item(stack,"Customize start page","home",landing.customize)
        else:landing.source_add=_menu_item(stack,"Add to start page","home",landing.pin_page)
        _menu_item(stack,"History","history",panel.bind("history"),"Ctrl H")
        _menu_item(stack,"Downloads","download",panel.bind("downloads"),"Ctrl J")
        _menu_item(stack,"File tray","upload",panel.bind("tray"),"Ctrl Shift U")
        _menu_item(stack,"End comparison" if compare.active() else "Compare two tabs","split",compare.toggle,"Ctrl Shift S").disabled=state.tabs.size()<2
        _menu_item(stack,"Show editor side by side" if not paired else "Hide side editor","split",toggle_split)
        _menu_item(stack,"Show still on project screens","eye",app.modules.screens.send_to_desks.bind("browser")).disabled=empty
        _menu_item(stack,"Find on page","find",_show_find,"Ctrl F").disabled=empty
        _menu_item(stack,"Full screen","full",perform.bind("theater"),"F11").disabled=empty
        _menu_item(stack,"Ask Codex about selection","agent",_page_prompt).disabled=empty
        if app.pages.has("board"):_menu_item(stack,"Pin to research board","pin",_clip.bind("board")).disabled=empty
        _menu_item(stack,"Save excerpt to pockets","note",_clip.bind("notes")).disabled=empty
        _menu_item(stack,"Save page as PDF","file",perform.bind("save_pdf")).disabled=empty or state.get("printing",0)>0
        _menu_item(stack,"Save as web compass","location",pin_to_island).disabled=empty
        _menu_item(stack,"Reopen closed tab","undo",perform.bind("reopen"),"Ctrl Shift T").disabled=activity.closed.is_empty()
        _menu_item(stack,"Float this tab","pip",popout,"Ctrl Shift P").disabled=empty
        _menu_item(stack,"Print page","file",perform.bind("print"),"Ctrl P").disabled=empty
        _menu_item(stack,"Unmute tab" if active_tab().get("muted",false) else "Mute tab","volume",perform.bind("mute"),"Ctrl M").disabled=empty
        _menu_item(stack,"Developer tools","terminal",perform.bind("devtools"),"F12").disabled=empty
        _menu_item(stack,"Copy URL","copy",perform.bind("copy")).disabled=empty
        _menu_item(stack,"Open in default browser","launch",perform.bind("external")).disabled=empty
        _menu_item(stack,"Record history" if not activity.history_on else "Pause history","history",_history_toggle)
        _menu_item(stack,"Preferences","settings",panel.bind("prefs"))
        _menu_item(stack,"Clear site data…","trash",panel.bind("clear"))
    elif side=="prefs":
        U.txt(stack,"Website sign-ins",U.BODY,U.DARK,U.HEAVY)
        var own=profile_for(db.active)!=""
        U.wrap(U.txt(stack,"This corner has separate cookies and history. Favorites are shared." if own else "This corner shares cookies and history with the other shared corners.",U.SMALL,U.SOFT,U.REGULAR))
        _menu_item(stack,"Edit work corner","work",app.open.bind("corner_form",{"key":db.active}))
        U.gap(stack,U.HAIR,U.XS)
        _menu_item(stack,"Customize start page","home",landing.customize)
        U.txt(stack,"Search engine",U.BODY,U.DARK,U.HEAVY)
        for engine in ["DuckDuckGo","Google","Bing","Brave"]:
            _menu_item(stack,engine,"check" if engine==data.provider else "find",_provider.bind(engine))
        U.gap(stack,U.HAIR,U.MD)
        _menu_item(stack,"Favorites bar","check" if data.get("favorites_bar",false) else "bookmark",bookmarks.toggle,"Ctrl Shift B")
        _menu_item(stack,"Address suggestions","check" if data.suggestions else "find",_toggle_hints)
        U.wrap(U.txt(stack,"Suggestions come from your local favorites and history. Search text is sent to your search engine only when you submit it.",U.SMALL,U.SOFT,U.REGULAR))
        U.gap(stack,U.HAIR,U.MD)
        _menu_item(stack,"Record history" if not activity.history_on else "Pause history","history",_history_toggle)
        _menu_item(stack,"Clear cookies and history","trash",panel.bind("clear"))
        U.button(col,"Back to menu",panel.bind("menu"))
    elif side=="rename":
        var favorite_index=saved_index(favorite_url)
        if favorite_index<0:
            panel("favorites")
            return
        var fav:Dictionary=data.stars[favorite_index]
        U.txt(stack,"Name",U.SMALL,U.DARK)
        edit_favorite=U.input(stack,"Favorite name",fav.title,U.LARGE)
        edit_favorite.max_length=168
        edit_favorite.text_submitted.connect(func(_v):_rename_save())
        U.txt(stack,"Collection",U.SMALL,U.DARK)
        bookmarks.edit_collection=U.input(stack,"Optional collection",fav.get("folder",""),U.LARGE)
        bookmarks.edit_collection.max_length=420
        bookmarks.edit_collection.text_submitted.connect(func(_v):_rename_save())
        U.wrap(U.txt(stack,fav.url,U.SMALL,U.SOFT,U.REGULAR))
        U.button(stack,"Save",_rename_save,U.PINE,U.WHITE,"check")
        if favorite_index>0:U.button(stack,"Move to top",_prioritize,U.MINT,U.PINE,"up")
        U.button(stack,"Cancel",panel.bind("favorites"))
        edit_favorite.grab_focus()
        edit_favorite.select_all()
    elif side=="site":site_info.panel(stack,col)
    elif side=="downloads":downloads.panel(stack,col)
    elif side=="clear":
        var scope:String="only in "+db.project().name if profile_for(db.active) else "in every corner that uses shared sign-ins"
        U.wrap(U.txt(stack,"This signs you out of sites "+scope+". It clears this profile’s cookies, site storage, cache, history, zoom and downloads list. Favorites, open tabs and saved files stay.",U.BODY,U.INK,U.REGULAR))
        U.button(stack,"Clear browser data",_clear_data,U.CORAL,U.WHITE)
        U.button(stack,"Cancel",panel.bind("menu"))
    else:
        var entries:Array=data.stars if side=="favorites" else activity.visits
        if side=="history":
            if not activity.history_on:
                U.wrap(U.txt(stack,"History is paused, including recently closed pages. Open tabs are still saved.",U.SMALL,U.SOFT,U.REGULAR))
            if entries or activity.closed:
                U.button(col,"Clear history",_erase_history,U.FOG,U.INK,"trash").name="ClearHistory"
        if side=="favorites" and not empty:
            var marked=saved_index(active_tab().get("url",""))!=-1
            U.button(col,"Remove favorite" if marked else "Save current page",favorite,U.MINT,U.PINE,"pin")
        if side=="favorites":bookmarks.toolbar(stack)
        elif not entries and activity.history_on:U.wrap(U.txt(stack,"Nothing here yet.",U.SMALL,U.SOFT,U.REGULAR))
        var result_holder=U.col(stack,U.SNUG)
        if entries.size()>4 or (side=="favorites" and entries):
            var search_text=U.input(stack,"Filter "+titles[side].to_lower(),"",U.TOOL)
            stack.move_child(search_text,0)
            search_text.text_changed.connect(_filter_entries.bind(result_holder,entries))
            if side=="favorites":
                bookmarks.collections(stack,search_text)
                stack.move_child(result_holder,-1)
        _filter_entries("",result_holder,entries)

func _filter_entries(text:String,root:Control,entries:Array,start_at:=0):
    if start_at==0:U.clear(root)
    var count=0
    for i in range(start_at,entries.size()):
        var item:Dictionary=entries[i]
        var url:String=item.get("url","")
        if text and not text.to_lower() in (item.title+" "+url+" "+item.get("folder","")).to_lower():continue
        var row=U.row(root,U.XS)
        var select=_visit_saved.bind(url)
        var btn=U.button(row,"",select,U.WHITE,U.INK,"",U.ROW_SM,0,U.R_CONTROL)
        U.stretch(btn)
        var label=U.col(btn,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
        U.fill(label,U.SM)
        U.trim(U.txt(label,item.title,U.SMALL))
        var subtitle:String=url.get_slice("/",2) if url else "Add another copy"
        if item.get("folder",""):subtitle=item.folder+"  ·  "+subtitle
        U.trim(U.txt(label,subtitle,U.CAPTION,U.SOFT,U.REGULAR))
        btn.tooltip_text=url
        if side=="favorites":
            U.round_btn(row,"edit","Rename or move favorite",_rename_favorite.bind(i),U.DENSE,U.CLEAR)
            U.round_btn(row,"close","Remove",_remove_saved.bind(i),U.DENSE,U.CLEAR)
        count+=1
        if count>=70:
            if i+1<entries.size():
                var more=U.button(root,"More…",Callable(),U.MINT,U.PINE,"down")
                more.pressed.connect(_extend_page.bind(more,text,root,entries,i+1))
            break

func _extend_page(btn:Button,text:String,root:Control,entries:Array,next:int):
    btn.queue_free()
    _filter_entries(text,root,entries,next)

func toggle_sound(id:int):
    if command("mute",str(id)).has("error"):return
    _record()
    sync()
    if side in ["menu","tab"]:panel(side,true)

func perform(action:String):
    if action in ["back","forward","reload"] and not empty and address.has_focus():
        hints.close()
        address.release_focus()
        command("focus")
    match action:
        "escape":
            if browser_full:_fullscreen(false,true)
            elif find_bar.visible:_end_find(true)
            elif app.modules.studio.prompt.desk.active("browser"):app.modules.studio.prompt.desk.close()
            elif side:panel("")
        "hide":
            if browser_full:_fullscreen(false,true)
            elif find_bar.visible:_end_find(true)
            elif app.modules.studio.prompt.desk.active("browser"):app.modules.studio.prompt.desk.close()
            elif side:panel("")
            else:app.close_all()
        "island":app.close_all()
        "quick_find":app.modules.quick_find.toggle.call_deferred()
        "editor":app.open(action)
        "codex":app.modules.studio.prompt.desk.toggle()
        "corner1","corner2","corner3","corner4","corner5","corner6":
            app.modules.studio.activate_index(int(action.right(1))-1,true)
        "split":toggle_split()
        "compare":compare.toggle()
        "photograph":app.modules.web_photo.take()
        "favorites_bar":bookmarks.toggle()
        "devtools":
            if side:panel("")
            if not empty:command("devtools")
        "theater":
            if not empty:_fullscreen(not browser_full,true)
        "reload":
            if not empty:
                command("stop" if active_tab().get("loading",false) else "reload")
                sync()
        "find":_show_find()
        "find_next","find_prev":
            if find_bar.visible:command(action)
            else:_show_find()
        "new":new_home()
        "address":focus_address()
        "close":close_tab(state.tabs.size() if empty else int(state.current))
        "save_pdf":
            if empty:return
            var reply=command("save_pdf")
            if not reply.has("error"):
                panel("")
                app.toast("Preparing PDF…","file")
        "pin":favorite()
        "copy":
            if not empty:DisplayServer.clipboard_set(active_tab().url);app.toast("Copied web address","copy")
        "external":
            if not empty and _http(active_tab().url):OS.shell_open(active_tab().url)
        "pip":popout()
        "reopen":
            if activity.closed:
                navigate(activity.closed.pop_front(),true)
                _needs_save=true
        "favorites","history","downloads","tabs":panel(action)
        "tray":
            panel(action)
            if side=="tray":
                if not empty:command("address")
                tray.search.grab_focus()
                tray.search.select_all()
            elif not empty:command("focus")
        "1","2","3","4","5","6","7","8","9":
            if state.tabs:_tab(mini(int(action)-1,state.tabs.size()-1) if action!="9" else state.tabs.size()-1)
        "mute":
            if not empty and state.tabs:toggle_sound(int(active_tab().id))
        "next","previous":
            if state.tabs:
                var step:=1 if action=="next" else -1
                _tab(int(state.current) if empty else posmod(int(state.current)+step,state.tabs.size()))
        _:
            if empty:
                if state.tabs and action=="back":_tab(int(state.current))
                return
            command(action)
            sync()
            if action in ["larger","smaller","normal"] and side=="menu":panel("menu",true)

func shortcut(e:InputEventKey)->bool:
    if e.ctrl_pressed and e.alt_pressed:return false
    if hints.shortcut(e):return true
    var cmd=""
    var key=e.keycode
    if e.ctrl_pressed:
        match key:
            KEY_L:cmd="address"
            KEY_F:cmd="find"
            KEY_M:cmd="mute"
            KEY_K:cmd="editor"
            KEY_A:
                if e.shift_pressed:cmd="tabs"
            KEY_Q:
                if e.shift_pressed:cmd="island"
            KEY_S:
                if e.shift_pressed:cmd="compare"
            KEY_X:
                if e.shift_pressed:cmd="photograph"
            KEY_T:cmd="reopen" if e.shift_pressed else "new"
            KEY_W:cmd="close"
            KEY_0:cmd="normal"
            KEY_EQUAL,KEY_PLUS,KEY_KP_ADD:cmd="larger"
            KEY_MINUS,KEY_KP_SUBTRACT:cmd="smaller"
            KEY_D:cmd="pin"
            KEY_H:cmd="history"
            KEY_B:
                if e.shift_pressed:cmd="favorites_bar"
            KEY_O:
                if e.shift_pressed:cmd="favorites"
            KEY_J:cmd="codex" if e.shift_pressed else "downloads"
            KEY_U:
                if e.shift_pressed:cmd="tray"
            KEY_TAB:cmd="previous" if e.shift_pressed else "next"
            KEY_R:cmd="reload"
            KEY_P:cmd="pip" if e.shift_pressed else "print"
            KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6,KEY_7,KEY_8,KEY_9:cmd=str(key-KEY_0)
    elif e.alt_pressed:
        if key==KEY_LEFT:cmd="back"
        if key==KEY_RIGHT:cmd="forward"
    elif key==KEY_F5:cmd="reload"
    elif key==KEY_F12:cmd="devtools"
    elif key==KEY_F3:cmd="find_prev" if e.shift_pressed else "find_next"
    elif key==KEY_F11:cmd="theater"
    elif key==KEY_ESCAPE:cmd="hide"
    elif find_bar.visible and find_text.has_focus() and key in [KEY_ENTER,KEY_KP_ENTER]:
        cmd="find_prev" if e.shift_pressed else "find_next"
    if not cmd:return false
    # WebView2 identifies its own pane. Its Godot address field must do so too.
    if compare.active() and compare.address.has_focus():compare.key(cmd)
    else:perform(cmd)
    return true

func has_popout()->bool:
    return is_instance_valid(pip) and state.get("pip")!=null

func popout():
    if has_popout():
        restore_popup()
        return
    if empty or not state.tabs:return
    if browser_full:_fullscreen(false,true)
    if compare.active():compare.stop()
    _end_find()
    if app.modules.has("media"):app.modules.media._close_pip()
    var window=Window.new()
    pip=window
    window.visible=false
    window.force_native=true
    window.always_on_top=true
    window.title="Return with Esc   ·   "+_tab_title(active_tab())
    window.min_size=Vector2i(336,189)
    window.size=Vector2i(624,351)
    window.position=get_window().position+get_window().size-window.size-Vector2i(35,48)
    if app.qa_path:window.position=Vector2i(4420,550)
    add_child(window)
    window.close_requested.connect(restore_popup)
    window.show()
    app.windows.restore(app.windows.WEB, window)
    var result=command("pip","",window)
    if result.has("error"):
        pip=null
        window.queue_free()
        return
    window.size_changed.connect(_resize_float)
    if not state.tabs:app.close_all()
    else:sync()
    _record()

func _close_float():
    if not is_instance_valid(pip):return
    app.windows.remember(app.windows.WEB, pip)
    pip.hide()
    pip.queue_free()
    pip=null

func _resize_float():
    if has_popout():command("pip_resize","",pip)

func restore_popup():
    if not is_instance_valid(pip):return
    var destination:String=state.get("pip",{}).get("workspace","") if state.get("pip") else ""
    var result=command("pip_back")
    if result.has("error"):return
    _close_float()
    if focused and destination==current_workspace:
        empty=false
        if is_instance_valid(start):start.hide()
        if not state.visible and state.tabs:command("show")
        sync()
    elif not focused:app.toast("Tab returned to "+db.projects.get(destination,{}).get("name","the browser"),"browser")
    else:app.toast("Returned to "+db.projects.get(destination,{}).get("name","the browser"),"browser")


func _create_find():
    find_bar=U.sheet(sheet,LEDGE,0,U.MD,U.SNUG)
    U.fill(find_bar)
    find_bar.anchor_bottom=0
    find_bar.offset_top=108.
    find_bar.offset_bottom=165.
    var content=U.row(find_bar,U.SM)
    U.gap(content,U.XS)
    U.glyph(content,"find",U.ICON_MD,U.PINE)
    find_text=U.input(content,"Find on this page","",U.TOOL)
    find_text.text_changed.connect(func(_t):pending_find=.12)
    find_match=U.txt(content,"",U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER)
    U.min_width(find_match, U.TOGGLE)
    match_case=U.button(content,"Aa",_case_find,U.WHITE,U.PINE,"", U.COMPACT)
    match_case.tooltip_text="Match case"
    U.round_btn(content,"up","Previous   Shift + Enter",perform.bind("find_prev"),U.TOOL,U.WHITE)
    U.round_btn(content,"down","Next   Enter",perform.bind("find_next"),U.TOOL,U.WHITE)
    U.round_btn(content,"close","Close   Esc",_end_find.bind(true),U.TOOL,U.CLEAR)
    find_bar.visible=false
    with_case=false

func _page_prompt():
    _clip("codex")

func _clip(destination:String):
    if empty or not state.tabs:return
    if side:panel("")
    command("clip",destination)

func _on_clip(event:Dictionary):
    var excerpt:String=event.text.strip_edges()
    var title:String=event.title.strip_edges().replace("\n"," ").replace("\r"," ").left(260)
    if not title:title=event.url.get_slice("/",2)
    var text:String=title+"\n"+event.url
    if excerpt:text+="\n\n> "+excerpt.replace("\n","\n> ")
    match event.receiver:
        "board":
            if app.modules.has("board"):app.modules.board.pin_page(event.url,title,excerpt,current_workspace)
        "notes":
            var name=title.validate_filename().left(65).strip_edges().trim_suffix(".")
            app.service.new_note("Research - "+name+".md","# "+text+"\n")
            app.toast("Saving excerpt and source" if excerpt else "Saving the page title and URL","bag")
        "codex","dock":
            var params={"web":true,"excerpt":not excerpt.is_empty(),"file":"Web excerpt and source" if excerpt else "Page title and web address","selection":text}
            if event.receiver=="dock":app.modules.studio.prompt.desk.include(params)
            else:app.open("codex",params)

func _show_find():
    if empty or not state.tabs:return
    if browser_full:_fullscreen(false,true)
    if side:panel("")
    command("address")
    find_bar.show()
    _layout()
    find_text.grab_focus()
    find_text.select_all()
    _run_find()

func _case_find():
    with_case=not with_case
    match_case.add_theme_stylebox_override("normal",U.plate(U.SUN if with_case else U.WHITE,U.R_SMALL,U.MD,0))
    _run_find()
    find_text.grab_focus()

func _run_find():
    if not is_instance_valid(find_bar) or not find_bar.visible or empty:return
    pending_find=-1.
    command("find_case" if with_case else "find",find_text.text)

func _end_find(restore:=false):
    if not is_instance_valid(find_bar) or not find_bar.visible:return
    pending_find=-1.
    if state.tabs:command("unfind")
    find_bar.hide()
    _layout()
    if restore and state.tabs:command("focus")

func _fullscreen(full:bool,manual:=false):
    if full==browser_full:return
    if full:
        _end_find()
        if app.modules.studio.prompt.desk.active("browser"):app.modules.studio.prompt.desk.close()
        if side:panel("")
        was_mode=get_window().mode
        if not app.qa_path:get_window().mode=Window.MODE_FULLSCREEN
    else:
        if manual and page_full and state.tabs:command("exit_full")
        if not app.qa_path and get_window().mode!=was_mode:get_window().mode=was_mode
    browser_full=full
    _layout()
    if state.tabs and state.visible:command("focus")


func _rename_favorite(index:int):
    if index<0 or index>=data.stars.size():return
    favorite_url=data.stars[index].url
    panel("rename")

func _rename_save():
    var favorite_index=saved_index(favorite_url)
    if favorite_index<0:
        panel("favorites",true)
        return
    var title=edit_favorite.text.strip_edges()
    if not title:app.toast("Give this favorite a name.","bookmark");return
    data.stars[favorite_index].title=title
    data.stars[favorite_index].folder=bookmarks.edit_collection.text.strip_edges()
    _refresh_favorites()

func _prioritize():
    var favorite_index=saved_index(favorite_url)
    if favorite_index<0:
        panel("favorites",true)
        return
    data.stars.push_front(data.stars.pop_at(favorite_index))
    _refresh_favorites()

func _refresh_favorites():
    bookmarks.rebuild()
    _needs_save=true
    _save()
    if empty:new_home()
    panel("favorites",true)

func _provider(engine:String):
    data.provider=engine
    command("provider",engine)
    _needs_save=true
    _save()
    panel("prefs",true)
    if empty:_fit_home()

func _toggle_hints():
    data.suggestions=not data.suggestions
    hints.close()
    _needs_save=true
    _save()
    panel("prefs",true)
