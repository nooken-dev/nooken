extends Control
## Point at the controls the player will keep using. Advance on the action
## itself so a mouse, trackpad or remapped shortcut uses the same lesson.
const U := preload("res://ui/paint.gd")
enum Step { WALK, ORBIT, ZOOM, POCKETS, PHONE, CORNERS, VISOR, DONE }
const PANELS := {Step.POCKETS:"bag", Step.PHONE:"phone", Step.CORNERS:"projects"}
const WALK_SPOTS := [Vector2(1.8,-2.2), Vector2(2.9,.15), Vector2(-1.8,-1.45),
    Vector2(0,-2.8), Vector2(-2.3,1.6), Vector2(.25,2.7)]

var step := Step.DONE
var point := Vector2.INF
var _app
var _start := Vector2.ZERO
var _orbit := 0.
var _pitch := 0.
var _zoom := 0.
var _visor := false
var _opened := false
var _age := 0.
var _look_again := 0.
var _ground := Vector2.INF
var _target: Control
var _skip: Button
var _outline := U.plate(&"tutorial.target_fill",U.R_GROUP,0,0,0,&"tutorial.target_border",U.SELECT)
var _chip := U.plate(&"tutorial.hint_background",U.R_CONTROL)
var _mouse := U.plate(&"tutorial.mouse_background",U.R_SMALL)
var _font := U.font(U.HEAVY)


func setup(app, first: int) -> void:
    _app = app
    name = "IslandTutorial"
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.fill(self)
    U.watch_draw(self)
    _skip = U.button(self,"Skip tutorial",_finish,U.DARK,U.PAPER,"next",U.TOOL)
    _skip.name = "SkipTutorial"
    U.anchor(_skip,Control.PRESET_CENTER_TOP,Vector2(157,42),Vector2(-54,18))
    app.screen_change.connect(_screen_changed)
    _enter(first)
    if not active():
        _app.db.settings.tutorial_step = step
        _app.db.remember()
        hide()
        set_process(false)


func active() -> bool:
    return step < Step.DONE


func shortcuts(corner: String) -> Array:
    if corner != "top" or step < Step.POCKETS: return []
    return ["visor","bag"] if step >= Step.VISOR and _app.monitors.spatial_available() else ["bag"]


func _enter(next: int) -> void:
    if next == Step.CORNERS and not _app.work_corners(): next = Step.VISOR
    step = Step.DONE if next == Step.VISOR and not _app.monitors.spatial_available() else next
    _age = 0.
    _opened = false
    _ground = Vector2.INF
    _look_again = 0.
    _start = _app.db.player
    _orbit = _app.stage.orbit
    _pitch = _app.stage.pitch
    _zoom = _app.stage.zoom
    _visor = _app.monitors.wearing_visor()


func _advance(next: int) -> void:
    _enter(next)
    _app.db.settings.tutorial_step = step
    _app.db.remember()
    _app.ui.reveal_hud()
    _app.ui.shortcuts.rebuild()
    if active(): return
    if _app.feeds.nested: _app.monitors.workspace.refresh_dock()
    hide()
    set_process(false)


func _finish() -> void:
    _advance(Step.DONE)


func _screen_changed(_previous: String, page: String) -> void:
    if not active() or not PANELS.has(step): return
    if page == PANELS[step]:
        _opened = true
        _age = 0.
    elif _opened and page.is_empty():
        _advance(step + 1)


