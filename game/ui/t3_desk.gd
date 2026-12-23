extends Node
## Godot presents the live client of one explicitly selected Windows app.
## Window choices are opaque and live only for the current game session.
const U=preload("res://ui/paint.gd")
const TOP=&"t3_desk.top"
const Desktop=preload("res://ui/desktop_apps.gd")
const RegionShader=preload("res://assets/shaders/desk_region.gdshader")
const HEADER:=59.
const INSET:=6.
const EMBLEM:=36.
var kind:="t3"
var surface:TextureRect
var title_strip:TextureRect
var title_height:=0
var title_width:=0
var excluded_width:=0
var live_texture:ImageTexture
var pixel_size:=Vector2i.ZERO
var texture_title_height:=0
var toolbar:HBoxContainer
var app_slot:Control
var icon:TextureRect
var corner:Button
var switcher:Button
var undock:Button
var browsers:Button
var client_size:=Vector2i.ZERO
var last_present:=0
var presented:=0
var keyboard_active:=false

func _name()->String:
    return Desktop.title(kind)

func _badge()->String:
    return "desktop_browser" if kind in ["chrome","edge","browser"] else kind

func _key(app_kind := "") -> String:
    return app.desktop_workspace()+"/"+(app_kind if app_kind else kind)

var app
var db
var ui
var host:int
var dock:Control
var content:CenterContainer
var island:Button
var headline:Label
var controls:HBoxContainer
var bring:Button
var state:=""
var joined:=false
var choices:Array=[]
var remembered:={}
var selection:=""
var selected_label:=""
var computer_id:=""
var pending:=false
var last_rect:=Rect2i()
var changed_split:=false
var next_update:=0
var start_until:=0
var generation:=0

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    host=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE) if OS.get_name()=="Windows" else 0
    app.pages["t3"]=show_desk
    app.screen_change.connect(_change)
    set_process(false)

func native_area()->Rect2i:
    if not is_instance_valid(dock):return Rect2i()
    var area:=U.pixel_rect(dock)
    area.position.y-=title_height
    area.size.y+=title_height
    return area

func _call(action:String,token:="")->Dictionary:
    var reply=JSON.parse_string(db.native.t3_window(host,action,token,native_area()))
    if reply is Dictionary:return reply
    return {"error":L10n.text("Couldn’t contact the Windows desk.")}

func _change(before:String,_after:String):
    if before=="t3":_leave()

func _leave(action:="leave"):
    generation+=1
    set_process(false)
    var result:=_call(action)
    if result.has("error"):app.toast(result.error,"help")
    state=""
    changed_split=false
    _discard()
    title_height=0
    excluded_width=0
    selection=""
    selected_label=""
    choices.clear()
    dock=null
    joined=false
    pending=false
    start_until=0

func shutdown():
    if state or remembered:
        _leave("shutdown")
        remembered.clear()

