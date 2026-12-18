extends CanvasLayer
const U=preload("res://ui/paint.gd")
const Art=U.Art
const Ink=U.Ink
const Desktop=preload("res://ui/desktop_apps.gd")
const Apps=preload("res://desktop/linux_apps.gd")
const APPS=[
    ["work","Corners","projects"],["browser","Browser","browser"],["agent","Codex","codex"],
    ["editor","Code","editor"],["devices","Devices","devices"],["find","Locate","search"],
    ["bag","Pockets","bag"],["camera","Camera","camera"],["album","Album","album"],
    ["build","Build","build"],["style","Outfits","style"],["settings","Settings","settings"]
]
var app
var db
var screen:Control
var play:Control
var action:Control
var overlay:Control
var floating:Control
var notices:Control
var shade:ColorRect
var clock:VBoxContainer
var stamp:Label
var date:Label
var corner:Label
var quickbar:HBoxContainer
var status_text:Label
var task_bar:Button
var info:PanelContainer
var info_text:Label
var instruction:PanelContainer
var instruction_text:Label
var prompt_label:Label
var caller:Button
var pocket_btn:Button
var phone_btn:Button
var visor_btn:Button
var shortcuts := preload("res://ui/hud_shortcuts.gd").new()
var _keycaps := {}
var clipboard:Control
var _ticks:=0.
var quick:Array=[]
var current:=""
var highlight:=""
var toast_node:Control
var fade:ColorRect
var age:=0.
var legend:Control
var first_hint:HBoxContainer
var item_hint:HBoxContainer
var first_input:=false
var hint_time:=0.
var has_job:=false
var _clock_stamp:=""
var _hovered:=""
var phone_time:Label
var phone_status:Label
var phone_tasks:Button
var current_hint:Label
var badge_clock:Control

func setup(controller):
    app=controller
    db=app.db
    layer=10
    screen=U.layer(self)
    screen.theme=U.theme()
    play=U.layer(screen)
    action=U.layer(screen)
    overlay=U.layer(screen)
    floating=U.layer(screen)
    if app.feeds.nested:
        # Messages stay visible over live apps, even when Focus mutes the
        # game mixer. No part of a notification can block a window click.
        var updates=CanvasLayer.new()
        updates.layer=29
        add_child(updates)
        notices=U.layer(updates)
        notices.theme=screen.theme
        notices.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_DISABLED
    else:
        notices=U.layer(screen)
    _hud()
    fade=ColorRect.new()
    fade.color=U.DARK
    fade.mouse_filter=Control.MOUSE_FILTER_IGNORE
    fade.modulate.a=0.
    screen.add_child(fade)
    U.fill(fade)
    db.changed.connect(_on_items)
    app.service.notice.connect(toast)
    app.service.agent_changed.connect(agent_status)
    agent_status(db.active)
    refresh_bar()

func badge(id:String)->Texture2D:
    if Apps.uses_native_icon(id):
        var native := Apps.native_icon(id)
        return native if native else Ink.line("folder" if id=="nautilus" else "grid",U.PINE)
    var path="res://badges/"+id+".svg"
    return load(path) if ResourceLoader.exists(path) else Ink.line(id,U.PINE)

func _style_shortcut(c:Button,bg:Color,r:int):
    c.add_theme_stylebox_override("normal",U.plate(bg,r))
    c.add_theme_stylebox_override("hover",U.plate(bg.lightened(.082) if bg!=U.PAPER else Color("ffedb5"),r,0,0,0,U.WHITE,2))

func _shortcut(row:Control,app_id:String,key_text:String,action:Callable,tip:String)->Button:
    var b=U.button(row,"",action,U.PAPER,U.INK,"",69,0,26)
    b.custom_minimum_size.x=69
    b.tooltip_text=tip
    _style_shortcut(b,U.PAPER,27)
    var pic=U.texture(b,badge(app_id),50)
    U.anchor(pic,Control.PRESET_CENTER,Vector2(50,50),Vector2(-1,-2))
    if key_text:
        var keycap=U.key(b,key_text,U.DARK,U.WHITE)
        keycap.name="Hotkey"
        U.anchor(keycap,Control.PRESET_BOTTOM_RIGHT,Vector2(26,25),Vector2(6,6))
    return b

func key_hint(id:String,fallback:String)->String:
    if app.monitors.workspace: return app.monitors.workspace.keys.hint(id,fallback)
    return fallback