func _process(delta: float) -> void:
    if step == Step.CORNERS and not _app.work_corners():
        _advance(Step.VISOR)
        return
    if step == Step.VISOR and not _app.monitors.spatial_available():
        _finish()
        return
    var stage = _app.stage
    var resting: bool = (_app.monitors.is_focused() or _app.work_focus.active
        or _app.busy or stage.flight.active or _app.carry.dragging or _app._choosing_file())
    if _app.feeds.nested and _app.monitors.workspace.palette.visible: resting = true
    visible = not resting
    if resting: return
    _age += delta
    point = Vector2.INF
    _target = null
    if _app.mode:
        if _app.mode == PANELS.get(step):
            _target = _app.ui.overlay.find_child("PhoneClose" if step == Step.PHONE else "WindowClose",true,false)
    else:
        match step:
            Step.WALK:
                if _app.db.player.distance_to(_start) > .82 and not stage.footpath.active:
                    _advance(Step.ORBIT)
                else:
                    _walk_target(delta)
            Step.ORBIT:
                if not _app.moving_view and (absf(angle_difference(_orbit,stage.orbit)) > .21 or absf(stage.pitch-_pitch) > 6.):
                    _advance(Step.ZOOM)
                else: point = _gesture_anchor()
            Step.ZOOM:
                if absf(stage.zoom - _zoom) > .48:
                    _advance(Step.POCKETS)
                else: point = _gesture_anchor()
            Step.POCKETS: _target = _app.ui.pocket_btn
            Step.PHONE: _target = _app.ui.phone_btn
            Step.CORNERS: _target = _app.ui.corner_btn
            Step.VISOR:
                if _app.monitors.wearing_visor() != _visor: _finish()
                else: _target = _app.ui.shortcuts.button_for("visor")
    if is_instance_valid(_target) and _target.is_visible_in_tree():
        point = _target.get_global_rect().get_center()
    queue_redraw()


func _walk_target(delta: float) -> void:
    var stage = _app.stage
    var camera: Camera3D = stage.camera
    _look_again -= delta
    if _look_again <= 0.:
        _look_again = .32
        if not _ground.is_finite() or not _open_ground(_ground):
            _ground = Vector2.INF
            for offset: Vector2 in WALK_SPOTS:
                var candidate: Vector2 = _app.db.player + offset.rotated(-stage.yaw)
                if _open_ground(candidate):
                    _ground = candidate
                    break
    if _ground.is_finite():
        point = camera.unproject_position(Vector3(_ground.x,stage.altitude(_ground),_ground.y))
    else:
        point = _gesture_anchor()


func _open_ground(at: Vector2) -> bool:
    var stage = _app.stage
    if _app.db.outdoors(_app.db.area) and not stage.bay.can_walk(at): return false
    var world := Vector3(at.x,stage.altitude(at),at.y)
    var camera: Camera3D = stage.camera
    if camera.is_position_behind(world): return false
    var pixel := camera.unproject_position(world)
    return Rect2(Vector2(106,150),size-Vector2(212,269)).has_point(pixel) and not stage.pick(pixel) \
        and _app.db.native.can_stand(_app.db.area,at,stage.RADIUS)


func _gesture_anchor() -> Vector2:
    var stage = _app.stage
    var at: Vector2 = stage.camera.unproject_position(stage.player.position + Vector3.UP * 1.8)
    return (at - Vector2(0,76)).clamp(Vector2(112,142),size-Vector2(112,142))


func _draw() -> void:
    if not active(): return
    var skip_rect := _skip.get_rect()
    var dots := Vector2(skip_rect.end.x+8.,skip_rect.get_center().y-11.)
    draw_style_box(_chip,Rect2(dots,Vector2(Step.DONE*14.+6.,22.)))
    for index in Step.DONE:
        var tint := U.color(&"tutorial.current_dot" if index == step else (&"tutorial.complete_dot" if index < step else &"tutorial.pending_dot"))
        draw_circle(dots+Vector2(10.+index*14.,11.),4.,tint,true,-1.,true)
    if not point.is_finite(): return
    var pulse := .5 + sin(_age*5.)*.5
    var color := U.color(&"tutorial.pointer")
    color.a *= smoothstep(0.,.24,_age)
    if is_instance_valid(_target):
        var rect := _target.get_global_rect()
        draw_style_box(_outline,rect.grow(7.+pulse*4.))
        var margin := Vector2.LEFT if rect.get_center().x > size.x*.5 else Vector2.DOWN
        if _target.name == "PhoneClose": margin = Vector2.RIGHT
        var edge := point + margin * (rect.size.x*.5 if margin.x else rect.size.y*.5)
        _arrow(edge + margin*(17.+pulse*9.),-margin,color)
        var key := _key_hint()
        if key: _keycap(edge+margin*(70.+pulse*9.),key)
    elif step == Step.WALK:
        if _ground.is_finite():
            draw_set_transform(point,0.,Vector2(1.,.56))
            draw_arc(Vector2.ZERO,27.+pulse*6.,0.,TAU,48,U.color(&"tutorial.ground_outline"),5.,true)
            draw_arc(Vector2.ZERO,27.+pulse*6.,0.,TAU,48,color,2.4,true)
            draw_circle(Vector2.ZERO,6.,color,true,-1.,true)
            draw_set_transform(Vector2.ZERO)
            _arrow(point-Vector2(0,24.+pulse*9.),Vector2.DOWN,color)
        _gesture(point-Vector2(0,86. if _ground.is_finite() else 0.),pulse,color)
    elif step in [Step.ORBIT,Step.ZOOM]:
        _gesture(point,pulse,color)


