extends CanvasLayer
const U=preload("res://ui/paint.gd")
const Config=U.Config
const Art=U.Art
const Ink=U.Ink
const Apps=preload("res://desktop/linux_apps.gd")
const Tutorial := preload("res://ui/tutorial.gd")
const Motion := preload("res://ui/hud_motion.gd")
const PLAY_TRANSITION_LAYER := 17 # Above desktop windows and below the launcher.
var EDGE_MARGIN: float:
    get: return U.px(U.XL)
var SHORTCUT_GAP: int:
    get: return U.px(U.SM)
const CORNER_SURFACE := &"hud.corner_background"
var app
var db
var screen:Control
var play:Control
var play_world: Control
var play_top: Control
var play_bottom: Control
var play_motion: Motion
var _play_hints: Control
var _play_canvas: CanvasLayer
var _play_tween: Tween
var _play_target := true
var _left: HBoxContainer
var _dock_bounds := Rect2()
var _dock_top := true
var action:Control
var overlay:Control
var _window_panel: Control
var _window_entry: Tween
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
var corner_btn:Button
var tutorial: Tutorial
var handset := preload("res://ui/phone.gd").new()
var shortcuts := preload("res://ui/hud_shortcuts.gd").new()
var widgets := preload("res://ui/hud_widgets.gd").new()
var _keycaps := {}
var clipboard:Control
var _ticks:=0.
var quick:Array=[]
var current:=""
var highlight:=""
var toast_node:Control
var fade:ColorRect
var age:=0.
var has_job:=false
var _clock_stamp:=""
var _hovered:=""
var current_hint:Label
var badge_clock:Control

func setup(controller):
    app=controller
    db=app.db
    layer=10
    screen=U.layer(self)
    screen.theme=U.theme()
    U.watch_appearance(self)
    _play_canvas=CanvasLayer.new()
    _play_canvas.layer=layer-1
    screen.add_child(_play_canvas)
    visibility_changed.connect(func(): _play_canvas.visible=visible)
    play=U.layer(_play_canvas)
    play.theme=screen.theme
    play_world=U.layer(play)
    play_top=U.layer(play)
    play_bottom=U.layer(play)
    _play_hints=U.layer(play)
    play_motion=Motion.new(play,play_top,play_bottom,[play_world,_play_hints])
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
    U.bind_color(fade,^"color",&"hud.transition_cover")
    fade.mouse_filter=Control.MOUSE_FILTER_IGNORE
    fade.modulate.a=0.
    screen.add_child(fade)
    U.fill(fade)
    db.changed.connect(_on_items)
    app.service.notice.connect(toast)
    app.service.agent_changed.connect(agent_status)
    Config.watch(self,["ui.hud","ui.sizing",U.METRICS],_refresh_hud_layout)
    agent_status(db.active)
    refresh_bar()

func badge(id:String,center_glyph:=false)->Texture2D:
    if Apps.uses_native_icon(id):
        var texture := Apps.icon(id)
        return texture if texture else U.glyph_texture(Apps.icon_fallback(id),U.PINE,false,center_glyph)
    var path="res://badges/"+id+".svg"
    return U.badge_texture(path) if ResourceLoader.exists(path) else U.glyph_texture(id,U.PINE,false,center_glyph)

func _style_shortcut(c: Button, bg: Variant, radius: Variant, hover: Variant = &"hud.shortcut_hover") -> void:
    U.style_button(c, bg, U.INK, radius)
    c.add_theme_stylebox_override("hover", U.plate(hover, radius, 0, 0, 0, &"hud.shortcut_hover_border", U.FOCUS))
    c.add_theme_stylebox_override("focus", U.focus_ring(radius))

func shortcut_side(top := true, compact := false) -> int:
    var base: int
    if not top: base = Config.integer("ui.hud","bottom_shortcut_size_px",53,34,88)
    elif compact: base = Config.integer("ui.hud","compact_shortcut_size_px",40,34,70)
    else: base = Config.integer("ui.hud","large_shortcut_size_px",44,36,88)
    return roundi(base * shortcuts.icon_scale())