func refresh_keys():
    if not app.monitors.workspace or not app.monitors.workspace.keys.bindings:return
    var phone:=key_hint("phone","Tab")
    var chip:Control=phone_btn.get_node("Hotkey")
    chip.visible=phone.length() in [1,2,3,4]
    chip.get_child(0).text=phone
    phone_btn.tooltip_text="Open your phone    "+phone
    for id in ["interact","bag","walk_forward"]:
        var cap:Control=_keycaps[id]
        var words:=key_hint(id,"")
        if id=="walk_forward":
            words=""
            for dir in ["forward","left","backward","right"]:
                words+=key_hint("walk_"+dir,"")
        cap.visible=not words.is_empty() and words.length()<=12
        cap.get_child(0).text=words
    if app.modules.has("watch"):app.modules.watch.refresh_key()
    refresh_bar()

func pocket_rect(margin:=6.) -> Rect2:
    if not is_instance_valid(pocket_btn) or not pocket_btn.is_visible_in_tree():return Rect2()
    return pocket_btn.get_global_rect().grow(margin)

func refresh_visor():
    if not is_instance_valid(visor_btn):return
    var on:bool=app.stage.player.visor_equipped
    visor_btn.accessibility_name=("Take off the VR headset" if on else "Wear the VR headset to see 3D apps")+"    "+key_hint("visor","V")
    visor_btn.tooltip_text=visor_btn.accessibility_name+shortcuts.EDIT_HINT
    _style_shortcut(visor_btn,U.MINT if on else U.PAPER,27 if visor_btn.custom_minimum_size.x>53 else 20)

func _hud():
    var left=U.row(play,18)
    U.anchor(left,Control.PRESET_TOP_LEFT,Vector2(440,74),Vector2(35,30))
    phone_btn=_shortcut(left,"phone","Tab",app.open.bind("phone"),"Open your phone")
    var work=U.button(left,"",app.open.bind("projects"),U.PAPER,U.PINE,"",54,0,27)
    work.custom_minimum_size=Vector2(252,54)
    work.tooltip_text="Switch work corners   M\nResume this corner   Ctrl + Space"
    _style_shortcut(work,U.PAPER,27)
    var body=U.row(work,10)
    U.fill(body,9)
    body.mouse_filter=Control.MOUSE_FILTER_IGNORE
    U.glyph(body,"work",29,U.PINE)
    corner=U.trim(U.txt(body,"Seaside Studio",20,U.INK,880),136.)
    U.glyph(body,"down",20,U.PINE)
    shortcuts.setup(app)
    task_bar=U.button(play,"",_follow_tasks,U.DARK,U.WHITE,"",52,0,24)
    U.anchor(task_bar,Control.PRESET_TOP_LEFT,Vector2(301,52),Vector2(34,124))
    _style_shortcut(task_bar,U.DARK,25)
    var task_row=U.row(task_bar,10)
    U.fill(task_row,9)
    U.texture(task_row,Art.icon("otter"),35)
    status_text=U.trim(U.txt(task_row,"Codex",18,U.PAPER,840))
    U.glyph(task_row,"right",17,U.MINT)
    clock=U.col(play,-5)
    U.anchor(clock,Control.PRESET_BOTTOM_LEFT,Vector2(274,106),Vector2(38,-31))
    var top=U.row(clock,12)
    stamp=U.over_world(U.txt(top,"",45,U.WHITE,950),3)
    badge_clock=U.glyph(top,"sun",35,U.SUN)
    date=U.over_world(U.txt(clock,"",20,U.WHITE,840))
    quickbar=U.row(play,13,BoxContainer.ALIGNMENT_CENTER)
    U.anchor(quickbar,Control.PRESET_CENTER_BOTTOM,Vector2(600,92),Vector2(0,-23))
    legend=U.sheet(play,Color("183c3bdb"),22,16,9)
    legend.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var keys=U.row(legend,9,BoxContainer.ALIGNMENT_CENTER)
    first_hint=keys
    _keycaps.walk_forward=U.key(keys,"WASD")
    U.txt(keys,"Walk",16,U.WHITE)
    U.gap(keys,4)
    U.key(keys,"Right drag")
    U.txt(keys,"Orbit",16,U.WHITE)
    U.gap(keys,4)
    U.key(keys,"Wheel")
    U.txt(keys,"Zoom",16,U.WHITE)
    item_hint=U.row(legend,9,BoxContainer.ALIGNMENT_CENTER)
    U.key(item_hint,"Click")
    U.txt(item_hint,"Walk or use",16,U.WHITE)
    U.gap(item_hint,4)
    U.key(item_hint,"Drag")
    U.txt(item_hint,"Move small items",16,U.WHITE)
    U.gap(item_hint,4)
    _keycaps.bag=U.key(item_hint,"I")
    U.txt(item_hint,"Pockets",16,U.WHITE)
    var bounds:=legend.get_combined_minimum_size().max(Vector2(0,42))
    item_hint.visible=false
    U.anchor(legend,Control.PRESET_CENTER_TOP,bounds,Vector2(0,38))
    legend.visible=not db.settings.get("intro",false)
    info=U.sheet(play,Color("144744f2"),20,13,7)
    info.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var panel=U.row(info,9)
    _keycaps.interact=U.key(panel,"E")
    info_text=U.txt(panel,"Use",18,U.WHITE,860)
    info.visible=false
    caller=U.button(play,"",app.use_hover,U.PAPER,U.INK,"",48,0,24)
    _style_shortcut(caller,U.PAPER,24)
    var line=U.row(caller,9)
    U.fill(line,9)
    U.glyph(line,"right",21,U.PINE)
    prompt_label=U.trim(U.txt(line,"",18,U.INK,860))
    caller.visible=false
    instruction=U.sheet(notices,U.DARK,18,14,8)
    U.anchor(instruction,Control.PRESET_CENTER_TOP,Vector2(0,42),Vector2(0,111))
    instruction_text=U.txt(instruction,"",17,U.WHITE,840)
    instruction.visible=false
    _clock()

