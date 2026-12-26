extends Control
## A private desktop. Only the live textures are borrowed from the compositor.
## Its layout, focus, zoom and pointer input never reach the original clients.
const U := preload("res://ui/paint.gd")
const FlatWindow := preload("res://desktop/flat_window.gd")
const Chart := preload("res://ui/chart.gd")
const Layout := preload("res://desktop/window_layout.gd")
const Dwindle := preload("res://desktop/dwindle.gd")
const Niri := preload("res://desktop/scrolling_tiles.gd")
const Picker := preload("res://desktop/layout_picker.gd")
const Popover := preload("res://ui/settings/stock_color.gd").Popover
const MAP := -1
const CAMERA := -2

var _game
var _preview
var _picker: Button
var _layout: OptionButton
var _zoom: Button
var _popup: Popover
var _keyboard_picker := false
var _choices := {}
var _switches := {}
var _ids: Array[int] = []
var _views := {}
var _builtins := {}
var _regions := {}
var _draft := {}
var _actual_size := true
var _next_check := 0
var _active := 0
var _mode := ""
var _field := ""
var _density := Vector2.ONE
var _room := Rect2()
var _strip := Niri.new()
var _floating := {}
var _drag := false
var _grab := Vector2.ZERO
var _snap_target := Rect2()


func setup(game, preview: Control, bar: Control) -> void:
    _game = game
    _preview = preview
    clip_contents = true
    _layout = U.dropdown(bar,L10n.text("Preview layout"))
    _layout.name = "PreviewLayout"
    U.min_width(_layout,U.WIDE)
    for key: String in Picker.CHOICES: _layout.add_item(Picker.label(key))
    _layout.item_selected.connect(func(index: int): _arrange(Picker.CHOICES.keys()[index]))
    _picker = U.button(bar,L10n.text("Windows · 1"),_open_picker,U.FACE,U.INK,"window_restore",U.TOOL)
    _picker.name = "PreviewSource"
    _zoom = U.round_btn(bar,"full",L10n.text("Fit entire window"),_toggle_zoom,U.TOOL,U.FACE)
    _zoom.name = "PreviewZoom"
    get_window().size_changed.connect(_place)
    _refresh_sources()
    set_process_input(false)


func _toggle_zoom() -> void:
    _actual_size = not _actual_size
    U.glyph_icon(_zoom,"full" if _actual_size else "find",U.INK)
    _zoom.tooltip_text = L10n.text("Fit entire window") if _actual_size else L10n.text("Show actual pixels")
    _zoom.accessibility_name = _zoom.tooltip_text
    _place()


func _open_picker() -> void:
    _keyboard_picker = _picker.has_focus(true)
    _popup = Popover.new()
    _popup.name = "PreviewWindows"
    var list := VBoxContainer.new()
    U.separation(list,U.SM)
    _popup.open(self,_picker,list,true)
    var top := U.row(list,U.SM)
    U.stretch(U.txt(top,L10n.text("Preview windows"),U.LEAD,U.PINE,U.HEAVY))
    var done := U.round_btn(top,"close",L10n.text("Close preview windows list"),_close_picker,U.TOOL,U.FACE)
    for id: int in _choices:
        var row := U.row(list,U.SM)
        U.glyph(row,"island" if id==MAP else "camera" if id==CAMERA else "desktop",U.ICON_MD,U.PINE)
        var label := U.trim(U.txt(row,_choices[id],U.SMALL))
        label.tooltip_text = _choices[id]
        var toggle := U.toggle(row,_choices[id],id in _ids,_toggle.bind(id))
        toggle.name = "PreviewSource"+str(id)
        _switches[id] = toggle
    _update_picker()
    _popup.gui_input.connect(func(event: InputEvent):
        if event is InputEventMouseButton and event.pressed:
            _keyboard_picker = false
            _popup.accept_event()
            _close_picker())
    set_process_input(true)
    done.grab_focus(not _keyboard_picker)


func _input(event: InputEvent) -> void:
    if _popup and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        _close_picker()


func _close_picker() -> void:
    if not _popup: return
    _popup.close()
    _popup = null
    _switches.clear()
    set_process_input(false)
    _picker.grab_focus(not _keyboard_picker)


func _toggle(id: int) -> void:
    if id in _ids:
        if _ids.size()==1: return
        _ids.erase(id)
        _drop(id)
    else:
        _ids.append(id)
    _active = _ids.back()
    _update_picker()
    _place(true)


func _update_picker() -> void:
    _picker.text = L10n.text("Windows · %d") % _ids.size()
    _picker.accessibility_name = L10n.text("Choose preview windows, %d selected") % _ids.size()
    _zoom.visible = _ids.any(func(id): return id>=0)
    for id: int in _switches:
        var toggle: Button = _switches[id]
        toggle.disabled = _ids.size()==1 and id in _ids
        toggle.tooltip_text = L10n.text("Keep at least one window open.") if toggle.disabled else ""
        U.set_toggle(toggle,id in _ids)


