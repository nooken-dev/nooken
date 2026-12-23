extends Control
## Animated layout diagrams and a read-only view of the desktop window renderer.
const Feed := preload("res://ui/settings/window_feed.gd")
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Appearance := preload("res://desktop/window_appearance.gd")
const Picker := preload("res://desktop/layout_picker.gd")
const Book := preload("res://ui/menu_book.gd")
const Data := preload("res://ui/settings/stock_data.gd")
const PHOTOS := [preload("res://assets/art/settings/day.svg"),preload("res://assets/art/settings/sunset.svg"),
    preload("res://assets/art/settings/night.svg"),preload("res://assets/art/settings/local.svg")]
# Per-step window rectangles in percent of the available desktop. The offline
# guide reads these same frames, including the off-screen columns in Niri.
const SCENES := {
    "dwindle": [
        [[0,0,100,100]],
        [[0,0,50,100],[50,0,50,100]],
        [[0,0,50,100],[50,0,50,50],[50,50,50,50]],
        [[0,0,50,100],[50,0,50,50],[50,50,25,50],[75,50,25,50]]
    ],
    "tiled": [
        [[0,0,100,100]],
        [[0,0,50,100],[50,0,50,100]],
        [[0,0,50,100],[50,0,50,50],[50,50,50,50]],
        [[0,0,50,50],[50,0,50,50],[0,50,50,50],[50,50,50,50]]
    ],
    "floating": [
        [[7,10,56,66]],
        [[7,10,56,66],[31,22,50,64]],
        [[7,10,56,66],[43,9,50,64],[18,43,42,49]],
        [[7,10,56,66],[43,9,50,64],[28,41,52,53]]
    ],
    "niri": [
        [[0,0,62,100],[62,0,62,100],[124,0,62,100]],
        [[-43,0,62,100],[19,0,62,100],[81,0,62,100]],
        [[-86,0,62,100],[-24,0,62,100],[38,0,62,100]],
        [[-43,0,62,100],[19,0,62,100],[81,0,62,100]]
    ],
    "frame": [[[0,0,100,100]]],
    "spacing": [[[0,0,50,100],[50,0,50,100]]],
    "snap": [[[6,10,56,68],[44,29,45,61]]]
}
const NOTES := {
    "frame":"Choose windows to preview together. Your apps keep their size and position.",
    "spacing":"The margin surrounds the desktop. The gap separates the windows.",
    "snap":"The highlighted strip shows how close to an edge a window will snap."
}
var card: PanelContainer
var mode := ""
var edge := "top"
var visibility_mode := "reserved"
var style := {}
var _book: Book
var _slot: Control
var _title: Label
var _caption: Label
var _replay: Button
var _feed: Feed
var _toolbar: HBoxContainer
var _details: VBoxContainer
var _layout := ""
var _time := 0.
var _margin := 10.
var _gap := 12.
var _snap := true
var _distance := 24.
var _split := .5
var _field := ""
var _agent_fraction := Vector2.ONE
var _tile_size := Vector2.ZERO
var _browser := ""


func setup(book: Book) -> void:
    _book = book
    _slot = Control.new()
    var column := book.scroll.get_parent()
    column.add_child(_slot)
    column.move_child(_slot,book.scroll.get_index())
    _slot.hide()
    card = U.sheet(book,U.PAPER,U.R_DIALOG,U.LG,U.MD)
    card.name = "WindowExample"
    var stack := U.col(card,U.SM)
    var bar := U.row(stack,U.SM)
    U.glyph(bar,"desktop",U.ICON_MD,U.PINE)
    _details = U.col(bar,U.XXS)
    U.stretch(_details)
    _title = U.trim(U.txt(_details,"",U.LEAD,U.PINE,U.HEAVY))
    _replay = U.round_btn(bar,"reload",L10n.text("Replay window layout"),replay,U.TOOL,U.FACE)
    _replay.name = "ReplayLayout"
    name = "WindowPreview"
    mouse_filter = MOUSE_FILTER_IGNORE
    clip_contents = true
    stack.add_child(self)
    U.stretch(self,true)
    resized.connect(_fit_feed)
    _caption = U.wrap(U.txt(stack,"",U.SMALL,U.SOFT,U.REGULAR))
    style = Appearance.settings()
    _margin = Config.number("desktop.layout","margin_px",10.,0.,64.)
    _gap = Config.number("desktop.layout","tile_gap_px",12.,0.,48.)
    _split = Config.number("desktop.layout","initial_split_fraction",.5,.2,.8)
    book.item_rect_changed.connect(_fit)
    book.get_parent().resized.connect(_fit)
    _slot.item_rect_changed.connect(_position_inline)
    U.watch_draw(self)
    U.watch_palette(self,_fit)
    _fit()