func _clock():
    var now=Time.get_datetime_dict_from_system()
    var key="%02d:%02d"%[now.hour,now.minute]
    if key==_clock_stamp:return
    _clock_stamp=key
    stamp.text=key
    var weekdays=["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
    var months=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
    date.text="%s  ·  %s %d"%[weekdays[now.weekday],months[now.month-1],now.day]
    if is_instance_valid(phone_time):phone_time.text=key

func _on_items(_ids,_keys):
    refresh_bar()

func refresh_bar():
    corner.text=db.project().name
    U.clear(quickbar)
    quick=db.pocket_bar()
    var gap:=9 if quick.size()>8 else 13
    var dim:=mini(68,floori((720.+gap)/quick.size())-gap)
    quickbar.add_theme_constant_override("separation",gap)
    U.anchor(quickbar,Control.PRESET_CENTER_BOTTOM,Vector2(720,92),Vector2(0,-23))
    for i in quick.size():
        var id:String=quick[i]
        var picked:bool=id!="" and id==db.hand
        var dot=U.button(quickbar,"",app.hotkey.bind(i),U.PAPER,U.INK,"",dim,0,dim/2)
        dot.name="PocketSlot%d"%(i+1)
        dot.custom_minimum_size.x=dim
        if id:dot.set_meta("carry_id",id)
        var hint:=key_hint("slot%d" % (i+1),str((i+1)%10))
        dot.tooltip_text=(db.title(id)+"    ·    "+hint+("\nDrag to place or store" if app.carry.portable(id) else "")) if id else "Import a file into pocket %d"%(i+1)
        dot.accessibility_name="Pocket %d   ·   "%(i+1)+(db.title(id) if id else "Empty")
        var plate:=U.plate(U.SUN if picked else Color("fff9e9f0"),dim/2,0,0,0,U.PINE if picked else Color("fffff7"),4 if picked else 3)
        dot.add_theme_stylebox_override("normal",plate)
        dot.add_theme_stylebox_override("hover",U.plate(U.SUN,dim/2,0,0,0,U.WHITE,3))
        var drawing:=U.texture(dot,Art.item(db,db.objects[id]) if id else Ink.line("plus",U.PINE),0)
        U.fill(drawing,8. if id else dim*.33)
        if hint.length() in [1,2,3]:
            var keycap=U.key(dot,hint,U.DARK if not picked else U.PINE,U.WHITE)
            U.anchor(keycap,Control.PRESET_BOTTOM_RIGHT,Vector2(21,21),Vector2(4,4))
    badge_clock.texture=Ink.line("moon" if app.stage.night>.63 else "sun",U.SUN)

func _follow_tasks():
    var jobs=app.service
    var key:String=jobs.primary_task()
    if key and jobs.question_count()==1: app.modules.studio.prompt.monitor.view_chat(key)
    elif not key or jobs.turns.size()+jobs.update_count()>1:app.open("codex_tasks")
    else:app.modules.studio.prompt.monitor.view_chat(key)

func agent_status(_project:String):
    var jobs=app.service
    var active:int=jobs.turns.size()
    var unread:int=jobs.update_count()
    has_job=active>0
    app.stage.actor_busy=has_job
    var key:String=jobs.primary_task()
    task_bar.visible=active+unread>0
    var line:=""
    var questions:int=jobs.question_count()
    if questions:
        line="Pip   ·   "+("Needs input   ·   "+db.projects[key].name if questions==1 else "%d questions waiting"%questions)
    elif active+unread>1:
        var items:=[]
        if active:items.append("%d active"%active)
        if unread:items.append("%d new"%unread)
        line="Codex   ·   "+"   ·   ".join(items)
    elif key and db.projects.has(key):
        line="Codex   ·   "+jobs.summary(key)+"   ·   "+db.projects[key].name
    if questions:
        status_text.text="Pip needs your input" if questions==1 else "%d questions for you"%questions
    elif key and active+unread==1:
        status_text.text="Pip   ·   "+jobs.summary(key)
    else:status_text.text=line
    status_text.add_theme_color_override("font_color",U.SUN if questions else U.PAPER)
    task_bar.tooltip_text=line
    if app.mode=="phone" and is_instance_valid(phone_status):
        phone_status.text=line if line else ("Apps · "+app.monitors.workspace.title(app.monitors.workspace.computer) if app.feeds.nested else db.title(db.region_of(db.area))+"   ·   "+date.text)
        phone_tasks.visible=active+unread>0

func hover(id:String,near:String,mouse:Vector2):
    if not play.visible:return
    var focus=id if id else near
    if focus.begins_with("@") and app.modules.crew.by_visitor.has(focus.substr(1)):
        var worker=app.modules.crew.by_visitor[focus.substr(1)]
        if is_instance_valid(worker.badge) and worker.badge.visible: focus=""
    if hint_time<10. and legend.visible and focus.begins_with("@") and not id:focus=""
    if not focus:
        current=""
        info.visible=false
        caller.visible=false
        return
    # The same object can change action under a still pointer, e.g. when
    # the player equips or puts away a drive above a computer.
    var short:String=app.label_for(focus)
    if short.length()>38:short=short.left(35)+"…"
    if focus!=current or info_text.text!=short:
        current=focus
        info_text.text=short
        info.reset_size()
        caller.size=Vector2(clampf(info_text.get_minimum_size().x+58.,158.,428.),48)
        prompt_label.text=short
    var p:Vector2=app.stage.screen_anchor(focus)
    info.visible=p.y>52. and p.x>0 and p.x<screen.size.x
    caller.visible=false
    if info.visible:
        info.position=Vector2(clampf(p.x-info.size.x*.5,16.,screen.size.x-info.size.x-16.),p.y-info.size.y-12.).round()
        if Rect2(info.position,info.size).has_point(mouse):info.position.y-=30.
        # Passive prop hints yield to the worker. A deliberate hover still wins.
        if not id and app.modules.crew.covers_worker(info.get_rect()):info.hide()
        if info.visible and app.monitors.wearing_visor() and app.monitors.ray_at(info.get_rect().get_center()):
            info.hide()

func tick(dt:float):
    age+=dt
    _ticks-=dt
    if legend.visible and app.feeds.nested and is_instance_valid(app.monitors.workspace.dock.menu):
        # Pause the first-run tips while a shelf menu occupies this space.
        legend.modulate.a=0.
    elif legend.visible and first_input and not app.mode and not app.busy and get_window().has_focus():
        hint_time+=dt
        first_hint.visible=hint_time<5.8
        item_hint.visible=not first_hint.visible
        legend.modulate.a=minf(smoothstep(0.,.23,absf(5.8-hint_time)),1.-smoothstep(13.,13.45,hint_time))
        if hint_time>13.45:
            legend.visible=false
            db.settings.intro=true
    elif legend.visible and not first_input:
        legend.modulate.a=1.
    if _ticks>0.:return
    _ticks=.25
    _clock()
    if has_job and not app.service.question_count():
        status_text.modulate.a=.92+.08*cos(age*4.)
    else:status_text.modulate.a=1.
    var transfer:String=app.service.active_transfer
    if transfer:
        instruction_text.text=transfer.left(62)
        instruction.reset_size()
        instruction.position.x=(screen.size.x-instruction.size.x)*.5
    instruction.visible=not transfer.is_empty()

func toast(words:String,icon:="check"):
    if is_instance_valid(toast_node):
        toast_node.free()
    toast_node=U.sheet(notices,Color("193f3dfb"),24,18,13)
    toast_node.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var content=U.row(toast_node,11)
    U.glyph(content,icon,25,U.SUN)
    var text=U.txt(content,words,19,U.WHITE,780)
    if words.length()>62:
        text.custom_minimum_size.x=612
        U.wrap(text)
    U.anchor(toast_node,Control.PRESET_CENTER_BOTTOM,Vector2.ZERO,Vector2(0,-134))
    if app.mode=="build":toast_node.position.y=screen.size.y-350.
    elif app.mode in ["browser","editor","reader"]:toast_node.position.y=0.
    elif app.mode:toast_node.position.y=screen.size.y-toast_node.size.y-14.
    U.pop(toast_node)
    var tween=toast_node.create_tween()
    tween.tween_interval(4.5 if words.length()>55 else 2.76)
    tween.tween_property(toast_node,"modulate:a",0.,.24)
    tween.tween_callback(toast_node.queue_free)

func wipe():
    if is_instance_valid(toast_node):toast_node.queue_free()
    U.clear(overlay)
    U.clear(action)
    current=""
    info.visible=false
    caller.visible=false
    play.visible=app.mode.is_empty() and not app.work_focus.active
    agent_status(db.active)

func dim(amount:=.31):
    shade=ColorRect.new()
    shade.color=Color(0.036,.122,.14,amount)
    overlay.add_child(shade)
    U.fill(shade)
    shade.gui_input.connect(func(e):
        if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed:app.back()
    )

func window(title:String,w:=628,h:=668,subtitle:="",side:=false)->VBoxContainer:
    dim()
    var shell=U.sheet(overlay,U.PAPER,34,27,22)
    if side:U.anchor(shell,Control.PRESET_CENTER_RIGHT,Vector2(w,h),Vector2(-41,0))
    else:U.anchor(shell,Control.PRESET_CENTER,Vector2(w,h))
    var content=U.col(shell,14)
    var header=U.row(content,12)
    if app.trail.size()>0:U.round_btn(header,"back","Back",app.back,43,U.FOG)
    var copy=U.col(header,0)
    U.stretch(copy)
    U.trim(U.txt(copy,title,32,U.INK,960))
    if subtitle:U.trim(U.txt(copy,subtitle,17,U.SOFT,740))
    U.round_btn(header,"close","Close    Esc",app.close_all,43,U.FOG)
    U.pop(shell,Vector2(33,0) if side else Vector2(0,14))
    return content

func _phone_app(matrix:GridContainer,icon:String,title:String,page:String,native:=""):
    var params:=Desktop.options(native) if native else {}
    var tile:=U.button(matrix,"",app.open.bind(page,params),U.CLEAR,U.PINE,"",88,0,23)
    U.stretch(tile,true)
    tile.accessibility_name=title
    tile.tooltip_text=title
    if native:
        tile.name="Phone"+Desktop.APPS[native].key
        tile.tooltip_text=Desktop.APPS[native].tip
    elif page=="browser":
        tile.name="PhoneWeb"
        tile.tooltip_text="Open "+title+"    Ctrl + L" if preload("res://desktop/platform.gd").wayland() else "Island browser for this work corner    Ctrl + L"
    elif page=="app_library":
        tile.name="PhoneApps"
        tile.tooltip_text="Mac apps and windows    F8" if OS.get_name()=="macOS" else "All installed apps    "+key_hint("all_apps","Ctrl + Alt + A")
    elif page=="editor":tile.name="PhoneCode"
    var slot:=U.col(tile,2,BoxContainer.ALIGNMENT_CENTER)
    U.fill(slot)
    U.texture(slot,badge(icon),63.).size_flags_horizontal=U.MID
    U.txt(slot,title,17,U.INK,860,HORIZONTAL_ALIGNMENT_CENTER)

func phone():
    dim(.17)
    var body=U.panel(overlay,U.DARK,65)
    U.anchor(body,Control.PRESET_CENTER_LEFT,Vector2(454,840),Vector2(86,0))
    body.mouse_filter=Control.MOUSE_FILTER_STOP
    var rim=U.panel(body,Color("48ad96"),59)
    U.fill(rim,5)
    var face=U.panel(body,Color("f9f5dc"),52)
    U.fill(face,13)
    var base=U.pad(face,27,14)
    U.fill(base)
    var contents=U.col(base,10)
    var top=U.row(contents,8)
    phone_time=U.txt(top,stamp.text,19,U.DARK,930)
    U.gap(top)
    U.round_btn(top,"wifi","Wi-Fi & Bluetooth",app.open.bind("connections"),34,U.CLEAR,U.DARK).name="PhoneConnections"
    U.glyph(top,"battery",26,U.DARK)
    var island=U.panel(body,U.DARK,18)
    U.anchor(island,Control.PRESET_CENTER_TOP,Vector2(107,30),Vector2(0,14))
    var dot=U.panel(island,Color("58968f"),7)
    U.anchor(dot,Control.PRESET_CENTER_RIGHT,Vector2(11,11),Vector2(-11,0))
    var corner_panel=U.sheet(contents,U.MINT,26,13,12)
    var workrow=U.row(corner_panel,11)
    U.texture(workrow,Art.icon("otter"),60)
    var workcol=U.col(workrow,-1)
    U.stretch(workcol)
    U.trim(U.txt(workcol,db.project().name,21,U.DARK,950))
    phone_status=U.trim(U.txt(workcol,"",15,U.PINE,800))
    phone_tasks=U.round_btn(workrow,"agent","Assistant tasks",app.open.bind("codex_tasks"),41,U.SUN,U.INK)
    agent_status(db.active)
    U.round_btn(workrow,"right","Work corners",app.open.bind("projects"),41,U.WHITE,U.PINE)
    var matrix:=U.grid(contents,3,8)
    U.stretch(matrix,true)
    for i in APPS.size():
        if i==3 and OS.get_name()=="macOS":
            _phone_app(matrix,"folder","Finder","mac_finder")
            _phone_app(matrix,"laptop","Terminal","mac_terminal")
            _phone_app(matrix,"grid","Mac apps","app_library")
            _phone_app(matrix,"claude","Claude Code","claude")
            _phone_app(matrix,"claude","Claude chats","claude_chats")
        elif i==3 and preload("res://desktop/platform.gd").wayland():
            _phone_app(matrix,"t3","T3 Code","t3","t3")
            _phone_app(matrix,"work","OpenCode","linux_agent")
            _phone_app(matrix,"claude","Claude Code","claude")
            _phone_app(matrix,"desktop_browser","All apps","app_library")
        elif i==3:
            for native:String in Desktop.APPS:
                var desktop:Dictionary=Desktop.APPS[native]
                _phone_app(matrix,desktop.badge,desktop.title,"t3",native)
        var entry:Array=APPS[i]
        if (app.feeds.nested or OS.get_name()=="macOS") and entry[2]=="codex":
            _phone_app(matrix,"agent","Pip chat","pip_chat")
        elif app.feeds.nested and entry[2]=="search":
            _phone_app(matrix,"find","Quick find","quick_find")
        elif preload("res://desktop/platform.gd").wayland() and entry[2]=="browser":
            var web: String = app.monitors.workspace.browser(app.monitors.workspace.computer)
            _phone_app(matrix,"chrome" if web=="chrome" else "browser",Apps.choice(web)[1],"browser")
        elif preload("res://desktop/platform.gd").wayland() and entry[2]=="editor":
            _phone_app(matrix,"editor","Mousepad","editor")
        else:
            _phone_app(matrix,entry[0],entry[1],entry[2])
    app.modules.tuner.phone_strip(contents)
    var tray=U.row(contents,7)
    U.round_btn(tray,"note","Now playing",app.open.bind("media"),49,Color("ece5d2"))
    U.stretch(U.button(tray,"Islands",app.open.bind("islands"),Color("ece5d2"),U.INK,"location",51,9,19,16))
    U.stretch(U.button(tray,"Meetings",app.open.bind("meetings"),Color("ece5d2"),U.INK,"board",51,9,19,16)).name="Meetings"
    U.round_btn(tray,"help","Guide",app.open.bind("help"),49,Color("ece5d2"))
    var swipe=U.button(contents,"",app.close_all,U.CLEAR,U.INK,"",28,0)
    var line=U.panel(swipe,U.DARK,5)
    U.anchor(line,Control.PRESET_CENTER,Vector2(122,7))
    var close=U.round_btn(overlay,"close","Close phone · Tab",app.close_all,52,U.PAPER,U.INK)
    U.anchor(close,Control.PRESET_CENTER_LEFT,Vector2(52,52),Vector2(565,-356))
    U.pop(body,Vector2(-74.,9.),.27)


