extends Button
## A short diegetic caption. Never expose private paths, questions, answers,
## tool arguments or messages in the world, even when several people visit.
const U = preload("res://ui/paint.gd")
const Work = preload("res://core/worker_activity.gd")
const COLORS := [Color("126f67"),Color("6946a3"),Color("a64436"),Color("285f9e")]
var _title: Label
var _action: Label
var _badge: TextureRect
var _talk_key: PanelContainer
var _tip: Panel
var _last := []
var _offset := .0
var _armed := -1
var _job := 0

func setup(parent: Control, visitor: String, talk: Callable) -> void:
    parent.add_child(self)
    name = "Work_"+visitor
    mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    focus_mode = Control.FOCUS_NONE
    size = Vector2(228,61)
    hide()
    var row := U.row(self,9,BoxContainer.ALIGNMENT_CENTER)
    U.fill(row,10.)
    _badge = U.glyph(row,"agent",27,U.PINE)
    _talk_key = U.key(row,"E",U.DARK,U.WHITE)
    var labels := U.stretch(U.col(row,-3,BoxContainer.ALIGNMENT_CENTER))
    _title = U.trim(U.txt(labels,"",14,U.PINE,860))
    _action = U.trim(U.txt(labels,"",17,U.DARK,930))
    _tip = U.panel(self,U.WHITE,2)
    _tip.size = Vector2(13,13)
    _tip.pivot_offset = _tip.size*.5
    _tip.rotation = PI*.25
    _tip.position = Vector2(size.x/2.-6.5,size.y-9.5)
    mouse_entered.connect(_highlight.bind(true))
    mouse_exited.connect(_highlight.bind(false))
    button_down.connect(func():_armed=_job)
    pressed.connect(func():
        if _armed==_job and visible: talk.call(visitor)
        _armed = -1)

func _highlight(on: bool) -> void:
    if not _last: return
    var color: Color = U.SUN if _last[2] else U.WHITE
    if on: color=color.lerp(U.MINT,.72)
    _tip.add_theme_stylebox_override("panel",U.plate(color,2))

func refresh(work, title: String, highlight: bool) -> void:
    var action: String = work.action
    var attention: bool = work.live=="question" or work.prompt
    var key := [title,action,attention,highlight,work.prompt]
    _job = work.job
    if _last == key: return
    _last = key
    _title.text = title
    _action.text = "Question for you" if work.prompt else Work.label(action)
    _talk_key.visible = highlight
    _badge.visible = not highlight
    var accent: Color = Color("784819") if attention else COLORS[work.tint]
    _title.add_theme_color_override("font_color",accent)
    _badge.texture = U.Ink.line("help" if attention else Work.glyph(action),accent)
    accessibility_name = "Talk to "+title+"   ·   "+Work.label(work.live)
    tooltip_text = accessibility_name
    var base: Color = U.SUN if attention else U.WHITE
    for s: String in ["normal","hover","pressed"]:
        var color := base if s=="normal" else base.lerp(U.MINT,.72)
        add_theme_stylebox_override(s,U.plate(color,23,0,0,4,accent if s=="hover" else U.CLEAR,2))
    _highlight(is_hovered())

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
        return pos
    return Vector2.INF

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
    blocked.append(Rect2(pos,size))
    _offset = sin(seconds*3.7)*2.7 if _last[2] else 0.
    if not visible:
        modulate.a = 0.
        show()
    modulate.a = minf(1.,modulate.a+.13)
    position = (pos+Vector2(0.,_offset)).round()
