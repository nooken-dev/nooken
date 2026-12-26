extends Button
## A short diegetic caption. Show the conversation title and current action.
## Keep permission details on the device's hover target.
const U = preload("res://ui/paint.gd")
const Work = preload("res://runtime/worker_activity.gd")
const Appearance = preload("res://world/worker_appearance.gd")
const COLORS := [&"worker_tag.colors",&"worker_tag.colors_2",&"worker_tag.colors_3",&"worker_tag.colors_4"]
signal context_requested(visitor: String, at: Vector2)
var _title: Label
var _action: Label
var _badge: TextureRect
var _talk_key: PanelContainer
var _tip: Panel
var _tip_fill: StyleBoxFlat
var _last := []
var _offset := .0
var _armed := -1
var _job := 0
## The bar HUD's top row ({rect, gap, grid}) a tag beside it lines up with; empty without bars.
var bar_row := {}
var _side_tip := false
# Invisible input surfaces. The FieldKit meshes are the only visible controls.
# Project the rim into an ellipse, including the tilt and current key travel.
class KeyHit extends Button:
    var _inverse := Transform2D.IDENTITY

    func track(camera: Camera3D, cap: MeshInstance3D, radius: float, top: float) -> void:
        var point := cap.to_global(Vector3(.0,.0,top))
        var center := camera.unproject_position(point)
        var x := camera.unproject_position(point+cap.global_basis.x*radius)-center
        var y := camera.unproject_position(point+cap.global_basis.y*radius)-center
        var rim := Transform2D(x,y,Vector2.ZERO)
        visible = absf(rim.determinant())>1.
        if not visible: return
        var padding := 1.+minf(.23,3./maxf(x.length(),y.length()))
        _inverse = rim.scaled(Vector2.ONE*padding).affine_inverse()
        size = 2.*(x.abs()+y.abs())*padding
        global_position = center-size*.5

    func _has_point(at: Vector2) -> bool:
        return (_inverse*(at-size*.5)).length_squared()<=1.

var accept: KeyHit
var decline: KeyHit
var review: KeyHit
var _kit: Node3D
var _talk: Callable
var _ticket := ""
var _pressed_ticket := ""
var _pressed_job := -1

static func accent_for(work) -> StringName:
    return COLORS[work.tint] if work.palette < 0 else StringName("worker_tag.appearance_accent_%d" % work.palette)

func setup(parent: Control, visitor: String, talk: Callable) -> void:
    parent.add_child(self)
    _talk = talk.bind(visitor)
    name = "Work_"+visitor
    mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    focus_mode = Control.FOCUS_NONE
    size = Vector2(228,61)
    hide()
    visibility_changed.connect(func():
        if not is_visible_in_tree(): _disarm())
    var row := U.row(self,U.SM,BoxContainer.ALIGNMENT_CENTER)
    U.fill(row,U.GAP)
    _badge = U.glyph(row,"agent",U.ICON_LG,U.PINE)
    _talk_key = U.key(row,"E",U.DARK,U.WHITE)
    var labels := U.stretch(U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER))
    _title = U.trim(U.txt(labels,"",U.CAPTION,U.PINE,U.HEAVY))
    _title.max_lines_visible = 1
    _action = U.trim(U.txt(labels,"",U.SMALL,U.DARK,U.HEAVY))
    _tip = U.panel(self,U.WHITE,U.R_TRACK)
    _tip_fill = U.plate(U.CLEAR,U.R_TRACK,0,0,0,U.CLEAR,0,false)
    _tip.add_theme_stylebox_override("panel",_tip_fill)
    _tip.size = Vector2(13,13)
    _tip.pivot_offset = _tip.size*.5
    _tip.rotation = PI*.25
    _tip.position = Vector2(size.x/2.-6.5,size.y-9.5)
    draw.connect(_match_tip)
    gui_input.connect(func(event: InputEvent):
        if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:
            accept_event()
            context_requested.emit(visitor,event.global_position))
    button_down.connect(func():_armed=_job)
    pressed.connect(func():
        if _armed==_job and visible and not disabled: _talk.call()
        _armed = -1)

func _match_tip() -> void:
    if _last.is_empty(): return
    var state := &"normal"
    match get_draw_mode():
        DRAW_HOVER: state = &"hover"
        DRAW_PRESSED: state = &"pressed"
        DRAW_HOVER_PRESSED: state = &"hover_pressed"
        DRAW_DISABLED: state = &"disabled"
    var plate: StyleBoxFlat = get_theme_stylebox(state)
    if _tip_fill.bg_color != plate.bg_color: _tip_fill.bg_color = plate.bg_color