func _arrow(tip: Vector2, direction: Vector2, color: Color, length := 28.) -> void:
    var stem := tip - direction * length
    var corner := tip - direction * 14.
    var side := direction.orthogonal() * 10.
    var head := PackedVector2Array([corner+side, tip, corner-side])
    var outline := U.color(&"tutorial.arrow_outline")
    draw_polyline(head,outline,8.,true)
    draw_line(stem,tip,outline,8.,true)
    draw_line(stem,tip,color,4.,true)
    draw_polyline(head,color,4.,true)


func _gesture(at: Vector2, pulse: float, color: Color) -> void:
    var wide := step in [Step.ORBIT,Step.ZOOM]
    var extent := Vector2(138 if wide else 54,64)
    draw_style_box(_chip,Rect2(at-extent*.5,extent))
    var slide := (pulse-.5)*24. if step == Step.ORBIT else 0.
    var mouse := at + Vector2(slide,0.)
    draw_style_box(_mouse,Rect2(mouse-Vector2(13,22),Vector2(26,44)))
    draw_line(mouse+Vector2(-12,-5),mouse+Vector2(12,-5),U.color(&"tutorial.mouse_detail"),1.5,true)
    if step == Step.ZOOM:
        draw_rect(Rect2(mouse-Vector2(3,17),Vector2(6,12)),color)
        _arrow(at+Vector2(-39,-21),Vector2.UP,color,19.)
        _arrow(at+Vector2(39,21),Vector2.DOWN,color,19.)
    else:
        draw_circle(mouse+Vector2(-6 if step == Step.WALK else 6,-12),4.+pulse*1.8,color,true,-1.,true)
        draw_line(mouse-Vector2(0,21),mouse-Vector2(0,5),U.color(&"tutorial.mouse_detail"),1.5,true)
        if step == Step.ORBIT:
            _arrow(at-Vector2(57,0),Vector2.LEFT,color,20.)
            _arrow(at+Vector2(57,0),Vector2.RIGHT,color,20.)


func _key_hint() -> String:
    if _app.mode: return "Esc"
    match step:
        Step.POCKETS: return _app.ui.key_hint("bag","I")
        Step.PHONE: return _app.ui.key_hint("phone","Tab")
        Step.CORNERS: return _app.ui.key_hint("projects","M")
        Step.VISOR: return _app.ui.key_hint("visor","V")
    return ""


func _keycap(at: Vector2, key: String) -> void:
    var extent := _font.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1.,U.px(U.SMALL))
    var box := Vector2(extent.x+20.,32.)
    at = at.clamp(box*.5+Vector2(8,8),size-box*.5-Vector2(8,8))
    draw_style_box(_chip,Rect2(at-box*.5,box))
    draw_string(_font,at+Vector2(-extent.x*.5,5.),key,HORIZONTAL_ALIGNMENT_LEFT,-1.,U.px(U.SMALL),U.color(&"tutorial.key_hint"))