func _drop(id: int) -> void:
    if id==_active:
        _drag = false
        _snap_target = Rect2()
    if _views.has(id):
        _views[id].hide()
        _views[id].queue_free()
        _views.erase(id)
    if _builtins.has(id):
        _builtins[id].queue_free()
        _builtins.erase(id)
    _regions.erase(id)
    _floating.erase(id)


func _refresh_sources() -> void:
    var desk = _game.monitors
    var space = desk.workspace
    var choices := {}
    for id: int in desk.screens:
        var screen = desk.screens[id]
        if screen.state != "live" or not screen.region.has_area() or not screen.video.albedo_texture: continue
        var info: Dictionary = desk.feeds.info(id)
        if info.get("state") != "live" or info.get("picture",false) or info.get("suspended",false): continue
        if space:
            if not space.belongs(info,space.computer) or space.pages.number(id)!=space.pages.current(): continue
            choices[id] = space.sessions.window_title(info)
        elif screen.area==_game.db.area:
            choices[id] = info.get("title",info.get("exe","Window"))
    choices[MAP] = L10n.text("Island map")
    choices[CAMERA] = L10n.text("Island camera")
    if choices==_choices: return
    if choices.keys()!=_choices.keys(): _close_picker()
    _choices = choices
    for id in _ids.duplicate():
        if not choices.has(id):
            _ids.erase(id)
            _drop(id)
    if _ids.is_empty():
        if choices.size()==2: _ids.assign([MAP,CAMERA])
        else: _ids.append(desk.selected if desk.selected>=0 and choices.has(desk.selected) else choices.keys()[0])
    if _active not in _ids: _active = _ids.back()
    _update_picker()
    _place()


func _process(_delta: float) -> void:
    if not is_visible_in_tree(): return
    if _field == "resize_grip_px" and _views.has(_active) and _views[_active].in_transition():
        queue_redraw()
    if Time.get_ticks_msec()>=_next_check:
        _next_check = Time.get_ticks_msec()+200
        _refresh_sources()
    for id in _ids:
        if id<0 or not _views.has(id): continue
        var screen = _game.monitors.screens.get(id)
        if not screen or screen.state!="live" or not screen.region.has_area() or not screen.video.albedo_texture:
            _refresh_sources()
            return
        if _views[id]._texture!=screen.video.albedo_texture or _regions.get(id)!=screen.region:
            _place()
            return


func present(draft: Dictionary, field: String, layout: String) -> void:
    _draft = draft
    if not _mode or field=="default_window_layout": _mode = layout
    if _field!=field:
        if field in ["snap_distance_px","snap_windows","resize_grip_px","agent_window_fraction"]: _mode = "floating"
        if field in ["tile_gap_px","preferred_tile_size_px"] and _mode=="floating": _mode = "tiled"
        if field=="initial_split_fraction": _mode = "dwindle"
    _field = field
    _arrange(_mode)


func _arrange(mode: String) -> void:
    _mode = mode
    _layout.select(Picker.CHOICES.keys().find(mode))
    _drag = false
    _snap_target = Rect2()
    mouse_default_cursor_shape = Control.CURSOR_MOVE if mode=="floating" else Control.CURSOR_ARROW
    _place(true)


func _place(animate := false) -> void:
    if _draft.is_empty() or not size.x or not size.y: return
    _density = Vector2(get_window().size)/get_viewport().get_visible_rect().size
    var screen := Rect2(Vector2.ZERO,(size*_density).floor())
    _room = screen.grow(-minf(_preview._margin,minf(screen.size.x,screen.size.y)*.23))
    var slots: Array[int] = []
    slots.assign(range(_ids.size()))
    var focused := _ids.find(_active)
    var frames := {}
    var gap: float = _preview._gap
    match _mode:
        "dwindle":
            var tree := Dwindle.new()
            tree.root_ratio = _preview._split
            frames = tree.layout(_room,slots,focused,gap)
        "tiled":
            frames = Layout.tiles(_room,slots,gap,_preview._split)
        "niri":
            _strip = Niri.new()
            frames = _strip.layout(_room,slots,slots,focused,gap)
            for i in slots: frames[i].position.x -= _strip.offset
        "floating":
            var extent := (_room.size*Vector2(.68,.74)).round()
            for i in slots:
                var weight := float(i+1)/float(slots.size()+1)
                frames[i] = _floating.get(_ids[i],Rect2(_room.position+(_room.size-extent)*weight,extent))
    for i in slots:
        var rect: Rect2 = frames.get(i,_room)
        if _mode=="floating":
            rect.size = rect.size.min(_room.size)
            rect.position = rect.position.clamp(_room.position,_room.end-rect.size)
        if i==focused and _field in ["agent_window_fraction","preferred_tile_size_px"]:
            var extent: Vector2 = _room.size*_preview._agent_fraction if _field=="agent_window_fraction" else _room.size.min(_preview._tile_size)
            rect = Rect2(_room.get_center()-extent*.5,extent)
        _show(_ids[i], rect, animate)
    if _views.has(_active): _views[_active].move_to_front()
    queue_redraw()