func refresh(work, title: String, chat_title: String, highlight: bool, can_open := true) -> void:
    var action: String = work.action
    var helper: bool = work.is_helper()
    var attention: bool = not work.aside and (work.live=="question" or work.prompt)
    var failed: bool = work.live=="failed"
    var finished: bool = work.live=="done" or failed
    var following: bool = work.follows_player()
    var minutes := ceili((work.snooze_until-Time.get_ticks_msec())/60000.) if work.snooze_until else 0
    var confirmation := str(work.confirmation.get("request",""))
    var key := [title,action,attention,highlight,work.prompt,confirmation,work.seeking,minutes,work._reached,work.live,following,work.aside,chat_title]
    key.append_array([work.model_id,work.harness,work.palette,helper,can_open,work.interaction_label])
    _job = work.job
    if _last == key: return
    _last = key
    disabled = not can_open
    mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_open else Control.CURSOR_ARROW
    _title.text = chat_title
    if helper:
        var role := "Subagent"
        if work.session.is_valid_int() and work.session.length()<=4: role += " "+work.session
        _title.text = role+" · "+chat_title if chat_title else role
    _title.visible = not _title.text.is_empty()
    _action.text = Work.label(action)
    var glyph := Work.glyph(action)
    if finished:
        _action.text = L10n.text("Done · Question") if work.prompt else Work.label(work.live)
        glyph = Work.glyph(work.live)
        # A finished agent that came to find you brings its result: E opens it to read.
        if work.seeking and can_open and not failed and not work.prompt:
            _action.text = L10n.text("See result")
            glyph = "file"
    elif attention and can_open:
        if work.interaction_label:
            _action.text = work.interaction_label
            glyph = "help"
        else:
            _action.text = L10n.text("Review permission") if work.confirmation.get("native",false) else L10n.text("Review request")
            glyph = "file"
    elif work.aside:
        _action.text = L10n.text("Snoozed · %d min")%minutes if minutes>0 else ("Settled" if work._reached else "Stepping aside")
        glyph = "moon" if minutes else "pin"
    elif following and not attention:
        _action.text = L10n.text("Following")
        glyph = "person"
    _talk_key.visible = highlight and can_open
    _badge.visible = not _talk_key.visible
    _title.get_parent().move_child(_action,0 if attention else 1)
    var accent := &"worker_tag.refresh_paint" if attention else accent_for(work)
    U.font_color(_title,&"worker_tag.request_title" if attention else (U.INK if failed else accent))
    U.font_color(_action,accent if attention else U.DARK)
    U.glyph_icon(_badge,glyph,&"worker_tag.failed_icon" if failed else accent)
    _talk_key.add_theme_stylebox_override("panel",U.plate(U.GOLD if attention else U.DARK,U.R_CHIP,U.SM,U.XXS))
    U.font_color(_talk_key.get_child(0),U.GOLD_INK if attention else U.WHITE)
    accessibility_name = title
    if can_open:
        accessibility_name = ("Open parent conversation for " if helper else "Talk to ")+title
        if work.interaction_label: accessibility_name = work.interaction_label
    if chat_title: accessibility_name += "   ·   "+chat_title
    accessibility_name += "   ·   "+Work.label(work.status())
    if attention and can_open and not finished: accessibility_name += "   ·   "+_action.text
    elif finished and _action.text == "See result": accessibility_name += "   ·   See result"
    if following: accessibility_name += "   ·   Following"
    var identity := Appearance.details(work)
    tooltip_text = accessibility_name+(("\n"+identity) if identity else "")
    if not work.open_external.is_valid(): tooltip_text += "\nRight-click for options"
    var surface := &"worker_tag.request_background" if attention else (&"worker_tag.completed" if work.live=="done" else U.WHITE)
    var edge := &"worker_tag.request_border" if attention else U.CLEAR
    var resting := U.plate(surface,U.R_GROUP,0,0,0,edge,U.FOCUS if attention else 0)
    add_theme_stylebox_override("normal",resting)
    add_theme_stylebox_override("disabled",resting)
    var hover := &"worker_tag.request_hover" if attention else &"worker_tag.hover"
    var pressed := &"worker_tag.request_pressed" if attention else &"worker_tag.pressed"
    add_theme_stylebox_override("hover",U.plate(hover,U.R_GROUP,0,0,0,edge if attention else accent,U.FOCUS))
    var down := U.plate(pressed,U.R_GROUP,0,0,0,edge if attention else accent,U.FOCUS)
    add_theme_stylebox_override("pressed",down)
    add_theme_stylebox_override("hover_pressed",down)
    _hug()
    _match_tip()