func show_desk(params:Dictionary):
    if state:_leave()
    kind=params.get("native","t3") if params.get("native","t3") in ["t3","browser","chrome","edge","wechat"] else "t3"
    computer_id=params.get("computer","")
    if db.objects.get(computer_id,{}).get("kind")!="computer":computer_id=""
    state="opening"
    generation+=1
    var frame:=U.layer(ui.overlay)
    frame.name="T3Desk"
    frame.mouse_filter=Control.MOUSE_FILTER_STOP
    U.fill(U.panel(frame,TOP,0))
    toolbar=U.row(frame,U.SM)
    toolbar.name="DeskToolbar"
    U.fill(toolbar,U.GAP)
    toolbar.anchor_bottom=0.
    var back:=U.button(toolbar,L10n.text("Island"),app.close_all,U.GHOST,U.WHITE,"home",U.TOOL)
    back.name="ReturnToIsland"
    back.tooltip_text=L10n.text("Return to the island    Ctrl + Shift + Q")
    island=app.modules.island_view.control(toolbar)
    island.name="ShowIsland"
    if app.work_corners():
        corner=U.button(toolbar,db.project().name.left(21),app.open.bind("projects"),U.GHOST,U.MINT,"work",U.TOOL)
        corner.name="DeskCorner"
        corner.tooltip_text=L10n.text("Change work corner    ·    ")+db.project().name
    if computer_id:
        var menu:=U.round_btn(toolbar,"settings",L10n.text("Computer menu"),app.open.bind("computer",{"id":computer_id}),U.TOOL,U.GHOST,U.WHITE)
        menu.name="ComputerSettings"
    browsers=U.round_btn(toolbar,"back",L10n.text("Choose browser"),_browser_choice,U.TOOL,U.GHOST,U.WHITE)
    browsers.name="ChangeBrowser"
    browsers.visible=kind in ["chrome","edge"]

    # This layout slot owns both the app badge and the client's real tab row.
    # Nothing is painted or hit-tested over either sampled part of the app.
    app_slot=Control.new()
    app_slot.mouse_filter=Control.MOUSE_FILTER_IGNORE
    U.stretch(U.attach(toolbar,app_slot),true)
    icon=U.texture(app_slot,ui.badge(_badge()),EMBLEM)
    U.anchor(icon,Control.PRESET_CENTER_LEFT,Vector2(EMBLEM,EMBLEM))
    headline=U.txt(app_slot,_name(),U.BODY,U.PAPER,U.HEAVY)
    headline.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    headline.clip_text=true
    U.fill(headline)
    headline.offset_left=EMBLEM+9.
    title_strip=_sample(app_slot,"AppTitleStrip")
    app_slot.item_rect_changed.connect(_fit_strip)

    controls=U.row(toolbar,U.SNUG)
    bring=U.round_btn(controls,"laptop",L10n.text("Give the app keyboard focus"),_focus,U.TOOL,U.GHOST,U.WHITE)
    bring.name="FocusT3"
    switcher=U.button(controls,L10n.text("Windows"),_choose,U.GHOST,U.WHITE,"split",U.TOOL)
    switcher.name="SwitchWindow"
    switcher.tooltip_text=L10n.text("Select another window")
    undock=U.button(controls,L10n.text("Undock"),_desktop,U.MINT,U.PINE,"launch",U.TOOL)
    undock.name="UndockT3"
    undock.tooltip_text=L10n.text("Restore the app and keep working in Windows")
    for button:Button in [corner,switcher,undock]:
        U.min_width(button, U.TOOL)
        U.icon_width(button, U.ICON_MD)
    controls.hide()

    dock=U.layer(frame)
    dock.offset_top=HEADER
    U.fill(U.panel(dock,&"t3_desk.show_desk_panel",0))
    surface=_sample(dock,"AppSurface")
    U.fill(surface)
    content=U.center(dock)
    U.fill(content)
    app.modules.island_view.bind_work("t3",island)
    dock.resized.connect(_dock_resized)
    _header()
    _ready_to_list.call_deferred(generation)

func _ready_to_list(run:int):
    if run!=generation or app.mode!="t3":return
    if kind=="browser":
        for browser in ["chrome","edge"]:
            if remembered.has(_key(browser)):
                _select_browser(browser,true)
                return
        _browser_choice()
    else:
        _list(true)