func _fit() -> void:
    var space := U.px(U.SECTION)
    var available := _book.companion_width()
    # The example only needs room for its canvas and a toolbar. The category
    # sidebar is part of the book and should never be counted a second time.
    var inline := available < U.px(U.LIMIT) + U.px(U.NORMAL)
    _caption.visible = not inline
    if _feed: _title.visible = not inline or _book.size.x>U.px(U.LIMIT)+U.px(U.PICKER)
    _slot.visible = inline
    if inline:
        _slot.custom_minimum_size.y = U.px(U.TILE_XL if _book.size.y >= U.px(U.BOOK_HEIGHT) else U.TILE_LG)
        _position_inline()
    else:
        card.position = Vector2(_book.size.x+space,0.)
        card.size = Vector2(available,_book.size.y)


func _position_inline() -> void:
    if not _slot.visible or not _slot.size.x:return
    card.global_position = _slot.global_position
    card.size = _slot.size


func layout(next: String, side: String, visibility: String) -> void:
    edge = side
    visibility_mode = visibility
    _select(next)
    replay()


func _select(next: String) -> void:
    mode = next if next in SCENES else "frame"
    var demo := mode in Picker.CHOICES and not _feed
    _title.text = Picker.label(mode)+L10n.text("  ·  Layout preview") if demo else L10n.text("Window preview")
    if _feed:
        _title.text = L10n.text("Live preview")
        _fit_feed()
    _caption.text = Picker.description(mode) if demo else L10n.text(NOTES[mode])
    if mode=="snap" and not _snap:_caption.text = L10n.text("Snapping is off. Move windows freely up to the edge.")
    _replay.visible = demo and not U.reduced_motion and U.seconds(1.)>0.
    if not demo:set_process(false)
    queue_redraw()


func reflect(data: Data, changed: String) -> void:
    if data.problem or not data.fields.has("desktop.windows.show_border"):return
    for key in style:
        var field: Dictionary = data.fields.get("desktop.windows."+key, {})
        if field.is_empty():continue
        var value: Variant = data.value(field)
        if key=="border_color":
            value = data.resolved(field,value)
            if not value is Color:continue
        style[key] = value
    if not _feed:
        _feed = Feed.new()
        add_child(_feed)
        U.fill(_feed,U.FOCUS)
        _toolbar = U.row(_details.get_parent(),U.SM)
        _feed.setup(_book._app,self,_toolbar)
        _fit()
    _margin = data.value(data.fields["desktop.layout.margin_px"])
    _gap = data.value(data.fields["desktop.layout.tile_gap_px"])
    _snap = data.value(data.fields["desktop.layout.snap_windows"])
    _distance = data.value(data.fields["desktop.layout.snap_distance_px"])
    _split = data.value(data.fields["desktop.layout.initial_split_fraction"])
    _field = changed
    _layout = data.value(data.fields["desktop.layout.default_window_layout"])
    var agent: Array = data.value(data.fields["desktop.layout.agent_window_fraction"])
    _agent_fraction = Vector2(agent[0],agent[1]).clamp(Vector2(.3,.3),Vector2.ONE)
    var tile: Array = data.value(data.fields["desktop.layout.preferred_tile_size_px"])
    _tile_size = Vector2(tile[0],tile[1]).clamp(Vector2(160,96),Vector2(640,480))
    var browser := str(data.value(data.fields["desktop.layout.default_browser"]))
    _browser = L10n.text("System default") if browser == "system" else browser.capitalize()
    var next := "frame"
    if changed in ["tile_gap_px","margin_px"]:next = "spacing"
    if changed in ["snap_windows","snap_distance_px"]:next = "snap"
    _select(next)
    match changed:
        "agent_window_fraction":_caption.text = L10n.text("A focused agent opens centered on the desktop.")
        "preferred_tile_size_px":_caption.text = L10n.text("Preferred tile size. The layout can shrink it to fit.")
        "default_browser":_caption.text = _browser+L10n.text(" opens new links when available.")
        "resize_grip_px":_caption.text = L10n.text("The highlight shows the resize area around a floating window.")
        "max_title_height_px":_caption.text = L10n.text("Title bars at high display density.")
        "corner_radius_fraction":_caption.text = L10n.text("Captured windows use the title height to round their corners.")


