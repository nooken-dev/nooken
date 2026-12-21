extends PanelContainer
## Pip stays alongside an open menu and below the action on the island.
const U := preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")

var _title: Label
var _instruction: Label
var _count: Label
var _progress: HBoxContainer
var _key: PanelContainer
var _skip: Button
var skip_windows: Button
var _action: Button
var _picture: TextureRect
var _puffin: TextureRect
var artwork := preload("res://ui/tutorial_art.gd").new()
var _gesture: Control
var _strip: Control
var _cue: Label
var _lesson: Control
var _drag := INF
var _side := false
var _art := ""
var _words := ""
var _age := 0.


func setup(skip: Callable, action: Callable, windows: Callable) -> void:
    name = "TourCard"
    mouse_filter = MOUSE_FILTER_STOP
    var sheet := U.sheet(self,U.PAPER,U.R_DIALOG,U.XL,U.LG)
    add_theme_stylebox_override("panel",StyleBoxEmpty.new())
    var body := U.col(sheet,U.GAP)
    var header := U.row(body,U.MD)
    _title = U.wrap(U.txt(header,"",U.TITLE,U.HEADING_INK,U.HEAVY))
    _title.name = "LessonTitle"
    _count = U.txt(header,"",U.SMALL,U.SOFT,U.HEAVY)
    _progress = U.row(body,U.XS)
    artwork.refresh()
    U.watch_palette(self,artwork.refresh)
    _strip = U.sheet(body,&"tutorial.hint_background",U.R_CONTROL,U.LG,U.SNUG)
    var demonstration := U.row(_strip,U.XL)
    _gesture = Control.new()
    demonstration.add_child(_gesture)
    _gesture.mouse_filter = MOUSE_FILTER_IGNORE
    U.min_width(_gesture,U.LIMIT)
    U.min_height(_gesture,U.TILE_SM)
    _gesture.size_flags_vertical = U.MID
    _gesture.draw.connect(_draw_gesture)
    U.watch_draw(_gesture)
    _cue = U.wrap(U.txt(demonstration,"",U.LEAD,&"tutorial.key_hint",U.HEAVY))
    _lesson = U.row(body,U.LG)
    _picture = U.texture(_lesson,null,U.BADGE)
    _instruction = U.wrap(U.txt(_lesson,"",U.BODY,U.INK,U.STRONG))
    _instruction.name = "LessonInstruction"
    var actions := U.row(body,U.SM)
    _skip = U.button(actions,"Skip tutorial",skip,U.FACE,U.INK,"",U.TOOL)
    _skip.name = "SkipTutorial"
    skip_windows = U.button(actions,"Skip windows",windows,U.FACE,U.INK,"",U.TOOL)
    skip_windows.name = "SkipWindows"
    U.gap(actions)
    _key = U.key(actions,"",U.FRAME_RIM,U.KEYCAP)
    _action = U.button(actions,"",action,U.ACTIVE,U.ACTIVE_INK,"",U.ACTION)
    _action.name = "TutorialAction"
    _puffin = U.texture(U.layer(self),Book.PUFFIN,0.)
    _puffin.name = "TourPuffin"
    get_parent().resized.connect(_layout)
    minimum_size_changed.connect(_layout)
    U.watch_palette(self,_layout)


func present(index: int, count: int, title: String, words: String, button: String,
        key: String, art: String, picture: Texture2D, side: bool) -> void:
    _side = side
    _words = words
    _art = art
    _title.text = title
    _instruction.text = words
    _cue.text = words
    _drag = INF
    _count.text = "%d of %d" % [index,count]
    _action.text = button
    _action.accessibility_name = button
    _action.accessibility_description = words
    _key.visible = not key.is_empty() and not side
    _key.get_child(0).text = key
    _strip.visible = art in ["walk","orbit","zoom"]
    _lesson.visible = not _strip.visible
    _picture.texture = picture
    _picture.visible = picture != null and not side
    accessibility_name = "%s, %s. %s" % [_count.text,title,words]
    U.clear(_progress)
    for number in count:
        var paint := &"tutorial.pending_dot"
        if number+1 == index: paint = &"tutorial.current_dot"
        elif number+1 < index: paint = &"tutorial.complete_dot"
        var segment := U.panel(_progress,paint,U.R_TRACK)
        U.stretch(segment)
        U.min_height(segment,U.SNUG)
    _age = 0.
    _gesture.queue_redraw()
    set_process(_strip.visible)
    _layout()
    U.motion(self,func(value: float): modulate.a = value,.55,1.,.18)


func _layout() -> void:
    var area: Vector2 = get_parent().size
    var margin := U.px(U.XXL)
    var width := U.px(U.LIMIT)*2.
    if _strip.visible or skip_windows.visible: width = U.px(U.BOOK_WIDTH) + U.px(U.TILE_SM)
    if _side: width = minf(U.px(U.LIMIT)+U.px(U.LARGE), (area.x-U.px(U.BOOK_WIDTH))*.5-margin*2.)
    size = Vector2(minf(width,area.x-margin*2.),0.)
    position = Vector2(area.x-margin-size.x,(area.y-size.y)*.5) if _side else Vector2((area.x-size.x)*.5,area.y-size.y-margin)
    Book.perch_puffin(_puffin,U.px(U.SECTION),U.px(U.TILE_SM))


func walk_hint(marked: bool) -> void:
    _cue.text = _words if marked else "Left-click open ground to walk, or use the movement keys."


func drag_hint(held: bool, ready: bool, delta: float) -> void:
    _drag = clampf(delta/94.,-1.,1.) if held else INF
    if not held: _cue.text = _words
    elif ready: _cue.text = "That’s it! Release the right mouse button to continue."
    else: _cue.text = "Keep holding the right mouse button and drag sideways."
    if held: _gesture.queue_redraw()


func _process(delta: float) -> void:
    if U.reduced_motion: return
    _age += delta
    _gesture.queue_redraw()


func _draw_gesture() -> void:
    if _art in artwork.mouse: artwork.gesture(_gesture,_art,_age,_drag)