## Under the bar HUD the tag is as wide as its words, with even padding, rather
## than a fixed 228 wide; the stock HUD keeps its fixed tag.
func _hug() -> void:
    if not preload("res://ui/bars/kit.gd").active():
        size.x = 228.
        return
    var text := 0.
    for label: Label in [_title,_action]:
        if not label.visible or label.text.is_empty(): continue
        var font := label.get_theme_font(&"font")
        text = maxf(text,font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size(&"font_size")).x)
    var lead: Control = _talk_key if _talk_key.visible else _badge
    var gap := float(U.px(U.GAP))
    size.x = clampf(ceilf(gap*2.+lead.get_combined_minimum_size().x+U.px(U.SM)+text+2.),120.,228.)

func _disarm() -> void:
    _pressed_ticket = ""
    _pressed_job = -1
    if is_instance_valid(_kit):
        _kit.held = 0
        _kit.hover = 0

func _wire(button_name: String, key: int, action: Callable) -> KeyHit:
    var button := KeyHit.new()
    button.name = button_name
    button.focus_mode = Control.FOCUS_NONE
    button.mouse_filter = Control.MOUSE_FILTER_STOP
    button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    button.self_modulate.a = 0.
    button.mouse_entered.connect(func(): _kit.hover = key)
    button.mouse_exited.connect(func():
        if is_instance_valid(_kit) and _kit.hover==key: _kit.hover = 0)
    # BaseButton caches its last mouse motion. The camera and the key can
    # both move under a stationary pointer, so test the actual release too.
    button.gui_input.connect(func(event: InputEvent):
        if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT: return
        if not is_instance_valid(_kit): return
        if event.pressed:
            _kit.held = key
            _pressed_ticket = _ticket
            _pressed_job = _job
            return
        var ticket := _pressed_ticket
        var job := _pressed_job
        var same_key: bool = _kit.held==key and button._has_point(event.position)
        _kit.held = 0
        _pressed_job = -1
        _pressed_ticket = ""
        if not same_key or event.canceled or not button.is_visible_in_tree(): return
        if ticket==_ticket and job==_job: action.call(job,ticket))
    button.button_up.connect(func():
        if is_instance_valid(_kit): _kit.held = 0)
    add_child(button)
    return button

# A press cannot carry over to the next question, even in the same job.
func offer(work, actor, camera: Camera3D, bounds: Vector2, answer: Callable) -> void:
    var choice: Dictionary = work.confirmation
    if not visible or not work.seeking or not work.wants_attention() or not work._reached or actor.assignment!="confirm" \
            or not actor.hand_socket.visible or actor._field.gear!="check" or actor._field.amount.x<.91 \
            or actor._field.kit.spring>0. or (not choice and not actor._field.kit.review_only) \
            or actor.hand_socket.global_basis.z.normalized().dot(camera.global_basis.z)<.45 \
            or not Rect2(Vector2.ZERO,bounds).has_point(camera.unproject_position(actor.hand_socket.global_position)):
        if accept:
            accept.hide()
            decline.hide()
        if review: review.hide()
        _disarm()
        return
    _kit = actor._field.kit
    var ticket := str(choice.get("request",""))
    var changed := ticket!=_ticket
    if changed:
        _disarm()
        _ticket = ticket
    if _kit.review_only:
        if accept:
            accept.hide()
            decline.hide()
        if not review:
            review = _wire("ReviewRequest",1,func(_job_id: int,_request: String): _talk.call())
            review.tooltip_text = L10n.text("Review request\nOpen the conversation")
            review.accessibility_name = L10n.text("Review request")
        review.track(camera,_kit.review,_kit.RADIUS,_kit.TOP)
        return
    if review: review.hide()
    if not ticket: return
    if not accept:
        var visitor: String = work.name
        accept = _wire("AcceptOnce",1,func(job: int,request: String): answer.call(visitor,job,request,true))
        decline = _wire("DeclineOnce",-1,func(job: int,request: String): answer.call(visitor,job,request,false))
    if changed:
        for control in [accept,decline]:
            var description: String = choice.label if control==accept else choice.negative
            control.tooltip_text = choice.prompt+"\n"+description
            control.accessibility_name = choice.prompt+"  "+description
    accept.track(camera,_kit.approve,_kit.RADIUS,_kit.TOP)
    decline.track(camera,_kit.decline,_kit.RADIUS,_kit.TOP)