func _fit_feed() -> void:
    if not _feed or not _feed.visible: return
    var draft := style.duplicate()
    if _field=="max_title_height_px":draft.title_height_px=maxf(draft.title_height_px,draft.max_title_height_px)
    if _field=="corner_radius_fraction":draft.corner_radius_px=draft.title_height_px*draft.corner_radius_fraction
    _feed.present(draft,_field,_layout)
    queue_redraw()


func replay() -> void:
    _time = 0. if _replay.visible else 3.
    set_process(_time<3.)
    queue_redraw()


func _process(delta: float) -> void:
    _time = 3. if U.reduced_motion else minf(3.,_time+delta/maxf(.001,U.seconds(.78)))
    if _time>=3.:set_process(false)
    queue_redraw()


func _draw() -> void:
    if not mode or size.x<1. or size.y<1.:return
    if _feed:
        _box(Rect2(Vector2.ZERO,size),U.background(U.MINT),U.px(U.R_CARD),U.px(U.FOCUS),U.background(U.FRAME_RIM))
        return
    var zoom := minf(1.,minf(size.y/280.,size.x/500.))
    draw_set_transform(Vector2.ZERO,0.,Vector2.ONE*zoom)
    var area := Rect2(Vector2.ZERO,size/zoom)
    _box(area,U.background(U.MINT),U.px(U.R_CARD))
    var stage := area.grow(-U.px(U.GAP))
    var dock := mode in Picker.CHOICES
    var shelf = _book._app.monitors.workspace.dock if dock and _book._app.feeds.nested else null
    if shelf and shelf.items.is_empty(): dock = false
    var small: bool = shelf and shelf.compact
    var wide: bool = shelf and shelf.full_width
    var height := U.px(U.MINI if small else U.COMPACT)
    if dock and visibility_mode=="reserved":
        var reserve := height + U.px(U.SM)
        stage.size.y-=reserve
        if edge=="top":stage.position.y+=reserve
    var gap := _gap if mode in ["tiled","dwindle","niri","spacing"] else 0.
    stage = stage.grow(-minf(_margin,stage.size.y*.23)+gap*.5)
    var scenes: Array = SCENES[mode]
    var step := mini(floori(_time),scenes.size()-1)
    var prior: Array = scenes[step]
    var after: Array = scenes[mini(step+1,scenes.size()-1)]
    var weight := U.ease(clampf((fmod(_time,1.)-.32)/.68,0.,1.))
    for i in after.size():
        var end := _rect(after[i],stage,gap)
        var start := _rect(prior[i],stage,gap) if i<prior.size() else Rect2(end.get_center(),Vector2.ZERO)
        var rect := Rect2(start.position.lerp(end.position,weight),start.size.lerp(end.size,weight))
        if rect.size.x>16. and rect.size.y>16. and area.intersects(rect):_window(rect,i,i==after.size()-1)
    if dock and (visibility_mode!="auto_hide" or _time<1.):
        var y: float = U.px(U.GAP) if edge=="top" else area.size.y-U.px(U.GAP)-height
        var width := area.size.x-U.px(U.GAP)*2 if wide else float(U.px(U.TILE_LG if small else U.TILE_XL))
        var band := Rect2((area.size.x-width)*.5,y,width,height)
        _box(band,U.background(U.PAPER),U.px(U.R_SMALL if small else U.R_FRAME),U.px(U.RULE),U.background(U.FRAME_RIM))
        for i in 4:
            var inset := (i if i<2 else 3-i) * U.px(U.DENSE if small else U.TOOL) + U.px(U.XL if small else U.SECTION)
            var x := band.position.x+inset if i<2 else band.end.x-inset
            draw_circle(Vector2(x,band.get_center().y),U.px(U.SNUG if small else U.SM),U.background([U.PINE,U.ACTIVE,U.SEA,U.RIBBON][i]))