func _sheet(title:String,description:String)->VBoxContainer:
    U.clear(content)
    var card:=U.sheet(content,U.PAPER,U.R_FRAME,U.SECTION,U.XXL)
    card.custom_minimum_size.x=583.
    var body:=U.col(card,U.LG)
    var heading:=U.row(body,U.LG)
    U.texture(heading,ui.badge(_badge()),72.)
    var labels:=U.col(heading,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(labels)
    U.trim(U.txt(labels,title,U.TITLE,U.DARK,U.HEAVY))
    if app.work_corners(): U.trim(U.txt(labels,db.project().name,U.BODY,U.PINE))
    U.wrap(U.txt(body,description,U.BODY,U.INK,U.REGULAR))
    return body

func _list(allow_resume:=false):
    if pending:return
    var result:=_call("list",kind)
    if result.has("error"):
        _issue(result.error)
        return
    choices=result.windows
    if start_until:
        if choices.is_empty() and Time.get_ticks_msec()<start_until:return
        start_until=0
        set_process(false)
        if choices.is_empty():
            _issue(L10n.text("Open the main ")+_name()+L10n.text(" window on this desktop, then try again."))
            return
        if choices.size()==1 and choices[0].enabled:
            _join(choices[0])
            return
    if allow_resume:
        for option in choices:
            if option.enabled and option.token==remembered.get(_key(),""):
                _join(option)
                return
    state="choose"
    headline.text=_name()
    controls.hide()
    var body:VBoxContainer
    if choices.is_empty() and not db.info.apps.get(kind,false):
        body=_sheet(_name()+L10n.text(" on Windows"),L10n.text("Puffin Bay couldn’t find ")+_name()+L10n.text(". Open the installed desktop app on this PC, then refresh."))
    elif choices.is_empty():
        var note:=L10n.text("Puffin Bay will open the app here and display its live window until you leave the desk.")
        if kind=="wechat":note=L10n.text("Open the WeChat window from the system tray or start it here. Its live view ends when you leave the desk.")
        body=_sheet(L10n.text("Bring ")+_name()+L10n.text(" to your desk"),note)
        var open_button:=U.button(body,L10n.text("Start ")+_name(),_start,U.PINE,U.WHITE,"laptop",U.HERO)
        open_button.name="StartT3"
    else:
        var title:=L10n.text("Use ")+_name()+" here" if choices.size()==1 else L10n.text("Choose a ")+_name()+" window"
        body=_sheet(title,L10n.text("The game will show this window live. Nothing is recorded. Choose Island to stop sharing and put it back."))
        var list:=body
        if choices.size()>4:
            list=U.col(U.scroll(body,348.))
            U.stretch(list)
        for i in choices.size():_option(list,choices[i],i)
    var foot:=U.row(body,U.GAP)
    U.stretch(U.button(foot,L10n.text("Back"),_browser_choice if kind in ["chrome","edge"] else app.back,U.FOG,U.INK,"back"))
    U.stretch(U.button(foot,L10n.text("Refresh"),_list,U.WHITE,U.INK,"reload")).name="RefreshT3"

func _option(list:Control,option:Dictionary,index:int):
    var row:=U.row(U.sheet(list,U.WHITE,U.R_CARD,U.LG,U.MD))
    var label:=U.col(row,U.HAIR,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(label)
    U.trim(U.txt(label,option.label,U.BODY,U.DARK,U.HEAVY))
    var detail:="%d × %d"%[option.width,option.height]
    if option.minimized:detail+="   ·   Minimized"
    elif option.maximized:detail+="   ·   Maximized"
    elif choices.size()>1:detail+="   ·   Window %d"%(index+1)
    if not option.enabled:detail=L10n.text("Finish the dialog in the app first")
    var caption:=U.trim(U.txt(label,detail,U.SMALL,U.SOFT,U.REGULAR))
    caption.tooltip_text=L10n.text("Position on Windows    %d, %d")%[option.x,option.y]
    caption.mouse_filter=Control.MOUSE_FILTER_PASS
    var join:=U.button(row,L10n.text("Use at desk"),_join.bind(option),U.PINE,U.WHITE,"right",U.LARGE)
    join.name="JoinT3"+str(index)
    join.disabled=not option.enabled

func _choose():
    if state=="dialog":
        app.toast(L10n.text("Finish the dialog in the app first."),"help")
        return
    _call("leave")
    set_process(false)
    remembered.erase(_key())
    _reset()
    # Let Windows finish restoring the previous bounds before listing again.
    var run:=generation
    await get_tree().create_timer(.14).timeout
    if run==generation and app.mode=="t3":_list()

func _reset():
    _discard()
    _set_title_area([0,0])
    changed_split=false
    state="choose"
    pending=false
    joined=false
    start_until=0
    selection=""
    controls.hide()
    headline.text=_name()

func _issue(message:String):
    _call("leave")
    set_process(false)
    _reset()
    state="error"
    var panel:=_sheet(_name()+L10n.text(" on Windows"),message)
    var row:=U.row(panel,U.SM)
    U.stretch(U.button(row,L10n.text("Back"),app.back,U.FOG,U.INK,"back",U.LARGE))
    U.stretch(U.button(row,L10n.text("Choose window"),_list,U.PINE,U.WHITE,"reload",U.LARGE)).name="RetryT3"

func _start():
    var result:=_call("start",kind)
    if result.has("error"):
        _issue(result.error)
        return
    state="starting"
    start_until=Time.get_ticks_msec()+18000
    next_update=Time.get_ticks_msec()+650
    var body:=_sheet(L10n.text("Opening ")+_name()+"…",L10n.text("You can leave this desk while the desktop app starts."))
    U.button(body,L10n.text("Return to island"),app.close_all,U.FOG,U.INK,"home")
    set_process(true)

func _join(option:Dictionary):
    if pending:return
    pending=true
    selection=option.token
    selected_label=option.label
    headline.text=selected_label
    controls.show()
    _set_title_area(option.get("title_area",[0,0]))
    last_rect=native_area()
    next_update=0
    _accept(_call("join",selection))

func _focus():
    if not pending or state=="dialog":return
    _accept(_call("focus"))

func _desktop():
    _leave("desktop")
    app.close_all()

func _accept(result:Dictionary):
    if result.has("error"):
        _issue(result.error)
        return
    var action:String=result.state
    keyboard_active=result.get("keyboard",false)
    if result.has("title_area"):_set_title_area(result.title_area)
    if result.has("app_width") and app.modules.island_view.showing:
        app.modules.island_view.from_native_edge(int(result.app_width))
        changed_split=true
    if changed_split and action=="docked":
        app.modules.island_view.store_width()
        changed_split=false
    if action=="closed":
        remembered.erase(_key())
        set_process(false)
        _reset()
        var body:=_sheet(_name(),L10n.text("The app has closed."))
        U.button(body,L10n.text("Choose window"),_list,U.PINE,U.WHITE,"laptop",U.LARGE).name="RetryT3"
        state=action
        return
    if action=="docked" and live_texture!=null:_remember()
    set_process(true)
    if action==state:
        _label()
        return
    var previous:=state
    state=action
    _label()
    if state=="minimized":
        _discard()
        var body:=_sheet(_name()+L10n.text(" is minimized"),L10n.text("Bring it back here or select Island to leave the desk."))
        U.button(body,L10n.text("Bring back"),_focus,U.PINE,U.WHITE,"laptop",U.LARGE).name="RestoreT3"
    elif state in ["parked","away"]:
        _discard()
    elif not live_texture and (previous in ["minimized","choose","opening","starting","error","closed","parked","away"] or not content.get_child_count()):
        U.clear(content)
        var center:=U.col(content,U.LG,BoxContainer.ALIGNMENT_CENTER)
        U.texture(center,ui.badge(_badge()),86.).size_flags_horizontal=U.MID
        U.txt(center,L10n.text("Preparing the live view…"),U.BODY,U.PINE,U.HEAVY)

func _process(_delta:float):
    if app.mode!="t3" or not is_instance_valid(dock):return
    if get_window().size!=client_size:_header()
    var now:=Time.get_ticks_msec()
    if start_until:
        if now>=next_update:
            next_update=now+420
            _list()
        return
    if not pending:return
    if state in ["docked","dialog","moving","fitting"]:
        _present(now)
    var current:=native_area()
    if now<next_update and current==last_rect:return
    next_update=now+(24 if state in ["fitting","moving"] else 65)
    last_rect=current
    _accept(_call("sync"))

func _browser_choice():
    if pending:
        _call("leave")
        _reset()
    set_process(false)
    start_until=0
    kind="browser"
    state="choose"
    choices.clear()
    browsers.hide()
    controls.hide()
    headline.text=_name()
    icon.texture=ui.badge(_badge())
    var body:=_sheet(L10n.text("Choose a browser"),L10n.text("Use your desktop tabs, extensions and bookmarks, or open the island browser."))
    for browser in ["chrome","edge"]:
        var label:=L10n.text("Google Chrome") if browser=="chrome" else L10n.text("Microsoft Edge")
        var available:bool=db.info.apps.get(browser,false)
        var choice:=U.button(body,label+("" if available else L10n.text("   ·   Check windows")),_select_browser.bind(browser,false),U.PINE if available else U.WHITE,U.WHITE if available else U.INK,"laptop",U.LARGE)
        choice.name="Pick"+browser.capitalize()
    U.button(body,L10n.text("Island browser"),app.open.bind("browser"),U.WHITE,U.PINE,"browser",U.LARGE).name="PickIslandBrowser"
    U.button(body,L10n.text("Back"),app.back,U.FOG,U.INK,"back")

func _select_browser(browser:String,allow_resume:bool):
    kind=browser
    browsers.show()
    icon.texture=ui.badge(_badge())
    headline.text=_name()
    _list(allow_resume)

func _sample(parent:Control,node_name:String)->TextureRect:
    var part:=TextureRect.new()
    part.name=node_name
    part.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    part.stretch_mode=TextureRect.STRETCH_SCALE
    part.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
    part.mouse_filter=Control.MOUSE_FILTER_STOP
    part.mouse_force_pass_scroll_events=false
    var region:=ShaderMaterial.new()
    region.shader=RegionShader
    part.material=region
    parent.add_child(part)
    part.hide()
    part.gui_input.connect(_pointer.bind(part))
    return part

func _set_title_area(area:Variant):
    var valid:bool=area is Array and area.size()==2
    var height:=maxi(0,int(area[1])) if valid else 0
    var excluded:=maxi(0,int(area[0])) if height else 0
    if title_height==height and excluded_width==excluded:return
    title_height=height
    excluded_width=excluded
    _header()
    _apply_regions()

func _scale()->Vector2:
    return Vector2(get_window().size)/get_viewport().get_visible_rect().size.max(Vector2.ONE)

# Snap the body to a physical pixel. At compact window scales a native tab
# row may be taller than the game's normal header, even at the same DPI.
func _header():
    client_size=get_window().size
    if client_size.x<1 or client_size.y<1 or not is_instance_valid(dock):return
    var scale:=_scale()
    var inset:=ceilf(INSET*scale.y)
    var height:=maxf(roundf(HEADER*scale.y),title_height+inset*2.)
    toolbar.offset_top=inset/scale.y
    toolbar.offset_bottom=(height-inset)/scale.y
    dock.offset_top=height/scale.y
    if app.modules.island_view.surface=="t3":app.modules.island_view.layout()
    _dock_resized()

func _caption(button:Button,words:String,show_text:bool):
    button.text=words if show_text else ""
    button.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT if show_text else HORIZONTAL_ALIGNMENT_CENTER
    button.accessibility_name=words

func _dock_resized():
    if not is_instance_valid(dock):return
    var spare:=dock.offset_left+float(excluded_width)/maxf(.1,_scale().x)
    if is_instance_valid(corner): _caption(corner,db.project().name.left(21),title_height==0 or spare>=760.)
    _caption(switcher,L10n.text("Windows"),title_height==0 or spare>=895.)
    _caption(undock,L10n.text("Undock"),title_height==0 or spare>=630.)
    _fit_strip()

# Both controls sample the same GPU object. Only source rectangles change.
func _apply_regions():
    if not live_texture:return
    live_texture.set_meta(&"windows_client",title_height)
    title_width=maxi(0,pixel_size.x-excluded_width) if title_height else 0
    var body_height:=pixel_size.y-title_height
    surface.texture=live_texture
    title_strip.texture=live_texture
    surface.visible=body_height>0
    if surface.visible:
        var body_material:=surface.material as ShaderMaterial
        body_material.set_shader_parameter("source_pixels",Vector4(0.,title_height,pixel_size.x,body_height))
    if title_width>0 and title_height>0:
        var strip_material:=title_strip.material as ShaderMaterial
        strip_material.set_shader_parameter("source_pixels",Vector4(0.,0.,title_width,title_height))
    _fit_strip()

# The TextureRect itself is the hit target. Fit the whole usable strip and
# keep its native size when there's room beside the game controls.
func _fit_strip():
    if not is_instance_valid(dock) or not is_instance_valid(title_strip) or not title_strip.is_inside_tree():return
    var slot:=U.pixel_rect(app_slot)
    var scale:=_scale()
    var left:=float(slot.position.x)+ceilf((EMBLEM+9.)*scale.x)
    var space:=float(slot.end.x)-left
    var ready:=live_texture!=null and title_width>0 and title_height>0 and title_height<pixel_size.y
    title_strip.visible=ready and space>0. and slot.size.y>0
    headline.visible=not title_strip.visible
    if not title_strip.visible:
        icon.position.x=0.
        return
    var ratio:=minf(1.,minf(space/title_width,float(slot.size.y)/title_height))
    var dimensions:=Vector2(title_width,title_height)*ratio
    var x:=clampf(float(U.pixel_rect(dock).position.x),left,maxf(left,floorf(slot.end.x-dimensions.x)))
    var y:=float(slot.position.y)+floorf((slot.size.y-dimensions.y)*.5)
    title_strip.size=dimensions/scale
    title_strip.position=Vector2(x,y)/scale-app_slot.global_position
    title_strip.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST if ratio>=1. else CanvasItem.TEXTURE_FILTER_LINEAR
    icon.position.x=maxf(0.,title_strip.position.x-EMBLEM-9.)

func _label():
    var enabled:=state=="docked" and live_texture!=null
    bring.disabled=not enabled
    switcher.disabled=state=="dialog"
    bring.add_theme_stylebox_override("normal",U.plate(U.TEAL if keyboard_active else U.GHOST,U.R_CARD))
    bring.tooltip_text=L10n.text("Keyboard in ")+_name() if keyboard_active else L10n.text("Give ")+_name()+L10n.text(" the keyboard")
    var extra:=""
    if state=="dialog":extra=L10n.text("Dialog open")
    elif state=="docked" and live_texture:extra=L10n.text("Live")
    headline.text=selected_label+("    ·    "+extra if extra else "")

func _remember():
    if joined:return
    joined=true
    if kind in ["chrome","edge"]:
        remembered.erase(_key("chrome"))
        remembered.erase(_key("edge"))
    remembered[_key()]=selection
    app.remember_project_surface("t3",{"native":kind})

func _discard():
    if app.modules.screens.surface=="t3":app.modules.screens.stop_mirror()
    live_texture=null
    pixel_size=Vector2i.ZERO
    title_width=0
    for part in [surface,title_strip]:
        if is_instance_valid(part):
            part.texture=null
            part.hide()
    if is_instance_valid(headline):headline.show()
    if is_instance_valid(icon):icon.position.x=0.
    presented=0
    last_present=0
    keyboard_active=false

func _present(now:int):
    if now<last_present+10:return
    last_present=now
    var frame:Array=db.native.app_frame()
    if frame.size()!=2:return
    var dimensions:Vector2i=frame[0]
    if dimensions.x<1 or dimensions.y<=title_height:return
    var image:=Image.create_from_data(dimensions.x,dimensions.y,false,Image.FORMAT_RGBA8,frame[1])
    # The 3D desk rebinds its crop when the texture changes. Moving to a
    # different DPI can change the title height without resizing the client.
    if dimensions!=pixel_size or not live_texture or texture_title_height!=title_height:
        pixel_size=dimensions
        texture_title_height=title_height
        live_texture=ImageTexture.create_from_image(image)
        _apply_regions()
        U.clear(content)
        _label()
    else:
        live_texture.update(image)
    presented+=1
    if state=="docked":_remember()

func _pointer(event:InputEvent,part:TextureRect):
    if not live_texture or not pending or state!="docked" or not part.visible:return
    if not event is InputEventMouse:return
    var code:=0
    if event is InputEventMouseButton:
        code=event.button_index
        if code in [4,5,6,7] and not event.pressed:return
        if not event.pressed:code=-code
        elif event.double_click and code<=3:code+=10
    elif not event is InputEventMouseMotion:return
    var keys:=(4 if event.shift_pressed else 0)|(8 if event.ctrl_pressed else 0)
    if event.button_mask&MOUSE_BUTTON_MASK_LEFT or code in [1,11]:keys|=1
    if event.button_mask&MOUSE_BUTTON_MASK_RIGHT or code in [2,12]:keys|=2
    if event.button_mask&MOUSE_BUTTON_MASK_MIDDLE or code in [3,13]:keys|=16
    # Godot delivers a drag to its initial target, even when the pointer
    # crosses into the other region. Resolve that crossing before mapping.
    var local:Vector2=event.position
    var target:=part
    if not Rect2(Vector2.ZERO,part.size).has_point(local):
        var absolute:=part.global_position+local
        var other:=surface if part==title_strip else title_strip
        if other.visible and other.get_global_rect().has_point(absolute):
            target=other
            local=absolute-other.global_position
    var source:=Vector2i(title_width,title_height) if target==title_strip else Vector2i(pixel_size.x,pixel_size.y-title_height)
    if target.size.x<=0. or target.size.y<=0. or source.x<=0 or source.y<=0:return
    var point:=Vector2i((local*Vector2(source)/target.size).floor()).clamp(Vector2i.ZERO,source-Vector2i.ONE)
    if target==surface:point.y+=title_height
    db.native.app_pointer(code,point,keys)
    part.accept_event()