func _show(id: int, rect: Rect2, animate: bool) -> void:
    if not rect.has_area(): return
    var image: Texture2D
    var region: Rect2i
    var title: String = _choices[id]
    if id<0:
        var pixels := Vector2i(rect.size.round()).max(Vector2i(2,2))
        var viewport := _builtin(id)
        image = viewport.get_texture()
        region = Rect2i(Vector2i.ZERO,pixels)
        if id==MAP: title = _game.db.title(_game.db.region_of(_game.db.area))+L10n.text(" · Island map")
    else:
        var screen = _game.monitors.screens.get(id)
        if not screen or screen.state!="live" or not screen.video.albedo_texture: return
        image = screen.video.albedo_texture
        region = screen.region
    if not _views.has(id):
        var view := FlatWindow.new()
        add_child(view)
        view.setup_preview(_game.monitors)
        _views[id] = view
    var window: FlatWindow = _views[id]
    _regions[id] = region
    window.highlight(id==_active)
    window.present_preview(rect, image, region, title, _draft, _actual_size or id < 0, animate)
    if id<0:
        var viewport: SubViewport = _builtins[id]
        var pixels := window.source.size.max(Vector2i(2,2))
        if viewport.size!=pixels:
            viewport.size = pixels
            if id==MAP:
                # Keep the full chart readable inside narrow tiles.
                var factor := maxf(1.,U.px(U.LIMIT)/float(mini(pixels.x,pixels.y)))
                viewport.size_2d_override = Vector2i((Vector2(pixels)*factor).round())
                viewport.size_2d_override_stretch = true
                viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _builtin(id: int) -> SubViewport:
    if not _builtins.has(id):
        var view := SubViewport.new()
        view.gui_disable_input = true
        view.world_2d = World2D.new()
        view.disable_3d = id==MAP
        if id==CAMERA: view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
        add_child(view)
        if id==MAP:
            var key: String = _game.db.region_of(_game.db.area)
            var map := Chart.new()
            var theme_key: String = _game.db.islands.get(key,{}).get("style","bay")
            U.fill(U.panel(view,Chart.STYLES.get(theme_key,Chart.STYLES.bay)[1],0))
            view.add_child(map)
            map.setup(_game,key,theme_key)
            U.fill(map)
        else:
            # Render the current camera without capturing the settings UI.
            var camera := Camera3D.new()
            var source: Camera3D = _game.stage.camera
            view.world_3d = source.get_world_3d()
            view.screen_space_aa = get_viewport().screen_space_aa
            view.add_child(camera)
            camera.projection = source.projection
            camera.global_transform = source.global_transform
            camera.size = source.size
            camera.fov = source.fov
            camera.near = source.near
            camera.far = source.far
            camera.cull_mask = source.cull_mask
        _builtins[id] = view
    return _builtins[id]


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton:
        if event.pressed and _mode=="niri" and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            var step := 1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1
            _active = _ids[clampi(_ids.find(_active)+step,0,_ids.size()-1)]
            _place(true)
            accept_event()
        if event.button_index!=MOUSE_BUTTON_LEFT: return
        if event.pressed:
            var point: Vector2 = event.position*_density
            for i in range(get_child_count()-1,-1,-1):
                var view := get_child(i) as FlatWindow
                if not view or not view.visible: continue
                var presented := view.presented_frame()
                if not presented.has_point(point): continue
                _active = _views.find_key(view)
                _drag = _mode=="floating"
                if _drag and view.in_transition(): _floating[_active] = presented
                _grab = point - presented.position
                _place(not _drag)
                break
        elif _drag:
            if _snap_target.has_area(): _floating[_active] = _snap_target
            _snap_target = Rect2()
            _drag = false
            _place(true)
    if event is InputEventMouseMotion and _drag:
        var point: Vector2 = event.position*_density
        var frame: Rect2 = _views[_active].bounds
        frame.position = (point-_grab).clamp(_room.position,_room.end-frame.size)
        _floating[_active] = frame
        _snap_target = Layout.snap(_room,point,_preview._distance,_preview._gap) if _preview._snap else Rect2()
        _place()


func _draw() -> void:
    if _snap_target.has_area():
        draw_rect(Rect2(_snap_target.position/_density,_snap_target.size/_density),U.background(U.ACTIVE))
    elif _mode=="floating" and _field in ["snap_windows","snap_distance_px"] and _preview._snap:
        draw_rect(Rect2(_room.position/_density,Vector2(_preview._distance,_room.size.y)/_density),U.background(U.ACTIVE))
    if _field=="resize_grip_px" and _views.has(_active):
        var frame: Rect2 = _views[_active].presented_frame().grow(_draft.resize_grip_px)
        draw_rect(Rect2(frame.position/_density,frame.size/_density),U.background(U.ACTIVE))