func _shortcut(row:Control,app_id:String,key_text:String,action:Callable,tip:String,top:=true,compact:=false)->Button:
    var has_custom_art := Apps.uses_native_icon(app_id) and Apps.custom_icon(app_id) != null
    var bare: bool = has_custom_art and not shortcuts.appearance.custom_icon_circles
    var radius: Variant = U.R_SMALL if not has_custom_art else roundi(U.control_size(shortcut_side(top,compact)) * .5)
    var b=U.button(row,"",action,U.PAPER,U.INK,"",0,0,radius)
    b.tooltip_text=tip
    b.accessibility_name=tip
    if bare:
        var clear := U.plate(U.CLEAR,0)
        for state in ["normal","hover","pressed","hover_pressed","disabled"]:
            b.add_theme_stylebox_override(state,clear)
        b.add_theme_stylebox_override("focus",U.focus_ring(U.R_TRACK))
    else:
        _style_shortcut(b,U.PAPER,radius)
    var pic=U.texture(b,null,0)
    U.bind_appearance(pic,^"texture",badge.bind(app_id,true))
    pic.name="ShortcutIcon"
    _size_shortcut(b,top,compact,bare)
    if key_text and not bare:
        var keycap=U.sheet(b,U.DARK,U.R_TRACK,U.XS,U.HAIR)
        keycap.mouse_filter=Control.MOUSE_FILTER_IGNORE
        U.txt(keycap,key_text,U.MICRO,U.WHITE,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        keycap.name="Hotkey"
        U.anchor(keycap,Control.PRESET_BOTTOM_RIGHT,Vector2.ZERO,Vector2(3,3))
    return b

func _size_shortcut(button: Button, top := true, compact := false, bare := false) -> void:
    var side := U.control_size(shortcut_side(top,compact))
    var artwork: int
    if not top: artwork = Config.integer("ui.hud","bottom_shortcut_icon_size_px",40,20,80)
    elif compact: artwork = Config.integer("ui.hud","compact_shortcut_icon_size_px",28,20,62)
    else: artwork = Config.integer("ui.hud","large_shortcut_icon_size_px",31,24,80)
    var icon_size := side if bare else minf(side - 8.,artwork * shortcuts.icon_scale())
    button.custom_minimum_size = Vector2.ONE * side
    var picture: TextureRect = button.get_node("ShortcutIcon")
    picture.custom_minimum_size = Vector2.ONE * icon_size
    U.anchor(picture,Control.PRESET_CENTER,picture.custom_minimum_size)

func _refresh_hud_layout() -> void:
    _size_shortcut(phone_btn)
    if not shortcuts.pins.is_empty(): shortcuts.rebuild()
    refresh_bar()

func reserve_dock(bounds: Rect2, top: bool) -> void:
    if _dock_bounds == bounds and _dock_top == top: return
    _dock_bounds = bounds
    _dock_top = top
    shortcuts.relayout.call_deferred()
    arrange_hud()

func dock_clearance() -> float:
    if not _dock_bounds.has_area(): return 0.
    return _dock_bounds.end.y if _dock_top else play.size.y - _dock_bounds.position.y

func shortcut_space(top: bool, margin: float, above_pockets := false) -> Rect2:
    var left := margin
    var edge := margin
    var safe_height := play.size.y * .5
    if top:
        if _left.visible: left = maxf(left,_left.get_rect().end.x + SHORTCUT_GAP)
        if _dock_top: safe_height -= dock_clearance()
        # Leave room for the frame counter below the top stack.
        safe_height -= 33.
    else:
        if quickbar.visible:
            if above_pockets: edge = maxf(edge,play.size.y - quickbar.position.y + SHORTCUT_GAP)
            else: left = maxf(left,quickbar.get_rect().end.x + SHORTCUT_GAP)
        if above_pockets and clock.visible: edge = maxf(edge,play.size.y - clock.position.y + SHORTCUT_GAP)
        if widgets.visible: left = maxf(left,widgets.get_rect().end.x + SHORTCUT_GAP)
        if not _dock_top: safe_height -= maxf(0.,dock_clearance() - 11.)
    var extent := Vector2(maxf(1.,play.size.x - margin - left),maxf(1.,safe_height - edge))
    var y := edge if top else play.size.y - edge - extent.y
    return Rect2(Vector2(left,y),extent)

func arrange_hud() -> void:
    var top := 0.
    var bottom := 0.
    if _dock_bounds.has_area():
        if _dock_top:
            for child: Control in play_top.get_children():
                if not child.visible or not child.get_rect().grow(6.).intersects(_dock_bounds): continue
                top = maxf(top, _dock_bounds.end.y + 6. - child.position.y)
        else:
            bottom = maxf(0., dock_clearance() - 11.)
    # A centred dock can share the edge with corner controls when their bounds allow it.
    play_motion.reserve_edges(Vector2(top,bottom))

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
    phone_btn.accessibility_name=phone_btn.tooltip_text
    var cap: Control = _keycaps.interact
    var words := key_hint("interact","")
    cap.visible = not words.is_empty() and words.length() <= 12
    cap.get_child(0).text = words
    app.plugins.call_hook(&"hud_keys_changed")
    refresh_bar()

func pocket_rect(margin:=6.) -> Rect2:
    if not is_instance_valid(pocket_btn) or not pocket_btn.is_visible_in_tree():return Rect2()
    return pocket_btn.get_global_rect().grow(margin)

func quick_slot(index: int) -> Button:
    return quickbar.get_child(index).get_child(0)

func _hud():
    _left=U.row(play_top,U.SM)
    phone_btn=_shortcut(play_motion.slot(_left),"phone","Tab",app.open.bind("phone"),"Open your phone")
    var work=U.button(play_motion.slot(_left),"",app.open.bind("projects"),CORNER_SURFACE,U.PINE,"",U.DENSE,0)
    corner_btn=work
    _style_shortcut(work,CORNER_SURFACE,U.R_SMALL)
    var body=U.row(work,U.SNUG)
    U.fill(body,U.SM)
    U.glyph(body,"work",U.ICON_SM,U.PINE)
    corner=U.trim(U.txt(body,"",U.CAPTION))
    U.glyph(body,"down",U.ICON_XS,U.PINE)
    _left.minimum_size_changed.connect(_place_left)
    _place_left()
    shortcuts.setup(app)
    task_bar=U.button(play_top,"",_follow_tasks,U.DARK,U.WHITE,"",U.LARGE,0,U.R_GROUP)
    U.anchor(task_bar,Control.PRESET_TOP_LEFT,Vector2(301,52),Vector2(EDGE_MARGIN,91))
    _style_shortcut(task_bar,U.DARK,U.R_GROUP,&"hud.shortcut_task_hover")
    var task_row=U.row(task_bar,U.GAP)
    U.fill(task_row,U.SM)
    U.texture(task_row,Art.icon("otter"),U.ICON_XL)
    status_text=U.trim(U.txt(task_row,"Codex",U.BODY,U.PAPER))
    U.glyph(task_row,"right",U.ICON_SM,U.MINT)
    clock=U.col(play_bottom,U.TIGHT)
    U.anchor(clock,Control.PRESET_BOTTOM_LEFT,Vector2(274,106),Vector2(38,-31))
    var top=U.row(clock)
    stamp=U.over_world(U.txt(top,"",U.CLOCK,U.WHITE,U.HEAVY),U.SELECT)
    badge_clock=U.glyph(top,"sun",U.ICON_XL,U.SUN)
    date=U.over_world(U.txt(clock,"",U.LEAD,U.WHITE))
    play_bottom.add_child(widgets)
    widgets.setup(self)
    quickbar=U.row(play_bottom,U.MD,BoxContainer.ALIGNMENT_CENTER)
    U.anchor(quickbar,Control.PRESET_CENTER_BOTTOM,Vector2(600,92),Vector2(0,-23))
    quickbar.resized.connect(func(): shortcuts.relayout.call_deferred())
    info=U.sheet(_play_hints,&"hud.hint_background",U.R_CARD,U.MD,U.SNUG)
    info.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var panel=U.row(info,U.SM)
    _keycaps.interact=U.key(panel,"E")
    info_text=U.txt(panel,"Use",U.BODY,U.WHITE,U.HEAVY)
    info.visible=false
    caller=U.button(_play_hints,"",app.use_hover,U.PAPER,U.INK,"",U.LARGE,0,U.R_GROUP)
    _style_shortcut(caller,U.PAPER,U.R_GROUP)
    var line=U.row(caller,U.SM)
    U.fill(line,U.SM)
    U.glyph(line,"right",U.ICON_MD,U.PINE)
    prompt_label=U.trim(U.txt(line,"",U.BODY,U.INK,U.HEAVY))
    caller.visible=false
    instruction=U.sheet(notices,U.DARK,U.R_CONTROL,U.MD,U.SM)
    U.anchor(instruction,Control.PRESET_CENTER_TOP,Vector2(0,42),Vector2(0,111))
    instruction_text=U.txt(instruction,"",U.SMALL,U.WHITE)
    instruction.visible=false
    _clock()

func _place_left() -> void:
    U.anchor(_left,Control.PRESET_TOP_LEFT,Vector2.ZERO,Vector2.ONE * EDGE_MARGIN)
    shortcuts.relayout.call_deferred()
    arrange_hud()

func set_play_visible(on: bool, animate := false) -> void:
    if animate and _play_target == on: return
    _play_target = on
    var reversing := _play_tween != null
    if _play_tween: _play_tween.kill()
    var target := 0. if on else 1.
    var values := Motion.preferences(db.settings.get("hud_animation"))
    if not animate or values.style == "instant" or is_equal_approx(play_motion.phase, target):
        _finish_play_transition()
        return

    # Let the window take input as soon as it opens, including under the moving HUD.
    play.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    play.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    if not on: _play_canvas.layer = PLAY_TRANSITION_LAYER
    # Keep the existing stagger distribution when reversing a partial transition.
    if not reversing: play_motion.begin(values, on)
    play.show()
    play_motion.pose(play_motion.phase)
    var duration := Motion.seconds(values, on) * absf(target - play_motion.phase)
    _play_tween = create_tween().set_ignore_time_scale(true)
    _play_tween.tween_method(play_motion.pose, play_motion.phase, target, duration)
    _play_tween.tween_callback(_finish_play_transition)

func _finish_play_transition() -> void:
    _play_tween = null
    _play_canvas.layer = layer - 1
    play.visible = _play_target
    play_motion.settle(0. if _play_target else 1.)
    play.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
    play.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED

func teaching() -> bool:
    return is_instance_valid(tutorial) and tutorial.active()

func start_tutorial() -> void:
    var step := int(db.settings.get("tutorial_step", Tutorial.Step.DONE))
    if step < 0 or step >= Tutorial.Step.DONE: return
    tutorial = Tutorial.new()
    screen.add_child(tutorial)
    tutorial.setup(app, step)
    reveal_hud()

func reveal_hud() -> void:
    var step: int = tutorial.step if teaching() else Tutorial.Step.DONE
    _reveal(quickbar, step >= Tutorial.Step.POCKETS)
    _reveal(phone_btn, step >= Tutorial.Step.PHONE)
    _reveal(corner_btn, step >= Tutorial.Step.CORNERS)
    refresh_clock()
    agent_status(db.active)
    arrange_hud()

func refresh_clock() -> void:
    var show_clock := not teaching() or tutorial.step >= Tutorial.Step.PHONE
    var replaced: bool = true in app.plugins.call_hook(&"hud_clock",[show_clock])
    _reveal(clock,show_clock and not replaced)
    widgets.reflow()

func _reveal(control: Control, on: bool) -> void:
    if control.get_parent() is Motion.Slot: control.get_parent().visible = on
    if control.visible == on: return
    control.visible = on
    if on:
        var duration := U.seconds(.24)
        control.modulate.a = 0. if duration > 0. else 1.
        if duration > 0.: control.create_tween().tween_property(control,"modulate:a",1.,duration)

func _clock():
    var now=Time.get_datetime_dict_from_system()
    var key="%02d:%02d"%[now.hour,now.minute]
    if key==_clock_stamp:return
    _clock_stamp=key
    stamp.text=key
    var weekdays=["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
    var months=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
    date.text="%s  ·  %s %d"%[weekdays[now.weekday],months[now.month-1],now.day]
    handset.update_clock()

func _on_items(_ids,_keys):
    refresh_bar()

func refresh_bar():
    corner.text=db.project().name
    var body: HBoxContainer=corner.get_parent()
    var label_width := corner.get_theme_font("font").get_string_size(corner.text,HORIZONTAL_ALIGNMENT_LEFT,-1,
        corner.get_theme_font_size("font_size")).x
    corner_btn.custom_minimum_size.x=ceilf(clampf(label_width,26.,100.)+body.get_combined_minimum_size().x+16.)
    corner_btn.accessibility_name="Switch work corners    ·    "+corner.text
    corner_btn.tooltip_text=corner_btn.accessibility_name+"   M\nResume this corner   Ctrl + Space"
    U.clear(quickbar)
    quick=db.pocket_bar()
    var gap := Config.integer("ui.hud","quickbar_dense_gap_px",9,0,20) if quick.size()>8 else Config.integer("ui.hud","quickbar_gap_px",13,0,24)
    var extent := Config.integer("ui.hud","quickbar_width_px",720,560,840)
    var dim := mini(Config.integer("ui.hud","quickbar_slot_size_px",68,42,88),floori(float(extent+gap)/maxi(quick.size(),1))-gap)
    quickbar.add_theme_constant_override("separation",gap)
    U.anchor(quickbar,Control.PRESET_CENTER_BOTTOM,Vector2(extent,92),Vector2(0,-23))
    for i in quick.size():
        var id:String=quick[i]
        var picked:bool=id!="" and id==db.hand
        var dot=U.button(play_motion.slot(quickbar),"",app.hotkey.bind(i),U.PAPER,U.INK,"",dim,0,dim/2)
        dot.name="PocketSlot%d"%(i+1)
        dot.custom_minimum_size.x=dim
        if id:dot.set_meta("carry_id",id)
        var hint:=key_hint("slot%d" % (i+1),str((i+1)%10))
        dot.tooltip_text=(db.title(id)+"    ·    "+hint+("\nDrag to place or store" if app.carry.portable(id) else "")) if id else "Import a file into pocket %d"%(i+1)
        dot.accessibility_name="Pocket %d   ·   "%(i+1)+(db.title(id) if id else "Empty")
        _style_pocket(dot,dim / 2,picked)
        var drawing:=U.texture(dot,Art.item(db,db.objects[id]) if id else null,0)
        if not id: U.glyph_icon(drawing,"plus",&"hud.quickbar_icon")
        var inset := Config.number("ui.hud","quickbar_icon_padding_px",8.,0.,18.) if id else dim*.33
        U.fill(drawing,inset)
        if hint.length() in [1,2,3]:
            var keycap=U.key(dot,hint,U.DARK if not picked else U.PINE,U.WHITE)
            keycap.name = "Hotkey"
            U.anchor(keycap,Control.PRESET_BOTTOM_RIGHT,Vector2.ZERO,Vector2.ONE * U.px(U.XS))
    U.glyph_icon(badge_clock,"moon" if app.stage.night>.63 else "sun",U.SUN)

func _style_pocket(button: Button, radius: int, selected: bool) -> void:
    var fill := &"hud.quickbar_selected_background" if selected else &"hud.quickbar_empty_background"
    var edge := &"hud.quickbar_selected_border" if selected else &"hud.quickbar_empty_border"
    var ring := U.RIM if selected else U.SELECT
    var resting := U.plate(fill,radius,0,0,0,edge,ring)
    button.add_theme_stylebox_override("normal",resting)
    button.add_theme_stylebox_override("disabled",resting)
    button.add_theme_stylebox_override("hover",U.plate(&"hud.quickbar_hover_background",radius,0,0,0,
        &"hud.quickbar_hover_border",ring))
    var pressed := U.plate(&"hud.quickbar_pressed_background",radius,0,0,0,&"hud.quickbar_hover_border",ring)
    button.add_theme_stylebox_override("pressed",pressed)
    button.add_theme_stylebox_override("hover_pressed",pressed)
    button.add_theme_stylebox_override("focus",U.focus_ring(radius,&"hud.quickbar_hover_border"))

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
    task_bar.visible=active+unread>0 and not teaching()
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
    U.font_color(status_text,U.SUN if questions else U.PAPER)
    task_bar.tooltip_text=line
    handset.update_tasks(line, active + unread)

func hover(id:String,near:String,mouse:Vector2):
    if not play.visible:return
    var focus="" if teaching() else (id if id else near)
    if focus.begins_with("@") and app.modules.crew.by_visitor.has(focus.substr(1)):
        var worker=app.modules.crew.by_visitor[focus.substr(1)]
        if is_instance_valid(worker.badge) and worker.badge.visible: focus=""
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
    handset.tick(dt)
    age+=dt
    _ticks-=dt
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
    handset.notice(words, icon)
    if is_instance_valid(toast_node):
        toast_node.free()
    toast_node=U.sheet(notices,&"hud.toast_background",U.R_GROUP,U.LG,U.MD)
    toast_node.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var content=U.row(toast_node,U.GAP)
    U.glyph(content,icon,U.ICON,U.SUN)
    var text=U.txt(content,words,U.BODY,U.WHITE)
    if words.length()>62:
        text.custom_minimum_size.x=612
        U.wrap(text)
    U.anchor(toast_node,Control.PRESET_CENTER_BOTTOM,Vector2.ZERO,Vector2(0,-134))
    if app.mode=="build":toast_node.position.y=screen.size.y-350.
    elif app.mode in ["browser","editor","reader"]:toast_node.position.y=0.
    elif app.mode:toast_node.position.y=screen.size.y-toast_node.size.y-14.
    U.pop(toast_node)
    var tween=toast_node.create_tween()
    var dwell := Config.number("ui.motion","long_toast_seconds",4.5,.2,30.) if words.length()>55 else Config.number("ui.motion","toast_seconds",2.76,.2,30.)
    var fade_time := U.seconds(Config.number("ui.motion","toast_fade_seconds",.24,0.,2.))
    tween.tween_interval(dwell)
    if fade_time > 0.: tween.tween_property(toast_node,"modulate:a",0.,fade_time)
    tween.tween_callback(toast_node.queue_free)

func wipe():
    handset.leave()
    if _window_entry: _window_entry.kill()
    _window_entry = null
    _window_panel = null
    overlay.modulate.a = 1.
    if is_instance_valid(toast_node):toast_node.queue_free()
    U.clear(overlay)
    U.clear(action)
    current=""
    info.visible=false
    caller.visible=false
    set_play_visible(app.mode.is_empty() and not app.work_focus.active and not app.monitors.is_focused())
    agent_status(db.active)

func set_window_panel(panel: Control) -> void:
    _window_panel = panel

func animate_page(from_island: bool) -> void:
    if overlay.get_child_count() > 0:
        var surface := _window_panel if _window_panel and not from_island else overlay
        _window_entry = open_popup(surface,_window_panel)

func open_popup(surface: Control, panel: Control = null) -> Tween:
    return Motion.open_window(surface,db.settings.get("hud_animation"),panel)

func dim(amount:=-1.):
    shade=ColorRect.new()
    set_backdrop_opacity(amount)
    overlay.add_child(shade)
    U.fill(shade)
    shade.gui_input.connect(func(e):
        if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed:app.back()
    )

func set_backdrop_opacity(amount: float) -> void:
    if not is_instance_valid(shade): return
    var backdrop = U.config_color("ui.hud","backdrop_color",&"hud.backdrop")
    U.bind_appearance(shade,^"color",func() -> Color:
        var opacity := amount if amount >= 0. else Config.number("ui.hud","dialog_backdrop_opacity",.31,0.,1.)
        return U.color(U.alpha(backdrop,opacity)))


func window(title:String,w:=628,h:=668,subtitle:="",side:=false,group:="")->VBoxContainer:
    dim()
    var shell=U.sheet(overlay,U.scoped(group,U.PAPER),U.R_FRAME,U.XXL,U.XL)
    if side:U.anchor(shell,Control.PRESET_CENTER_RIGHT,Vector2(w,h),Vector2(-41,0))
    else:U.anchor(shell,Control.PRESET_CENTER,Vector2(w,h))
    var content=U.col(shell,U.MD)
    var header=U.row(content)
    if app.trail.size()>0:U.round_btn(header,"back","Back",app.back,U.ACTION,U.scoped(group,U.FOG),U.scoped(group,U.INK))
    var copy=U.col(header,0)
    U.stretch(copy)
    U.trim(U.txt(copy,title,U.DISPLAY,U.scoped(group,U.INK),U.HEAVY))
    if subtitle:U.trim(U.txt(copy,subtitle,U.SMALL,U.scoped(group,U.SOFT),U.REGULAR))
    U.round_btn(header,"close","Close    Esc",app.close_all,U.ACTION,U.scoped(group,U.FOG),U.scoped(group,U.INK)).name="WindowClose"
    set_window_panel(shell)
    return content

func phone():
    handset.draw(self)