func _rect(frame: Array, area: Rect2, gap: float) -> Rect2:
    var r := Rect2(frame[0],frame[1],frame[2],frame[3])
    if mode=="dwindle" and r.size.x<100.:
        if r.position.x==0.:r.size.x=100.*_split
        else:
            r.position.x=100.*_split+(r.position.x-50.)*2.*(1.-_split)
            r.size.x*=2.*(1.-_split)
    return Rect2(area.position+area.size*r.position*.01,area.size*r.size*.01).grow(-gap*.5)


func _box(rect: Rect2, fill: Color, radius: int, border:=0, ink:=Color.TRANSPARENT) -> void:
    var shape := StyleBoxFlat.new()
    shape.bg_color = fill
    shape.set_corner_radius_all(radius)
    shape.set_border_width_all(border)
    shape.border_color = ink
    draw_style_box(shape,rect)


func _window(rect: Rect2, index: int, focused: bool) -> void:
    var h := float(style.get("title_height_px",28.))
    var corner := float(style.corner_radius_px)
    var radius := mini(roundi(corner),floori(minf(rect.size.x,rect.size.y)*.5))
    var width := roundi(style.border_width_px) if style.show_border else 0
    if style.show_shadow and style.shadow_size_px>0.:
        var tint := U.color(U.NIGHT)
        var previous := 0.
        for layer in range(12,0,-1):
            var t := (layer-.5)/12.
            var fade := 1.-t
            if style.shadow_quality=="medium":fade=1.-smoothstep(0.,1.,t)
            if style.shadow_quality=="high":fade=(exp(-4.*t*t)-exp(-4.))/(1.-exp(-4.))
            var opacity: float = fade*style.shadow_opacity
            tint.a = (opacity-previous)/maxf(.001,1.-previous)
            previous = opacity
            var spread: float = style.shadow_size_px*t
            _box(rect.grow(spread),tint,radius+roundi(spread))
    var border: Color = style.border_color if focused else Appearance.inactive_border(style.border_color)
    _box(rect,U.background(U.FACE),radius,width,border)
    var inner := rect.grow(-width-U.px(U.SM))
    if inner.size.x<40. or inner.size.y<26.:return
    if style.show_title_bar:
        var length := float(style.get("button_width_px",30.))
        var inset := maxf(radius*.5,style.get("button_inset_px",4.))
        var font_size := int(style.get("title_text_px",U.px(U.CAPTION)))
        var y := inner.position.y+h*.5
        var ink := U.foreground(U.INK)
        if inner.size.x>inset*2.+length+font_size*3. and inner.size.y>h:
            var title: String = [L10n.text("Photos"),L10n.text("Now playing"),L10n.text("Postcards"),L10n.text("Clock")][index]
            draw_string(U.font(U.HEAVY),Vector2(inner.position.x+inset,y+font_size*.33),
                title,HORIZONTAL_ALIGNMENT_LEFT,inner.size.x-2.*inset-length,font_size,ink)
            var center := Vector2(inner.end.x-inset-length*.5,y)
            var face := minf(style.button_face_px, minf(length, h))
            if face:
                var fill: Variant = U.Interface.component(U.WINDOW_CONTROL,"normal","fill")
                draw_circle(center,face*.5,U.background(fill if fill else &"desktop.window_button_hover"),true,-1.,true)
                var mark := Vector2.ONE * minf(style.button_icon_px,face)
                draw_texture_rect(U.glyph_texture("close",ink),Rect2(center-mark*.5,mark),false)
            else:
                var half := minf(h,style.button_icon_px)*.25
                for sign_x in [-1.,1.]:
                    var d := Vector2(sign_x,1.)*half
                    draw_line(center-d,center+d,ink,U.px(U.RULE),true)
        inner.position.y+=h
        inner.size.y-=h
    inner = inner.grow(-maxf(U.px(U.SM),radius*.28))
    if inner.size.y<16. or inner.size.x<24.:return
    var ratio := minf(inner.size.x/PHOTOS[index].get_width(),inner.size.y/PHOTOS[index].get_height())
    var extent: Vector2 = PHOTOS[index].get_size()*ratio
    draw_texture_rect(PHOTOS[index],Rect2(inner.get_center()-extent*.5,extent),false)