func _above(at: Vector2, blocked: Array, bounds: Vector2) -> Vector2:
    var pos := at-Vector2(size.x*.5,size.y+9.)
    var low := maxf(7.,at.x-size.x+32.)
    var high := minf(bounds.x-size.x-7.,at.x-32.)
    if low>high or pos.y<8 or pos.y+size.y>bounds.y-48: return Vector2.INF
    pos.x = clampf(pos.x,low,high)
    for box: Rect2 in blocked:
        if not Rect2(pos,size).grow(7.).intersects(box): continue
        if at.x<box.get_center().x: high = minf(high,box.position.x-size.x-8.)
        else: low = maxf(low,box.end.x+8.)
        if low>high: return Vector2.INF
        pos.x = clampf(pos.x,low,high)
    _tip.position = Vector2(roundf(at.x-pos.x-6.5),size.y-9.5)
    _side_tip = false
    return pos

func _beside(face: Rect2, blocked: Array, bounds: Vector2) -> Vector2:
    # A visitor can walk directly in front of another character. Keep the
    # pointer close to its owner and put the bubble on the open side.
    var right := face.get_center().x>=bounds.x*.5
    for after in [right,not right]:
        var x := face.end.x+14. if after else face.position.x-size.x-14.
        var pos := Vector2(x,face.get_center().y-size.y*.64)
        if pos.x<7 or pos.x+size.x>bounds.x-7 or pos.y<8 or pos.y+size.y>bounds.y-48: continue
        var space := Rect2(pos,size).grow(8.)
        if blocked.any(func(box: Rect2): return space.intersects(box)): continue
        _tip.position = Vector2(-3.5 if after else size.x-9.5,roundf(size.y*.64-6.5))
        _side_tip = true
        return pos
    return Vector2.INF

## A tag that reaches into the top bar row sits level with the bars, on their grid.
func _in_row(pos: Vector2) -> bool:
    if bar_row.is_empty(): return false
    var row: Rect2 = bar_row.rect
    return pos.y < row.end.y + float(bar_row.gap)

func _line_up(pos: Vector2, at: Vector2) -> Vector2:
    if not _in_row(pos): return pos
    var row: Rect2 = bar_row.rect
    var grid: float = maxf(1., float(bar_row.grid))
    # Beside the bars only: a tag under a bar stays where it is.
    var nearest := Rect2()
    for bar: Rect2 in bar_row.get("bars", []):
        if pos.x < bar.end.x and pos.x + size.x > bar.position.x: return pos
        var away := minf(absf(bar.position.x - pos.x - size.x), absf(pos.x - bar.end.x))
        if not nearest.has_area() or away < minf(absf(nearest.position.x - pos.x - size.x), absf(pos.x - nearest.end.x)): nearest = bar
    # Snap away from the nearest bar, so the bars' gap never shrinks.
    var left := nearest.has_area() and nearest.position.x >= pos.x + size.x
    pos.x = (floorf(pos.x/grid) if left else ceilf(pos.x/grid))*grid
    var rise := pos.y - row.position.y
    pos.y = row.position.y
    if _side_tip:
        # The pointer on the tag's side keeps aiming at the face as the tag rises.
        _tip.position.y = roundf(clampf(_tip.position.y + rise, 6., size.y - 19.))
    else:
        _tip.position.x = roundf(clampf(at.x-pos.x-6.5,6.,size.x-19.))
    return pos

func project(at: Vector2, face: Rect2, blocked: Array, bounds: Vector2, seconds: float) -> void:
    if not face.has_area() or not Rect2(Vector2.ZERO,bounds).has_point(face.get_center()):
        hide()
        return
    at.y = minf(at.y,face.position.y)
    var pos := _above(at,blocked,bounds)
    if not pos.is_finite(): pos = _beside(face,blocked,bounds)
    if not pos.is_finite():
        hide()
        return
    pos = _line_up(pos,at)
    blocked.append(Rect2(pos,size))
    # A tag level with the bars holds still, so it stays level.
    _offset = 0. if _in_row(pos) else (sin(seconds*3.7)*2.7 if _last[2] else 0.)
    if not visible:
        modulate.a = 0.
        show()
    modulate.a = minf(1.,modulate.a+.13)
    # Level with the bars it is already on their pixel grid; rounding canvas units would leave it.
    position = pos if _in_row(pos) else (pos+Vector2(0.,_offset)).round()
