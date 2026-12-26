extends Node
## The bar HUD from the approved interface spec. One context bar (Menu, place,
## character and, with more than one, project), one status bar, the Agents widget at the top of the
## widget column, Pockets, the dock and Focus. Active while the interface recipe
## sets `layout.hud.style = "bars"`; the stock HUD pieces stay hidden meanwhile.
const Kit := preload("res://ui/bars/kit.gd")
const Layout := preload("res://ui/bars/layout.gd")
const DockView := preload("res://ui/bars/dock_view.gd")
const Activity := preload("res://runtime/worker_activity.gd")
const Art := preload("res://ui/art.gd")
const Config := preload("res://config/game_config.gd")
const MenuWindow := preload("res://ui/bars/menu_window.gd")
const PORTRAITS := {
    "fox": "res://world/people/portraits/fox.webp", "owl": "res://world/people/portraits/owl.webp",
    "axolotl": "res://world/people/portraits/axolotl.webp", "red_panda": "res://world/people/portraits/red_panda.webp",
    "rabbit": "res://world/people/portraits/rabbit.webp", "otter": "res://world/people/portraits/otter.webp",
    "puffin": "res://world/people/portraits/puffin.webp",
}
const KITT_FACE := "res://ui/bars/art/kitt.webp"
const HERMES_FACE := "res://ui/bars/art/hermes.webp"
## Full-body pictures: where the eyes are and how wide the face is (shares of the picture),
## so Kit.face frames them on the face rather than the hat (see Kit.EYE_LINE).
const FACE_FRAMES := {
    KITT_FACE: {"eyes": Vector2(.47, .40), "face": .31},
    HERMES_FACE: {"eyes": Vector2(.50, .32), "face": .44},
}
const PLACE_PICTURES := {"island": "res://ui/bars/art/place_bay.jpg", "office": "res://ui/bars/art/place_office.jpg",
    "moon": "res://ui/bars/art/place_moon.jpg"}
# Pocket item kinds drawn with the spec's icon set.
const ITEM_ICONS := {"watch": ["watch", "m"], "visor": ["vr", "m"], "camera": ["cam", "w"], "phone": ["phone", "w"],
    "usb": ["bolt", "n"], "frame": ["img", "w"], "case": ["bag", "w"], "link": ["net", "k"], "tape": ["tv", "r"],
    "disc": ["star", "w"], "book": ["doc", "n"], "plant": ["plant", "m"], "lamp": ["lamp", "w"],
    "radio": ["radio", "r"], "tuner": ["radio", "r"], "lantern": ["lantern", "w"], "drive": ["archive", "n"],
    "file": ["doc", "n"], "photo": ["img", "w"], "folder": ["fold", "n"], "printer": ["printer", "m"]}

signal placed

var ui
var app
var db
var layout: Layout
var menu := MenuWindow.new()
var enabled := false
var top_root: Control
var bottom_root: Control
## Pop-ups and toasts sit above world hints and stay up while windows are open.
var float_root: Control
## The layout editor's handles sit above everything the HUD and desktop draw, the
## desktop dock included, so every bar can be picked up.
var edit_root: Control
## Above the desktop (canvas layer 16) and below notices and the launcher.
const EDIT_LAYER := 20
var rects := {}
var dock_size := Vector2.ZERO
var _bars := {}
var _agents: PanelContainer
var _toast: Control
## Recent game messages for the bell, newest first: {words, icon, at}.
var _history: Array[Dictionary] = []
const HISTORY_SIZE := 8
var _popup: Control
var _clock_time: Label
var _clock_date: Label
var _bell_count: Control
var _queued := false
var _ticks := 0.
var _agent_key := ""
var _agent_shape := ""
var _agent_buttons: Array[Button] = []
## The Agents card shows only while an agent works or needs you, and for this long after.
const AGENTS_LINGER_MS := 10000
var _agents_until := 0
var _agents_timer: SceneTreeTimer
var _pocket_key := ""
var _widgets_moving := false
var _textures := {}


func setup(hud) -> void:
    ui = hud
    app = hud.app
    db = hud.db
    name = "HudBars"
    layout = Layout.new(db)
    menu.setup(self)
    top_root = _root(ui.play_top, "BarsTop")
    bottom_root = _root(ui.play_bottom, "BarsBottom")
    float_root = _root(ui.floating, "BarsFloat")
    var edit_canvas := CanvasLayer.new()
    edit_canvas.name = "BarsEditCanvas"
    edit_canvas.layer = EDIT_LAYER
    add_child(edit_canvas)
    edit_root = Control.new()
    edit_root.name = "BarsEditRoot"
    edit_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    edit_canvas.add_child(edit_root)
    app.screen_change.connect(func(_was, _now): close_popup())
    ui.play.resized.connect(queue)
    Kit.U.watch_palette(self, func():
        Kit.forget_icons()
        queue())
    Config.watch(self, ["ui.bars", "profile"], queue)
    app.locations.changed.connect(queue)
    db.corner_changed.connect(func(_a, _b): queue())
    db.changed.connect(func(_ids, _keys): _pockets_changed())
    app.plugins.changed.connect(queue)
    ui.widgets.item_rect_changed.connect(_widgets_moved)
    queue()


func _root(parent: Control, id: String) -> Control:
    var c := Control.new()
    c.name = id
    c.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(c)
    return c


func queue() -> void:
    if _queued: return
    _queued = true
    refresh.call_deferred()


func refresh() -> void:
    _queued = false
    var was := enabled
    enabled = Kit.active() and ui.widgets_unlocked()
    top_root.visible = enabled
    bottom_root.visible = enabled
    float_root.visible = enabled
    edit_root.visible = enabled
    if not enabled:
        _clear()
        if was: _restore_stock()
        return
    Kit.measure(get_viewport())
    layout.read()
    for root: Control in [top_root, bottom_root, float_root]:
        root.scale = Vector2.ONE / Kit.density
        root.size = Kit.screen
        root.position = Vector2.ZERO
        root.theme = Kit.theme()
    # The editor's own layer lines up with the HUD's floating layer.
    edit_root.scale = float_root.get_global_transform().get_scale()
    edit_root.position = float_root.get_global_transform().origin
    edit_root.size = Kit.screen
    edit_root.theme = Kit.theme()
    _clear()
    _build()
    enforce()
    if not was: _settle_stock()
    if app.feeds.nested and app.monitors.workspace: app.monitors.workspace.refresh_dock.call_deferred()


func _clear() -> void:
    for root: Control in [top_root, bottom_root]:
        for child in root.get_children():
            root.remove_child(child)
            child.queue_free()
    _bars.clear()
    _agents = null
    close_popup()


# ---------- stock HUD pieces ----------

func _old_controls() -> Array:
    var list := [ui.settings_btn, ui.quickbar, ui._held]
    if ui.shortcuts.get("_top"): list.append(ui.shortcuts._top)
    if ui.shortcuts.get("_bottom"): list.append(ui.shortcuts._bottom)
    var options = app.modules.get("options")
    if options and is_instance_valid(options.get("_fps")): list.append(options._fps)
    return list.filter(func(c): return is_instance_valid(c))


## Hide every stock HUD piece the bars replace. Safe to call after any refresh.
func enforce() -> void:
    if not enabled: return
    for control: Control in _old_controls():
        if not control.visibility_changed.is_connected(_rehide.bind(control)):
            control.visibility_changed.connect(_rehide.bind(control))
        control.visible = false
    ui.widgets.show_card("clock", false)
    ui.widgets.width_px = roundi(_column_origin().size.x / Kit.density)


func _rehide(control: Control) -> void:
    if enabled and control.visible: control.set_deferred("visible", false)


func _settle_stock() -> void:
    ui.widgets.reflow()
    ui.shortcuts.relayout.call_deferred()


func _restore_stock() -> void:
    for control: Control in _old_controls():
        control.visible = true
    ui.reveal_hud()
    ui.shortcuts.rebuild()
    ui.refresh_bar()
    var options = app.modules.get("options")
    if options and options.has_method("_refresh_preferences"): options._refresh_preferences()
    if app.feeds.nested: app.monitors.workspace.refresh_dock()


# ---------- build ----------

func _build() -> void:
    var parts := {}
    if layout.shown("context"): parts.context = _context_bar()
    if layout.shown("status"): parts.status = _status_bar()
    if layout.shown("pockets"): parts.pockets = _pockets_bar()
    if layout.shown("focus"): parts.focus = _focus_bar()
    var desktop_dock: bool = app.feeds.nested and app.monitors.workspace != null
    if layout.shown("dock") and not desktop_dock: parts.dock = _island_dock()
    _desktop_dock = desktop_dock and layout.shown("dock")
    for id: String in parts:
        var bar: Control = parts[id]
        bar.gui_input.connect(_bar_input)
        _right_click_edits(bar)
        bar.minimum_size_changed.connect(_queue_place)
        _bars[id] = bar
        _built_shape[id] = _shape(id)
        # Measure in the tree, where the bar fonts and theme apply.
        bottom_root.add_child(bar)
    _place_bars()
    _queue_place()


func _queue_place() -> void:
    if _placing: return
    _placing = true
    _place_bars.call_deferred()


var _placing := false
var _desktop_dock := false


func _place_bars() -> void:
    _placing = false
    if not enabled: return
    var sizes := {}
    for id: String in _bars:
        var bar: Control = _bars[id]
        if not is_instance_valid(bar): continue
        # A bar always hugs its content. Resizing changes its shape (how many rows or
        # columns of cells, across or down), never leaves empty space inside it.
        sizes[id] = bar.get_combined_minimum_size()
    if _desktop_dock:
        sizes.dock = dock_size if dock_size.x > 0. else Vector2(Kit.of(560), Kit.n("dock_height_px"))
    if layout.shown("widgets") and layout.spot("widgets"):
        var want := layout.wanted_size("widgets", Kit.scale)
        if want.x <= 0.: want.x = Kit.n("widget_width_px")
        sizes.widgets = Vector2(maxf(want.x, Kit.n("widget_min_width_px")), maxf(want.y, Kit.n("widget_min_height_px")))
    var previous := rects.duplicate()
    rects = layout.place(sizes, Kit.screen, Kit.n("edge_px"), Kit.n("gap_px"), Kit.n("dock_gap_px"), _gesture.get("id", ""))
    for id: String in _bars:
        var bar: Control = _bars[id]
        if not is_instance_valid(bar) or not rects.has(id): continue
        var r: Rect2 = rects[id]
        var root := top_root if r.get_center().y < Kit.screen.y * .5 else bottom_root
        if bar.get_parent() != root: bar.reparent(root, false)
        bar.position = r.position.round()
        bar.size = r.size
    if is_instance_valid(_agents): _agents.queue_free()
    _agents = null
    if layout.shown("widgets") and _agents_wanted(): _build_agents()
    ui.widgets.visible = layout.shown("widgets") and ui.widgets.visible
    ui.widgets.width_px = roundi(_column_origin().size.x / Kit.density)
    ui.widgets.reflow()
    _widgets_moved()
    _draw_edit()
    if previous != rects: placed.emit()


## The dock asks where it goes. Returns a rectangle in screen pixels.
func dock_rect(size: Vector2) -> Rect2:
    var vertical := layout.down("dock")
    if size != dock_size:
        dock_size = size
        _queue_place()
    if rects.has("dock"): return Rect2(rects.dock.position, size)
    var x := (Kit.screen.x - size.x) * .5
    return Rect2(Vector2(x, Kit.screen.y - Kit.n("edge_px") - size.y), size) if not vertical else Rect2(Vector2(Kit.n("edge_px"), (Kit.screen.y - size.y) * .5), size)


func dock_vertical() -> bool:
    return layout.down("dock")


## The bars and the Agents widget in canvas units, so in-world labels can keep clear of them.
func covered_rects() -> Array:
    var out := []
    if not enabled: return out
    for id: String in _bars:
        var bar: Control = _bars[id]
        if is_instance_valid(bar) and bar.is_visible_in_tree(): out.append(bar.get_global_rect())
    if is_instance_valid(_agents) and _agents.is_visible_in_tree(): out.append(_agents.get_global_rect())
    return out


## The top row of bars in canvas units, with the bars' gap, for things that float beside
## it (agent name tags) to line up with. Empty when no bar sits along the top.
func top_row() -> Dictionary:
    var row := Rect2()
    var bars := []
    for rect: Rect2 in covered_rects():
        if rect.position.y > Kit.screen.y / Kit.density * .25: continue
        bars.append(rect)
        row = rect if not row.has_area() else row.merge(rect)
    if not row.has_area(): return {}
    return {"rect": row, "bars": bars, "gap": Kit.n("gap_px") / Kit.density, "grid": 4. / Kit.density}


func dock_shown() -> bool:
    return layout.shown("dock")


## Buttons keep right-clicks from reaching their bar, so each one without a menu of
## its own passes a right-click on as "edit layout", like the bar around it.
func _right_click_edits(node: Node) -> void:
    for child in node.get_children():
        if child is BaseButton and not child.has_meta(&"own_context"):
            (child as BaseButton).gui_input.connect(func(event: InputEvent):
                if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
                    child.accept_event()
                    edit_layout())
        _right_click_edits(child)


func _bar_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
        edit_layout()


# ---------- on-screen layout editing ----------

var editing := false
## The bar picked by the mouse or keyboard; arrows move it.
var _picked := ""
var _hot := ""
var _edit_layer: Control
var _zone_layer: Control
## A drag in progress: {kind ("move" or "size"), id, from (pointer), rect, base (layout data)}.
var _gesture := {}
var _guides := []
## The layout as it was when editing began, for Esc.
var _before := {}
var _naming := false


## Edit the layout on screen: the bars stay live and each one can be dragged
## anywhere, resized from its corner grip or moved with the keyboard. Done keeps
## the changes; Esc puts the layout back as it was.
func edit_layout() -> void:
    if app.mode: app.close_all()
    if not editing: _before = layout.to_data()
    editing = true
    _picked = ""
    _gesture = {}
    _naming = false
    queue()


## Keep the changes and leave editing.
func stop_editing() -> void:
    editing = false
    _picked = ""
    _gesture = {}
    _guides = []
    _naming = false
    _before = {}
    queue()


## Leave editing and put back the layout from before it began.
func cancel_editing() -> void:
    if _before and db:
        db.settings.bars_layout = _before.duplicate(true)
        layout.read()
        layout.save()
    stop_editing()


func open_layout_settings() -> void:
    stop_editing()
    app.open("bars_layout")


## Every bar's rectangle as the editor sees it, widgets included.
func _edit_rects() -> Dictionary:
    var out := {}
    for id: String in rects:
        if not id.begins_with("_"): out[id] = rects[id]
    if layout.shown("widgets") and not out.has("widgets"): out.widgets = _widget_rect()
    return out


func _widget_rect() -> Rect2:
    var column := _column_origin()
    var tall := float(Kit.n("widget_min_height_px"))
    if is_instance_valid(_agents): tall = maxf(tall, _agents.size.y)
    return Rect2(column.position, Vector2(column.size.x, tall))


func _draw_edit() -> void:
    if not editing:
        if is_instance_valid(_edit_layer): _edit_layer.queue_free()
        if is_instance_valid(_zone_layer): _zone_layer.queue_free()
        _edit_layer = null
        _zone_layer = null
        return
    # A faint scrim under the bars, in their own canvas layer, so nothing crosses a bar.
    if not is_instance_valid(_zone_layer) or _zone_layer.is_queued_for_deletion():
        _zone_layer = Control.new()
        _zone_layer.name = "BarsZones"
        _zone_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
        top_root.add_child(_zone_layer)
        top_root.move_child(_zone_layer, 0)
        _zone_layer.size = Kit.screen
        var scrim := ColorRect.new()
        scrim.color = Color(Kit.c("scrim"), .18)
        scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _zone_layer.add_child(scrim)
        scrim.size = Kit.screen
    # Mid-drag the handles stay alive (one of them holds the pointer); they only move.
    if _gesture and is_instance_valid(_edit_layer):
        _sync_handles()
        return
    if is_instance_valid(_edit_layer): _edit_layer.queue_free()
    _edit_layer = Control.new()
    _edit_layer.name = "BarsEdit"
    _edit_layer.mouse_filter = Control.MOUSE_FILTER_STOP
    edit_root.add_child(_edit_layer)
    _edit_layer.position = Vector2.ZERO
    _edit_layer.size = Kit.screen
    var guides := Control.new()
    guides.name = "Guides"
    guides.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _edit_layer.add_child(guides)
    for id: String in Layout.BARS:
        var placed := _edit_rects()
        if not placed.has(id): continue
        _make_handle(id)
    _edit_panel()
    _sync_handles()
    if _picked and is_instance_valid(_edit_layer.get_node_or_null("Move_" + _picked)):
        (_edit_layer.get_node("Move_" + _picked) as Control).grab_focus.call_deferred()


## A handle's outline: the navy primary ring when picked or hovered. The widget
## column can be empty, so its handle always shows the space it holds.
func _handle_face(id: String, on: bool) -> StyleBoxFlat:
    var widgets := id == "widgets"
    return Kit.box("zone_fill" if widgets else "", Kit.n("bar_radius_px"), "", false,
        "primary" if on else ("outline" if widgets else ""), Kit.of(2))


## A handle over a bar (press and drag to move it) with a grip in its corner
## (drag to resize it) and a name tag.
func _make_handle(id: String) -> void:
    var title := L10n.text(Layout.TITLES[id][0])
    var handle := Button.new()
    handle.name = "Move_" + id
    handle.tooltip_text = L10n.text("Drag to move %s. Hold Shift to place it without snapping.") % title
    handle.accessibility_name = L10n.text("Move %s") % title
    handle.accessibility_description = L10n.text("Arrow keys move it, Shift moves further, Alt with arrows resizes it.")
    handle.mouse_default_cursor_shape = Control.CURSOR_MOVE
    handle.focus_mode = Control.FOCUS_ALL
    var picked := id == _picked
    # The widget column can be empty, so its handle shows the space it holds.
    for state in ["normal", "hover", "pressed", "hover_pressed"]:
        handle.add_theme_stylebox_override(state, _handle_face(id, picked or state != "normal"))
    handle.add_theme_stylebox_override("focus", Kit.box("", Kit.n("bar_radius_px"), "", false, "ink", Kit.of(2)))
    handle.gui_input.connect(_handle_input.bind(id, "move"))
    handle.focus_entered.connect(func(): _picked = id)
    _edit_layer.add_child(handle)
    # Bars of named controls keep one shape; the others can grow into rows,
    # columns or a column of icons, and the widget column can be resized.
    var grip := Button.new()
    grip.visible = id in RESIZABLE
    grip.name = "Size_" + id
    grip.tooltip_text = L10n.text("Drag to resize %s") % title
    grip.accessibility_name = L10n.text("Resize %s") % title
    grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
    grip.focus_mode = Control.FOCUS_NONE
    var dot := Kit.box("primary", Kit.of(8), "", false, "surface", Kit.of(2))
    for state in ["normal", "hover", "pressed", "hover_pressed"]:
        grip.add_theme_stylebox_override(state, dot)
    grip.custom_minimum_size = Vector2.ONE * Kit.n("grip_px")
    grip.gui_input.connect(_handle_input.bind(id, "size"))
    _edit_layer.add_child(grip)
    var tag := PanelContainer.new()
    tag.name = "Tag_" + id
    tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
    tag.add_theme_stylebox_override("panel", Kit.padded(Kit.box("primary", Kit.of(6), "", false), Kit.of(6), Kit.of(2)))
    var tag_row := Kit.hbox(tag, Kit.of(4))
    Kit.glyph(tag_row, "move", true, "on_primary")
    Kit.label(tag_row, title.trim_suffix(" bar"), "type_label_px", "control", "on_primary")
    _edit_layer.add_child(tag)


## Move each handle, grip and tag to its bar, and draw the snap guides.
func _sync_handles() -> void:
    if not is_instance_valid(_edit_layer): return
    var placed := _edit_rects()
    for id: String in Layout.BARS:
        var handle: Control = _edit_layer.get_node_or_null("Move_" + id)
        if not handle: continue
        var r: Rect2 = placed.get(id, Rect2())
        handle.visible = placed.has(id)
        handle.position = r.position
        handle.size = r.size
        var grip: Control = _edit_layer.get_node("Size_" + id)
        grip.visible = handle.visible and id in RESIZABLE
        grip.size = grip.custom_minimum_size
        grip.position = (r.end - grip.size * .6).clamp(Vector2.ZERO, Kit.screen - grip.size)
        var tag: Control = _edit_layer.get_node("Tag_" + id)
        tag.visible = handle.visible
        tag.reset_size()
        var lift := tag.size.y * .5
        tag.position = (r.position + Vector2(r.size.x - tag.size.x - Kit.of(8), -lift)).clamp(Vector2.ZERO, Kit.screen - tag.size)
    _keep_panel_clear()
    var guides: Control = _edit_layer.get_node("Guides")
    for child in guides.get_children(): child.queue_free()
    var width := maxf(1., Kit.of(1.5))
    for g: Array in _guides:
        var line := ColorRect.new()
        line.name = "Guide"
        line.color = Kit.c("primary")
        line.mouse_filter = Control.MOUSE_FILTER_IGNORE
        guides.add_child(line)
        if g[0] == "x":
            line.position = Vector2(g[1] - width * .5, 0)
            line.size = Vector2(width, Kit.screen.y)
        else:
            line.position = Vector2(0, g[1] - width * .5)
            line.size = Vector2(Kit.screen.x, width)


func _handle_input(event: InputEvent, id: String, kind: String) -> void:
    if not editing: return
    var layer := _edit_layer.get_global_transform() if is_instance_valid(_edit_layer) else Transform2D()
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        var at: Vector2 = layer.affine_inverse() * event.global_position
        if event.pressed: begin_gesture(id, kind, at)
        else: end_gesture()
        get_viewport().set_input_as_handled()
    elif event is InputEventMouseMotion and _gesture and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
        drag_gesture(layer.affine_inverse() * event.global_position, not event.shift_pressed)
        get_viewport().set_input_as_handled()


## Start moving or resizing a bar from this pointer position (screen pixels).
func begin_gesture(id: String, kind: String, at: Vector2) -> void:
    var placed := _edit_rects()
    if not placed.has(id): return
    _picked = id
    _gesture = {"kind": kind, "id": id, "from": at, "rect": placed[id], "base": layout.to_data(), "moved": false,
        "others": placed.keys().filter(func(k): return k != id).map(func(k): return placed[k])}
    # From here every bar is free, so moving one never reshuffles a named place.
    layout.freeze(placed, Kit.screen, Kit.scale)


## Follow the pointer. With `snapping`, edges and centres pull the bar in.
func drag_gesture(at: Vector2, snapping := true) -> void:
    if not _gesture: return
    var id: String = _gesture.id
    var start: Rect2 = _gesture.rect
    var delta: Vector2 = at - _gesture.from
    if not _gesture.moved and delta.length() < Kit.of(3): return
    _gesture.moved = true
    var edge := float(Kit.n("edge_px"))
    var gap := float(Kit.n("gap_px"))
    var reach := float(Kit.n("snap_px")) if snapping else -1.
    var result: Dictionary
    if _gesture.kind == "move":
        result = Layout.snap(Rect2(start.position + delta, start.size), _gesture.others, Kit.screen, edge, gap, reach)
        layout.set_free(id, result.rect, Kit.screen, Kit.scale, true)
    else:
        var smallest := _smallest(id)
        var grown := Rect2(start.position, (start.size + delta).max(smallest))
        result = Layout.snap_size(grown, _gesture.others, Kit.screen, edge, gap, reach)
        var r: Rect2 = result.rect
        r.size = r.size.max(smallest)
        _set_size(id, r)
    _guides = result.guides
    _rebuild_if_reflowed(id)


## End a drag: keep where every bar now is. A press that never moved changes nothing.
func end_gesture() -> void:
    if not _gesture: return
    if not _gesture.moved:
        db.settings.bars_layout = _gesture.base
        layout.read()
    else:
        _commit()
    _gesture = {}
    _guides = []
    queue()


const RESIZABLE := ["dock", "pockets", "focus", "widgets"]


## The smallest a bar may get: its content for named bars, one cell for icon bars.
func _smallest(id: String) -> Vector2:
    if id == "widgets": return Vector2(Kit.n("widget_min_width_px"), Kit.n("widget_min_height_px"))
    if id in Layout.REFLOW:
        var side := float(Kit.n("dock_height_px"))
        return Vector2(side, side)
    # Focus can turn to run down as its icon alone, so it may get as narrow as it is tall.
    if id in Layout.CAN_TURN: return Vector2.ONE * Kit.n("bar_height_px")
    var bar: Control = _bars.get(id)
    return bar.get_combined_minimum_size() if is_instance_valid(bar) else Vector2(Kit.n("bar_height_px"), Kit.n("bar_height_px"))


## Give a bar a new size at its current corner. Named toolbars keep their height.
func _set_size(id: String, r: Rect2) -> void:
    if id in ["context", "status"]: r.size.y = _smallest(id).y
    layout.set_free(id, r, Kit.screen, Kit.scale)
    if id in ["context", "status"]: layout.bars[id].free.h = 0.


## Store every bar where it is now, so the neighbours a move pushed aside stay there.
func _commit() -> void:
    var placed := _edit_rects()
    for id: String in placed:
        if layout.shown(id): layout.set_free(id, placed[id], Kit.screen, Kit.scale, true)
    layout.preset = layout._matching_preset()
    layout.save()


## An icon bar resized across a cell boundary needs its cells laid out again.
var _built_shape := {}


func _rebuild_if_reflowed(id: String) -> void:
    if _shape(id) != _built_shape.get(id, [1, false]):
        if id == "dock" and _desktop_dock:
            _built_shape.dock = _shape(id)
            app.monitors.workspace.refresh_dock()
            _queue_place()
            return
        _clear()
        _build()
    else:
        _queue_place()


## What a resize can change about a bar: its lines of cells and whether it runs down.
func _shape(id: String) -> Array:
    return [_lines(id) if id in Layout.REFLOW else 1, layout.down(id)]


## Lines of apps the desktop dock runs in, for `count` apps.
func dock_lines(count: int) -> int:
    _dock_count = count
    _built_shape.dock = _shape("dock")
    return _built_shape.dock[0]


var _dock_count := 0


## Lines of cells an icon bar runs in at its stored size.
func _lines(id: String) -> int:
    var want := layout.wanted_size(id, Kit.scale)
    var extent := want.x if layout.down(id) else want.y
    var count: int = db.pocket_slots if id == "pockets" else maxi(1, _dock_count if _desktop_dock else pinned_apps().size())
    return Layout.lines_for(extent, Kit.n("cell_px") + Kit.n("cell_gap_px"), Kit.n("dock_height_px") - Kit.n("cell_px"), count)


## Keyboard editing. Tab and Shift+Tab pick the next or previous bar, arrows move
## it (Shift for a bigger step), Alt with arrows resizes it, Esc puts everything
## back, Enter keeps it. Returns true when the key was used.
func edit_key(event: InputEventKey) -> bool:
    if not editing or not event.pressed: return false
    var focus := get_viewport().gui_get_focus_owner()
    if focus is LineEdit: return false
    var key := event.keycode
    if key == KEY_ESCAPE:
        if _gesture:
            db.settings.bars_layout = _gesture.base
            layout.read()
            _gesture = {}
            _guides = []
            queue()
        else: cancel_editing()
        return true
    if key in [KEY_ENTER, KEY_KP_ENTER] and not (focus is BaseButton and not str(focus.name).begins_with("Move_")):
        stop_editing()
        return true
    var order: Array = Layout.BARS.filter(func(id): return _edit_rects().has(id))
    if key == KEY_TAB and order:
        var i := order.find(_picked)
        i = (i + (order.size() - 1 if event.shift_pressed else 1)) % order.size() if i >= 0 else (order.size() - 1 if event.shift_pressed else 0)
        pick(order[i])
        return true
    var step := Layout.key_step(key, event.shift_pressed, event.alt_pressed, Kit.n("nudge_px"), Kit.n("nudge_fast_px"))
    if not step: return false
    if not _picked and order: pick(order[0])
    if not _picked: return true
    nudge(_picked, step[0], step[1])
    return true


func pick(id: String) -> void:
    _picked = id
    if not is_instance_valid(_edit_layer): return
    for child in _edit_layer.get_children():
        if str(child.name).begins_with("Move_"):
            var on: bool = str(child.name) == "Move_" + id
            (child as Button).add_theme_stylebox_override("normal", _handle_face(str(child.name).trim_prefix("Move_"), on))
            if on: (child as Control).grab_focus()


## Move a bar by `move` and grow it by `grow` (screen pixels), then keep it.
func nudge(id: String, move: Vector2, grow: Vector2) -> void:
    var placed := _edit_rects()
    if not placed.has(id): return
    layout.freeze(placed, Kit.screen, Kit.scale)
    var r: Rect2 = placed[id]
    if grow: _set_size(id, Rect2(r.position, (r.size + grow).max(_smallest(id))))
    else: layout.set_free(id, Rect2(r.position + move, r.size), Kit.screen, Kit.scale, true)
    _gesture = {"kind": "key", "id": id}
    _clear()
    _build()
    _gesture = {}
    _commit()
    queue()


## Put a bar into a named place. Side places run icon bars down; other places run them across.
func drop(id: String, zone: String) -> void:
    if id == "widgets" and zone not in ["left_side", "right_side"]: return
    var down := zone in ["left_side", "right_side"]
    layout.set_bar(id, zone, "down" if down else "across", true)
    queue()


## The eight named places, in screen pixels. Presets put bars in them.
func zone_rect(zone: String) -> Rect2:
    var e := float(Kit.n("edge_px"))
    var s := Kit.screen
    var band := float(Kit.of(118))
    var third := (s.x - 2. * e) / 3.
    var side := float(Kit.of(138))
    match zone:
        "top_left": return Rect2(e, e, third - e * .5, band)
        "top_centre": return Rect2(e + third + e * .5, e, third - e, band)
        "top_right": return Rect2(e + 2. * third + e * .5, e, third - e * .5, band)
        "bottom_left": return Rect2(e, s.y - e - band, third - e * .5, band)
        "bottom_centre": return Rect2(e + third + e * .5, s.y - e - band, third - e, band)
        "bottom_right": return Rect2(e + 2. * third + e * .5, s.y - e - band, third - e * .5, band)
        "left_side": return Rect2(e, 2. * e + band, side, s.y - 4. * e - 2. * band)
        _: return Rect2(s.x - e - side, 2. * e + band, side, s.y - 4. * e - 2. * band)


func _edit_panel() -> void:
    var panel := PanelContainer.new()
    panel.name = "EditLayoutPanel"
    panel.add_theme_stylebox_override("panel", Kit.padded(Kit.box("surface", Kit.n("card_radius_px"), "window"), Kit.of(16)))
    panel.custom_minimum_size.x = Kit.of(600)
    _edit_layer.add_child(panel)
    var col := Kit.vbox(panel, Kit.of(10))
    var head := Kit.hbox(col, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
    Kit.label(head, L10n.text("Edit layout"), "type_window_px", "title").size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var more := Kit.button(head, "plain", open_layout_settings, true, L10n.text("Every bar, its place and direction"))
    Kit.content(more, "sl", L10n.text("All settings"), "", "", true)
    var reset := Kit.button(head, "sec", func():
        layout.apply_preset("default")
        queue(), true, L10n.text("Reset to the default layout"))
    reset.name = "LayoutReset"
    Kit.content(reset, "undo", L10n.text("Reset"), "", "", true)
    var cancel := Kit.button(head, "sec", cancel_editing, true, L10n.text("Cancel: put the layout back") + "    Esc")
    cancel.name = "LayoutCancel"
    Kit.content(cancel, "", L10n.text("Cancel"), "", "Esc", true)
    var done := Kit.button(head, "pri", stop_editing, true, L10n.text("Done: keep this layout"))
    done.name = "LayoutDone"
    Kit.content(done, "check", L10n.text("Done"), "", "", true)
    Kit.label(col, L10n.text("Start from"), "type_secondary_px", "control", "soft")
    var list := layout.preset_list()
    var row := Kit.hbox(col, Kit.of(8), BoxContainer.ALIGNMENT_BEGIN)
    var built: Array = list.filter(func(p): return p[0] in Layout.PRESETS)
    var presets := menu._segmented(row, built.map(func(p): return p[1]), built.map(func(p): return p[0]).find(layout.preset), func(i: int):
        layout.apply_preset(built[i][0])
        queue())
    presets.name = "LayoutPresets"
    var mine: Array = list.filter(func(p): return p[0] not in Layout.PRESETS)
    if mine:
        var yours := menu._segmented(col, mine.map(func(p): return p[1]), mine.map(func(p): return p[0]).find(layout.preset), func(i: int):
            layout.apply_preset(mine[i][0])
            queue())
        yours.name = "LayoutSaved"
    if _naming:
        var line := Kit.hbox(col, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
        var field := MenuWindow._search_box(line, "PresetName", L10n.text("Name this layout"))
        field.accessibility_name = L10n.text("Preset name")
        field.max_length = 40
        field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        var keep := func():
            if layout.save_preset(field.text):
                _naming = false
                queue()
            else: field.select_all()
        field.text_submitted.connect(func(_text: String): keep.call())
        field.gui_input.connect(func(e: InputEvent):
            if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
                _naming = false
                field.accept_event()
                queue())
        var save := Kit.button(line, "pri", keep, true, L10n.text("Save this layout as a preset"))
        save.name = "PresetSave"
        Kit.content(save, "check", L10n.text("Save"), "", "", true)
        field.grab_focus.call_deferred()
    else:
        var save_as := Kit.button(row, "plain", func():
            _naming = true
            queue(), true, L10n.text("Keep this layout as a preset of your own"))
        save_as.name = "LayoutSaveAs"
        Kit.content(save_as, "plus", L10n.text("Save as preset…"), "", "", true)
        save_as.disabled = layout.saved.size() >= Layout.SAVED_LIMIT and layout.preset not in layout.saved
    var hint := Kit.label(col, L10n.text(HINT_FULL), "type_secondary_px", "body", "soft")
    hint.name = "LayoutHint"
    hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    hint.custom_minimum_size.x = Kit.of(568)
    hint.tooltip_text = L10n.text(HINT_FULL)
    hint.mouse_filter = Control.MOUSE_FILTER_PASS
    # The wrapped hint only knows its height after layout, so place the panel
    # again whenever its size settles or changes.
    panel.resized.connect(_fit_panel.bind(panel))
    panel.reset_size()
    _fit_panel(panel)


const HINT_FULL := "Drag a bar anywhere. Drag the corner dot on the dock, Pockets, Focus or widgets to change their shape. Bars snap to edges, centres and each other; hold Shift to place freely. Tab picks a bar, arrows move it, Alt and arrows reshape it."
const HINT_SHORT := "Drag to move, corner dot to reshape. Shift: no snap. Tab, arrows, Alt+arrows."


## Keeps the whole panel inside the safe area (the screen less edge_px). When no
## clear spot fits the full panel, the help text collapses to one line (the full
## text stays in its tooltip).
func _fit_panel(panel: Control) -> void:
    if not is_instance_valid(panel) or panel.is_queued_for_deletion(): return
    var hint: Label = panel.find_child("LayoutHint", true, false)
    var edge := float(Kit.n("edge_px"))
    var safe := Kit.screen - Vector2(edge, edge) * 2.
    if hint and hint.text == L10n.text(HINT_FULL) and (panel.size.y > safe.y * .5 or not _clear_spot(panel.size)):
        hint.text = L10n.text(HINT_SHORT)
        hint.autowrap_mode = TextServer.AUTOWRAP_OFF
        hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        panel.reset_size()
        return   # resized fires again with the smaller size
    panel.position = _panel_spot(panel.size)


## The panel's safe-area rect, for checks.
func panel_rect() -> Rect2:
    var panel: Control = _edit_layer.get_node_or_null("EditLayoutPanel") if is_instance_valid(_edit_layer) else null
    return Rect2(panel.position, panel.size) if panel else Rect2()


func safe_rect() -> Rect2:
    var edge := float(Kit.n("edge_px"))
    return Rect2(Vector2(edge, edge), Kit.screen - Vector2(edge, edge) * 2.)


func _clear_spot(size: Vector2) -> bool:
    var at := _panel_spot(size)
    var r := Rect2(at, size).grow(Kit.n("gap_px"))
    return _edit_rects().values().all(func(t: Rect2): return not r.intersects(t))


## Where the editing panel goes. It never covers the picked bar: of the spots that
## keep it off every bar (the middle, the four edges and the corners), it takes the
## one furthest from the picked bar, or the middle when none is picked. If no spot
## is clear of every bar, it takes the furthest one clear of the picked bar.
func _panel_spot(size: Vector2) -> Vector2:
    var placed := _edit_rects()
    var taken: Array = placed.values()
    var edge := float(Kit.n("edge_px"))
    var room := Kit.screen - size - Vector2(edge, edge) * 2.
    var spots := []
    for y: float in [.5, 0., 1.]:
        for x: float in [.5, 0., 1.]:
            spots.append((Vector2(edge, edge) + room * Vector2(x, y)).round())
    var picked: Rect2 = placed.get(_picked, Rect2())
    var far := func(at: Vector2) -> float:
        if not _picked: return -at.distance_to(spots[0])
        return Rect2(at, size).get_center().distance_to(picked.get_center())
    var best: Vector2 = spots[0]
    var best_score := -INF
    for pass_index in 2:
        for at: Vector2 in spots:
            var r := Rect2(at, size).grow(Kit.n("gap_px"))
            var clear: bool = taken.all(func(t: Rect2): return not r.intersects(t)) if pass_index == 0 else not (_picked and r.intersects(picked))
            if clear and far.call(at) > best_score:
                best_score = far.call(at)
                best = at
        if best_score > -INF: break
    # Never past the safe area, even when the panel is larger than the room left.
    return best.clamp(Vector2(edge, edge), (Kit.screen - size - Vector2(edge, edge)).max(Vector2(edge, edge)))


## Mid-drag, move the panel when the bar being moved comes under it.
func _keep_panel_clear() -> void:
    var panel: Control = _edit_layer.get_node_or_null("EditLayoutPanel")
    if not panel or not _picked: return
    var picked: Rect2 = _edit_rects().get(_picked, Rect2())
    if Rect2(panel.position, panel.size).grow(Kit.n("gap_px")).intersects(picked):
        panel.position = _panel_spot(panel.size)


## Esc closes the open switcher, else cancels layout editing. Returns true when used.
func escape() -> bool:
    if is_instance_valid(_popup) and not _popup.is_queued_for_deletion():
        close_popup()
        return true
    if editing:
        cancel_editing()
        return true
    return false


# Editing keys go first, before the desktop's shortcuts and the buttons' own focus moves.
func _input(event: InputEvent) -> void:
    if editing and event is InputEventKey and edit_key(event):
        get_viewport().set_input_as_handled()


func open_menu(page := "") -> void:
    app.open("menu", {"page": page} if page else {})


func _bar(name: String) -> PanelContainer:
    var p := Kit.panel(null, "surface", Kit.n("bar_radius_px"), "float", Kit.n("bar_padding_px"), 0)
    p.name = name
    p.custom_minimum_size.y = Kit.n("bar_height_px")
    return p


func _row(bar: Control) -> HBoxContainer:
    return Kit.hbox(bar, Kit.n("bar_spacing_px"), BoxContainer.ALIGNMENT_CENTER)


# ---------- context bar ----------

func _context_bar() -> Control:
    var bar := _bar("BarsContext")
    var row := _row(bar)
    var menu := Kit.button(row, "plain", open_menu.bind(""), false, L10n.text("Menu") + "    Tab")
    menu.name = "BarsMenu"
    Kit.content(menu, "menu", L10n.text("Menu"), "", "Tab")
    Kit.divider(row)
    var place := current_place()
    var place_button := _switch_button(row, "BarsPlace", L10n.text("Place", &"location"), place.name, _place_art(place, 32))
    place_button.pressed.connect(_open_switcher.bind("place", place_button))
    Kit.divider(row)
    var person := _current_character()
    var character_button := _switch_button(row, "BarsCharacter", L10n.text("Character"), person.name, character_face(null, person, 32, true))
    character_button.pressed.connect(_open_switcher.bind("character", character_button))
    if has_projects():
        Kit.divider(row)
        var project: Dictionary = db.project()
        var project_button := _switch_button(row, "BarsProject", L10n.text("Project"), project.get("name", L10n.text("Personal")), Kit.tile_rect(null, "brief", "k", 32))
        project_button.pressed.connect(_open_switcher.bind("project", project_button))
    return bar


## Where the player is: an island by its own name, or a location the way Travel lists it.
func current_place() -> Dictionary:
    var place: Dictionary = app.locations.destination(app.locations.current_instance())
    return place if place else app.locations.current_entry().merged({"kind": app.locations.current()})


## Every destination in Travel, the current one first.
func places() -> Array[Dictionary]:
    var here: String = app.locations.current_instance()
    var list: Array[Dictionary] = app.locations.destinations()
    list.sort_custom(func(a, b):
        if (a.id == here) != (b.id == here): return a.id == here
        return a.name.naturalnocasecmp_to(b.name) < 0)
    return list


## One project needs no switcher, so the bars and the Menu leave it out.
func has_projects() -> bool:
    return db.projects.size() > 1


func _switch_button(row: Control, id: String, kind: String, title: String, art: Control) -> Button:
    var b := Kit.button(row, "plain", Callable(), false, "%s · %s" % [kind, title])
    b.name = id
    var content := Kit.hbox(b, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
    content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    content.offset_left = Kit.of(6)
    content.offset_right = -Kit.of(10)
    content.add_child(art)
    var stack := Kit.two_lines(content)
    Kit.label(stack, title if title.length() <= 22 else title.left(21) + "…", "type_control_px", "control")
    if not Kit.narrow(): Kit.label(stack, kind, "type_label_px", "body", "soft")
    Kit.glyph(content, "dn", true, "ink")
    if title.length() <= 22 and not Kit.narrow(): b.tooltip_text = ""
    Kit.fit_width(b, content, Kit.of(8))
    return b


func _place_art(place: Dictionary, side: float) -> Control:
    var kind := str(place.get("kind", ""))
    return Kit.tile_rect(null, {"island": "palm", "office": "bldg", "moon": "moon"}.get(kind, "cols"),
        "w" if kind == "island" else ("n" if kind == "moon" else "k"), side)


## Kitt and every playable character from enabled plugins, from the same roster as Player characters.
func characters() -> Array[Dictionary]:
    var people: Array[Dictionary] = [{"key": "player", "name": L10n.text("Kitt"), "icon": null}]
    for entry: Dictionary in app.plugins.player_characters.available():
        people.append({"key": entry.id, "name": entry.name, "icon": null})
    return people


func _current_character() -> Dictionary:
    var current: String = app.plugins.player_characters.current if app.plugins.player_characters.current else "player"
    for person: Dictionary in characters():
        if person.key == current: return person
    return characters()[0]


func _face_texture(person: Dictionary) -> Texture2D:
    if person.get("icon") is Texture2D: return person.icon
    if person.get("key", "") == "player": return _load(KITT_FACE)
    return null


## A face for a character: plugin icons are already faces; Kitt's picture is full height.
func character_face(parent: Node, person: Dictionary, side: float, square := false) -> Control:
    var whole: bool = person.get("key", "") == "player" and not person.get("icon") is Texture2D
    return Kit.face(parent, _face_texture(person), side, _face_backdrop(person), FACE_FRAMES[KITT_FACE] if whole else {}, square)


func _face_backdrop(person: Dictionary) -> Color:
    return Color("#cfe6e4") if person.get("key", "") == "player" else Color("#e7e2f3")


func _load(path: String) -> Texture2D:
    if _textures.has(path): return _textures[path]
    var texture: Texture2D = load(path) if ResourceLoader.exists(path) else null
    _textures[path] = texture
    return texture


# ---------- status bar ----------

func _status_bar() -> Control:
    var bar := _bar("BarsStatus")
    var row := _row(bar)
    var search := Kit.button(row, "plain", app.open.bind("quick_find"), false, L10n.text("Search") + "    " + ui.key_hint("launcher", "Ctrl Space"))
    search.name = "BarsSearch"
    search.custom_minimum_size.x = Kit.n("control_px")
    Kit.content(search, "srch")
    var bell := Kit.button(row, "plain", Callable(), false, L10n.text("Notifications"))
    bell.pressed.connect(_open_switcher.bind("bell", bell))
    bell.name = "BarsBell"
    bell.custom_minimum_size.x = Kit.n("control_px")
    Kit.content(bell, "bell")
    # Status icons go without tooltips, as in a menu bar: one would sit over the
    # clock's date. Their accessible names keep the words and the key.
    search.tooltip_text = ""
    _bell_count = Control.new()
    _bell_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
    bell.add_child(_bell_count)
    _update_bell()
    Kit.divider(row)
    var clock := Kit.button(row, "plain", app.open.bind("settings", {"category": "environment"}), false, L10n.text("Time and weather"))
    clock.name = "BarsClock"
    var stack := Kit.two_lines(clock)
    var frame: Control = stack.get_parent()
    frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    frame.offset_left = Kit.of(12)
    frame.offset_right = -Kit.of(12)
    _clock_time = Kit.label(stack, "00:00", "type_control_px", "control")
    _clock_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _clock_date = Kit.label(stack, "", "type_label_px", "body", "soft")
    _clock_date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _clock_date.visible = not Kit.narrow()
    _tick_clock()
    Kit.fit_width(clock, frame, Kit.of(12))
    Kit.divider(row)
    var settings := Kit.button(row, "plain", app.open.bind("settings"), false, L10n.text("Settings") + "    Esc")
    settings.name = "BarsSettings"
    Kit.content(settings, "gear", L10n.text("Settings"), "", "Esc")
    return bar


func _update_bell() -> void:
    if not is_instance_valid(_bell_count): return
    for child in _bell_count.get_children(): child.queue_free()
    var count := _agents_waiting().size()
    var bell := _bell_count.get_parent() as Control
    if count > 0:
        var badge := PanelContainer.new()
        var style := Kit.padded(Kit.box("sun", Kit.of(9), "", false, "surface", Kit.of(2)), Kit.of(4), 0)
        badge.add_theme_stylebox_override("panel", style)
        badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
        var l := Kit.label(badge, str(count) if count < 100 else "99+", "type_key_px", "title", "sun_ink")
        l.add_theme_font_size_override(&"font_size", Kit.type(12))
        l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        badge.custom_minimum_size = Vector2(Kit.of(18), Kit.of(18))
        _bell_count.add_child(badge)
        badge.reset_size()
        badge.position = Vector2(Kit.n("control_px") - Kit.of(2) - badge.size.x, Kit.of(4) - Kit.of(2))
        bell.accessibility_name = L10n.text("Notifications · %d new") % count
    else:
        bell.accessibility_name = L10n.text("Notifications")
    bell.tooltip_text = ""


func _tick_clock() -> void:
    if not is_instance_valid(_clock_time): return
    var now: Dictionary = ui.local_datetime()
    _clock_time.text = "%02d:%02d" % [now.hour, now.minute]
    _clock_date.text = L10n.date_label(now, true)


# ---------- Focus ----------

func _focus_bar() -> Control:
    var bar := _bar("BarsFocus")
    var row := _row(bar)
    var key: String = ui.key_hint("screens", "F8")
    var focus := Kit.button(row, "plain", _focus, false, L10n.text("Focus: hide the island and keep work on screen") + "    " + key)
    focus.name = "BarsFocusButton"
    if layout.down("focus"):
        focus.custom_minimum_size.x = Kit.n("control_px")
        Kit.content(focus, "eye")
    else:
        Kit.content(focus, "eye", L10n.text("Focus", &"mode"), "", key)
    return bar


func _focus() -> void:
    if app.has_method("open_desktop"): app.open_desktop()


# ---------- Pockets ----------

func _pocket_entries() -> Array:
    var entries := []
    var slots: Array = db.pocket_bar()
    for i in slots.size():
        var id: String = slots[i]
        var hint: String = ui.key_hint("slot%d" % (i + 1), str((i + 1) % 10))
        var entry := {"number": i + 1, "action": app.hotkey.bind(i)}
        if not id:
            entry.empty = true
            entry.tip = L10n.text("Pocket %d is empty · drop a file or item here") % (i + 1)
        elif not db.item_available(id):
            entry.reserved = true
            entry.tip = L10n.text("Pocket %d · reserved in another place") % (i + 1)
        else:
            var object: Dictionary = db.objects.get(id, {})
            var title: String = db.title(id)
            var art := _item_icon(object)
            var photo: bool = str(object.get("kind", "")) == "photo" and object.has("asset")
            if photo: entry.merge({"texture": Art.item(db, object), "photo": true})
            elif art: entry.merge({"icon": art[0], "tone": art[1]})
            else: entry.texture = Art.item(db, object)
            entry.held = id == db.hand
            entry.tip = "%s%s    %s" % [title, L10n.text(" · in hand") if entry.held else "", hint]
        entries.append(entry)
    return entries


func _item_icon(object: Dictionary) -> Array:
    for key: String in [str(object.get("kind", "")), str(object.get("type", "")), str(object.get("id", ""))]:
        for kind: String in ITEM_ICONS:
            if key == kind or key.begins_with(kind): return ITEM_ICONS[kind]
    return []


func _pockets_bar() -> Control:
    var vertical := layout.down("pockets")
    var bar := DockView.shell(null, vertical, "BarsPockets")
    var row := Kit.box_for(vertical, bar, Kit.of(4) if vertical else Kit.n("dock_spacing_px"))
    var lines := _lines("pockets")
    var cells := DockView.cells(row, vertical, lines, db.pocket_slots)
    cells.name = "PocketSlots"
    for entry: Dictionary in _pocket_entries():
        var slot := DockView.cell(cells, entry)
        slot.name = "Pocket%d" % entry.number
    Kit.divider(row, vertical)
    var all := Kit.button(row, "plain", app.open.bind("bag"), false, L10n.text("Everything in your pockets") + "    " + ui.key_hint("bag", "I"))
    all.name = "BarsPocketsOpen"
    if vertical:
        all.custom_minimum_size.x = Kit.n("control_px")
        Kit.content(all, "archive")
    else:
        Kit.content(all, "archive", L10n.text("Pockets"))
    _pocket_key = str(db.pocket_bar()) + db.hand
    return bar


func _pockets_changed() -> void:
    if not enabled: return
    var key: String = str(db.pocket_bar()) + db.hand
    if key != _pocket_key: queue()


# ---------- dock without a desktop ----------

## The dock's pinned apps, the player's bottom HUD pins. The Apps button
## already opens the launcher, so launcher pins are left out.
func pinned_apps() -> Array:
    var apps := []
    var pins: Dictionary = ui.shortcuts.pins
    for id: String in pins.get("bottom", []):
        if id in ["launcher", "quick_find", "app_library"]: continue
        var action: Array = ui.shortcuts.actions.get(id, [id.capitalize(), id])
        var art := DockView.app_icon(id)
        var hint: String = ui.key_hint(id, "")
        var entry := {"pin": id, "tip": str(action[0]) + ("    " + hint if hint else ""), "action": ui.shortcuts._activate.bind(id)}
        if art: entry.merge({"icon": art[0], "tone": art[1]})
        else: entry.texture = ui.shortcut_texture(str(action[1]))
        apps.append(entry)
    return apps


func _island_dock() -> Control:
    return DockView.dock(null, {"apps": pinned_apps(), "apps_action": app.open.bind("quick_find"), "options": layout.options,
        "apps_key": ui.key_hint("launcher", ""), "lines": _lines("dock")}, layout.down("dock"))


# ---------- Agents widget ----------

func _agent_rows() -> Array:
    var rows := []
    var crew = app.modules.get("crew")
    if not crew: return rows
    for worker in crew.workers.values():
        if worker.dismissed: continue
        # Only an agent with work in progress is working; an idle one is ready.
        var state := "ask" if worker.live == "question" else ("run" if worker.working() else ("done" if worker.live == "done" else "ready"))
        var text := L10n.text(Activity.label(worker.status()))
        # The pill already says Ready; the line under the name says what that means.
        if worker.live == "ready": text = L10n.text("Waiting for a task")
        rows.append({"name": worker.name, "title": _agent_title(worker), "model": worker.model, "task": text,
            "where": _project_name(worker.project), "state": state, "read": worker.reviewed})
    var order := ["ask", "run", "ready", "done"]
    rows.sort_custom(func(a, b): return order.find(a.state) < order.find(b.state))
    return rows


## Whether the Agents card has something to say: an agent working or asking, or one
## that finished in the last AGENTS_LINGER_MS. The bell keeps the ones waiting on you.
func _agents_wanted(rows := _agent_rows()) -> bool:
    var now := Time.get_ticks_msec()
    if rows.any(func(r): return r.state in ["ask", "run"]):
        _agents_until = now + AGENTS_LINGER_MS
        return true
    if now >= _agents_until: return false
    if not _agents_timer or _agents_timer.time_left <= 0.:
        _agents_timer = get_tree().create_timer((_agents_until - now) / 1000. + .05)
        _agents_timer.timeout.connect(_queue_place)
    return true


func _agent_title(worker) -> String:
    var source := str(worker.source)
    return source if source else str(worker.model).capitalize()


## Agents that asked something, then ones whose finished work has not been read.
func _agents_waiting() -> Array:
    return _agent_rows().filter(func(r): return r.state == "ask" or (r.state == "done" and not r.read))


## Go to an agent's conversation the way its name tag does.
func open_agent(visitor: String) -> void:
    var crew = app.modules.get("crew")
    if crew: crew.open(visitor)


## What the card is built from. The line under each name is not part of it.
func _shape_of(rows: Array) -> String:
    return str(rows.map(func(r): return [r.name, r.title, r.model, r.where, r.state, r.read]))


## Agents announce no changes here, so look at them each second.
## They change tool every few seconds: write that line in place, and place the card again
## only when an agent arrives, leaves or changes state. Neither closes an open popup.
func _poll_agents() -> void:
    var rows := _agent_rows()
    var wanted: bool = layout.shown("widgets") and _agents_wanted(rows)
    var key := str(rows)
    if key == _agent_key: return
    _agent_key = key
    var shape := _shape_of(rows)
    if shape != _agent_shape:
        _agent_shape = shape
        _update_bell()
        if wanted or is_instance_valid(_agents): _queue_place()
        return
    if not is_instance_valid(_agents): return
    for i in mini(rows.size(), _agent_buttons.size()):
        _describe_agent(_agent_buttons[i], rows[i])


func _build_agents() -> void:
    var rows := _agent_rows()
    _agent_key = str(rows)
    _agent_shape = _shape_of(rows)
    _agent_buttons.clear()
    var widget := PanelContainer.new()
    widget.name = "BarsAgents"
    var style := Kit.box("surface", Kit.n("card_radius_px"), "float")
    style.content_margin_left = Kit.of(8)
    style.content_margin_right = Kit.of(8)
    style.content_margin_top = Kit.of(12)
    style.content_margin_bottom = Kit.of(8)
    widget.add_theme_stylebox_override("panel", style)
    var column := _column_origin()
    widget.custom_minimum_size.x = column.size.x
    widget.mouse_filter = Control.MOUSE_FILTER_STOP
    widget.gui_input.connect(_bar_input)
    var col := Kit.vbox(widget, 0)
    var head := Kit.hbox(col, Kit.of(12))
    var head_pad := MarginContainer.new()
    head.add_theme_constant_override(&"separation", Kit.of(12))
    var title := Kit.label(head, L10n.text("Agents"), "type_control_px", "title")
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var working := rows.filter(func(r): return r.state == "run").size()
    var asking := rows.filter(func(r): return r.state == "ask").size()
    var parts := []
    if working: parts.append(L10n.text("%d working") % working)
    if asking: parts.append(L10n.plural("%d needs you", "%d need you", asking) % asking)
    if not parts and rows: parts.append(L10n.plural("%d agent", "%d agents", rows.size()) % rows.size())
    Kit.label(head, " · ".join(parts) if parts else L10n.text("No agents yet"), "type_label_px", "body", "soft")
    head_pad.queue_free()
    var head_margin := MarginContainer.new()
    head.reparent(head_margin)
    head_margin.add_theme_constant_override(&"margin_left", Kit.of(8))
    head_margin.add_theme_constant_override(&"margin_right", Kit.of(8))
    head_margin.add_theme_constant_override(&"margin_bottom", Kit.of(6))
    col.add_child(head_margin)
    col.move_child(head_margin, 0)
    if not rows:
        var empty := Kit.label(col, L10n.text("Agents you start show here, wherever they work."), "type_secondary_px", "body", "soft")
        empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        var m := MarginContainer.new()
        empty.reparent(m)
        m.add_theme_constant_override(&"margin_left", Kit.of(8))
        m.add_theme_constant_override(&"margin_right", Kit.of(8))
        m.add_theme_constant_override(&"margin_bottom", Kit.of(6))
        col.add_child(m)
    for row: Dictionary in rows.slice(0, 6):
        var button := _agent_row(row)
        col.add_child(button)
        _agent_buttons.append(button)
    var settings := _list_button("gear", L10n.text("Agent settings"), "", app.open.bind("settings", {"category": "agents"}), Kit.of(36))
    settings.name = "BarsAgentSettings"
    col.add_child(settings)
    top_root.add_child(widget)
    widget.reset_size()
    widget.position = column.position
    widget.size = Vector2(column.size.x, widget.get_combined_minimum_size().y)
    # Wrapped lines learn their width a frame later: hug the content again then.
    (func(): if is_instance_valid(widget):
        widget.size.y = 0.
        widget.size = Vector2(column.size.x, widget.get_combined_minimum_size().y)).call_deferred()
    _agents = widget
    _right_click_edits(widget)


func _column_origin() -> Rect2:
    if rects.has("widgets"): return Rect2(rects.widgets.position, Vector2(rects.widgets.size.x, 0))
    var edge := Kit.n("edge_px")
    var top: float = edge + rects.get("_top_band", Kit.n("bar_height_px")) + edge
    var width := Kit.n("widget_width_px")
    var x := Kit.screen.x - edge - width
    if layout.zone("widgets") == "left_side":
        x = edge
        if layout.zone("dock") == "left_side" and rects.has("dock"): x = rects.dock.end.x + Kit.n("gap_px")
    # Under a bar in the same corner, the column takes that bar's edges, so the
    # widgets line up with it. It never gets narrower than the widget width.
    var above := "status" if layout.zone("widgets") == "right_side" else "context"
    var corner := "top_right" if above == "status" else "top_left"
    if rects.has(above) and layout.zone(above) == corner and layout.shown(above):
        var bar: Rect2 = rects[above]
        if bar.size.x >= width and bar.size.x <= width * 1.5:
            width = int(bar.size.x)
            x = bar.position.x
    return Rect2(Vector2(x, top), Vector2(width, 0))


func _agent_row(row: Dictionary) -> Button:
    var b := _row_button(Kit.n("agent_row_px"))
    b.name = "Agent_" + str(row.name).validate_node_name()
    var line := Kit.hbox(b, Kit.of(10), BoxContainer.ALIGNMENT_BEGIN)
    line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    line.offset_left = Kit.of(8)
    line.offset_right = -Kit.of(8)
    var face_holder := Control.new()
    face_holder.custom_minimum_size = Vector2.ONE * Kit.of(32)
    face_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    face_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
    line.add_child(face_holder)
    var portrait: String = PORTRAITS.get(row.model, HERMES_FACE if str(row.title).to_lower().contains("hermes") else "")
    var face := Kit.face(face_holder, _load(portrait), 32, Color("#f3e3cc"), FACE_FRAMES.get(portrait, {}))
    face.position = Vector2.ZERO
    var dot := Panel.new()
    dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var dot_style := Kit.box({"run": "status_running", "ask": "status_asking", "ready": "status_running", "done": "status_done"}[row.state], Kit.of(6), "", false, "surface", Kit.of(2))
    dot.add_theme_stylebox_override("panel", dot_style)
    face_holder.add_child(dot)
    dot.size = Vector2.ONE * Kit.of(11)
    dot.position = Vector2.ONE * (Kit.of(32) + Kit.of(2) - Kit.of(11))
    var text := Kit.vbox(line, Kit.of(1), BoxContainer.ALIGNMENT_CENTER)
    text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var top := Kit.hbox(text, Kit.of(4))
    Kit.label(top, row.title, "type_secondary_px", "control").add_theme_font_size_override(&"font_size", Kit.type(13.5))
    Kit.trim(Kit.label(top, "· " + str(row.where), "type_label_px", "body", "soft")).add_theme_font_size_override(&"font_size", Kit.type(12))
    b.set_meta(&"task", Kit.trim(Kit.label(text, row.task, "type_secondary_px", "body", "soft")))
    _describe_agent(b, row)
    match row.state:
        "ask": Kit.pill(line, L10n.text("Needs you"), true)
        "done": Kit.pill(line, L10n.text("Done", &"state"))
        "ready": Kit.pill(line, L10n.text("Ready"))
        _: Kit.pill(line, L10n.text("Working"))
    Kit.fit_height(b, line, Kit.of(12))
    b.gui_input.connect(_agent_input.bind(str(row.name)))
    return b


func _describe_agent(b: Button, row: Dictionary) -> void:
    b.get_meta(&"task").text = row.task
    b.tooltip_text = "%s · %s\n%s" % [row.title, row.task, L10n.text("Click to go to it · double-click to open its window")]
    b.accessibility_name = "%s, %s, %s" % [row.title, row.task, row.where]


func _agent_input(event: InputEvent, visitor: String) -> void:
    if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed): return
    var crew = app.modules.get("crew")
    if not crew: return
    if event.double_click:
        crew.open(visitor)
    elif crew.by_visitor.has(visitor) and app.has_method("approach"):
        app.approach("@" + visitor, func(): pass)
    else:
        crew.open(visitor)


func _row_button(height: int) -> Button:
    var b := Button.new()
    b.custom_minimum_size.y = height
    b.focus_mode = Control.FOCUS_ALL
    b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    var radius := Kit.of(10)
    b.add_theme_stylebox_override("normal", Kit.box("", radius, "", false))
    b.add_theme_stylebox_override("hover", Kit.box("hover", radius, "", false))
    b.add_theme_stylebox_override("pressed", Kit.box("selected", radius, "", false))
    b.add_theme_stylebox_override("hover_pressed", Kit.box("selected", radius, "", false))
    var ring := Kit.box("", radius, "", false, "ink", Kit.of(2))
    b.add_theme_stylebox_override("focus", ring)
    return b


func _list_button(icon_id: String, words: String, key: String, action: Callable, height: int) -> Button:
    var b := _row_button(height)
    if action.is_valid(): b.pressed.connect(action)
    b.accessibility_name = words + ("    " + key if key else "")
    var line := Kit.hbox(b, Kit.of(12), BoxContainer.ALIGNMENT_BEGIN)
    line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    line.offset_left = Kit.of(10)
    line.offset_right = -Kit.of(10)
    Kit.glyph(line, icon_id, true, "soft")
    Kit.label(line, words, "type_secondary_px", "control", "soft").size_flags_horizontal = Control.SIZE_EXPAND_FILL
    if key: Kit.keycap(line, key)
    return b


# ---------- widget column ----------

func widget_space() -> Rect2:
    var origin := _column_origin()
    var top := origin.position.y
    if is_instance_valid(_agents): top = _agents.position.y + _agents.size.y + Kit.n("gap_px")
    var bottom: float = Kit.screen.y - Kit.n("edge_px") - rects.get("_bottom_band", Kit.n("dock_height_px")) - Kit.n("gap_px")
    # A column the player sized ends where they left it.
    if rects.has("widgets") and layout.spot("widgets").get("h", 0.) > 0.: bottom = rects.widgets.end.y
    var d := Kit.density
    return Rect2(Vector2(origin.position.x, top) / d, Vector2(origin.size.x, maxf(1., bottom - top)) / d)


func _widgets_moved() -> void:
    if not enabled or _widgets_moving or not ui.widgets.visible: return
    _widgets_moving = true
    var space := widget_space()
    ui.widgets.position = space.position
    _widgets_moving = false


# ---------- switchers ----------

## Rows a switcher shows; its foot opens the full list.
const SWITCHER_ROWS := 6


func _open_switcher(kind: String, anchor: Control) -> void:
    if is_instance_valid(_popup):
        var same: bool = _popup.get_meta("kind", "") == kind
        close_popup()
        if same: return
    var catcher := Control.new()
    catcher.name = "BarsPopup"
    catcher.mouse_filter = Control.MOUSE_FILTER_STOP
    catcher.set_meta("kind", kind)
    float_root.add_child(catcher)
    catcher.position = Vector2.ZERO
    catcher.size = Kit.screen
    catcher.gui_input.connect(func(event: InputEvent):
        if event is InputEventMouseButton and event.pressed: close_popup())
    _popup = catcher
    anchor.add_theme_stylebox_override("normal", anchor.get_theme_stylebox("pressed"))
    catcher.tree_exiting.connect(func():
        if is_instance_valid(anchor): Kit.style_button(anchor, "plain"))
    var pop := PanelContainer.new()
    pop.add_theme_stylebox_override("panel", Kit.padded(Kit.box("surface", Kit.n("card_radius_px"), "window"), Kit.of(8)))
    pop.custom_minimum_size.x = Kit.n("switcher_width_px")
    pop.mouse_filter = Control.MOUSE_FILTER_STOP
    catcher.add_child(pop)
    var col := Kit.vbox(pop, 0)
    match kind:
        "place": _place_rows(col)
        "character": _character_rows(col)
        "project": _project_rows(col)
        "bell": _bell_rows(col)
    pop.reset_size()
    var bar: Control = _bars.get("status" if kind == "bell" else "context", anchor)
    var at := (anchor.get_global_rect().position - top_root.get_global_rect().position) * Kit.density
    var below := at.y + anchor.size.y + Kit.of(10)
    var left := at.x - Kit.of(6)
    # The bell sits at the right; its list lines up with the status bar's right edge.
    if kind == "bell": left = bar.position.x + bar.size.x - pop.size.x
    var x := clampf(left, Kit.n("edge_px"), Kit.screen.x - Kit.n("edge_px") - pop.size.x)
    var y := below if bar.position.y < Kit.screen.y * .5 else at.y - Kit.of(10) - pop.size.y
    pop.position = Vector2(x, y).round()
    # Keyboard users land on the first row, so arrows and Enter work at once.
    for b: Node in pop.find_children("*", "BaseButton", true, false):
        var button := b as BaseButton
        if button.focus_mode != Control.FOCUS_NONE and button.is_visible_in_tree():
            button.grab_focus.call_deferred(true)
            break


func close_popup() -> void:
    if is_instance_valid(_popup):
        _popup.queue_free()
    _popup = null


func _popup_head(col: Control, title: String, action_icon: String, action_words: String, action: Callable) -> void:
    var head := Kit.hbox(null, Kit.of(8))
    var m := MarginContainer.new()
    m.add_theme_constant_override(&"margin_left", Kit.of(10))
    m.add_theme_constant_override(&"margin_right", Kit.of(10))
    m.add_theme_constant_override(&"margin_top", Kit.of(8))
    m.add_theme_constant_override(&"margin_bottom", Kit.of(10))
    m.add_child(head)
    col.add_child(m)
    Kit.label(head, title, "type_control_px", "title").size_flags_horizontal = Control.SIZE_EXPAND_FILL
    if action_words:
        var b := Kit.button(head, "sec", func():
            close_popup()
            action.call(), true, action_words)
        Kit.content(b, action_icon, action_words, "", "", true)


func _popup_foot(col: Control, words: String, where: String, action: Callable) -> void:
    var line := HSeparator.new()
    var sep := StyleBoxLine.new()
    sep.color = Kit.c("line")
    sep.thickness = 1
    line.add_theme_stylebox_override("separator", sep)
    line.add_theme_constant_override(&"separation", Kit.of(16))
    col.add_child(line)
    var b := _row_button(Kit.n("row_px"))
    b.pressed.connect(func():
        close_popup()
        action.call())
    var row := Kit.hbox(b, Kit.of(12))
    row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    row.offset_left = Kit.of(10)
    row.offset_right = -Kit.of(10)
    Kit.glyph(row, "grid")
    Kit.label(row, words, "type_control_px", "control").size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.keycap(row, where)
    b.accessibility_name = words
    col.add_child(b)


## A switcher row: current first with a sun pill; hovering others shows the action.
func _switch_row(col: Control, art: Control, title: String, detail: String, current: bool, pill: String,
        action_words: String, action: Callable) -> Button:
    var b := _row_button(Kit.n("row_px") + Kit.of(12))
    if current:
        b.add_theme_stylebox_override("normal", Kit.box("selected", Kit.of(10), "", false))
        b.add_theme_stylebox_override("hover", Kit.box("selected", Kit.of(10), "", false))
    var row := Kit.hbox(b, Kit.of(12))
    row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    row.offset_left = Kit.of(10)
    row.offset_right = -Kit.of(10)
    row.add_child(art)
    var text := Kit.vbox(row, Kit.of(1), BoxContainer.ALIGNMENT_CENTER)
    text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.trim(Kit.label(text, title, "type_control_px", "control"))
    if detail: Kit.trim(Kit.label(text, detail, "type_secondary_px", "body", "soft"))
    Kit.fit_height(b, text, Kit.of(8))
    if current:
        Kit.pill(row, pill, true)
        b.accessibility_name = "%s, %s" % [title, pill]
    elif not action_words:
        # Information only: no hover action and no hover fill.
        b.add_theme_stylebox_override("hover", b.get_theme_stylebox("normal"))
        b.accessibility_name = "%s, %s" % [title, detail] if detail else title
    else:
        var go := Kit.button(row, "pri", Callable(), true)
        Kit.content(go, "", action_words, "", "", true)
        go.mouse_filter = Control.MOUSE_FILTER_IGNORE
        go.focus_mode = Control.FOCUS_NONE
        go.modulate.a = 0.
        var show := func(on: bool): go.modulate.a = 1. if on else 0.
        b.mouse_entered.connect(show.bind(true))
        b.mouse_exited.connect(show.bind(false))
        b.focus_entered.connect(show.bind(true))
        b.focus_exited.connect(show.bind(false))
        b.pressed.connect(func():
            close_popup()
            action.call())
        b.accessibility_name = "%s, %s" % [action_words, title]
    col.add_child(b)
    return b


## Clearline symbols for the agent card's actions.
const CARD_SYMBOLS := {"launch": "ext", "person": "user", "close": "x", "play": "right", "folder": "archive"}


## The agent card, as a popover above the character: face, name and status,
## Talk (E) and the next most useful action, the rest behind More.
## `info` keys: name, model, status, where, identity, running, choices, at.
func agent_card(info: Dictionary, choose: Callable) -> void:
    var holder := Control.new()
    holder.name = "BarsAgentCard"
    holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
    holder.scale = Vector2.ONE / Kit.density
    ui.overlay.add_child(holder)
    var card := PanelContainer.new()
    card.name = "AgentMenu"
    card.add_theme_stylebox_override("panel", Kit.padded(Kit.box("surface", Kit.n("card_radius_px"), "window"), Kit.of(14)))
    card.custom_minimum_size.x = Kit.of(310)
    card.mouse_filter = Control.MOUSE_FILTER_STOP
    holder.add_child(card)
    var col := Kit.vbox(card, Kit.of(10))
    var head := Kit.hbox(col, Kit.of(12))
    var portrait: String = PORTRAITS.get(info.model, HERMES_FACE if str(info.name).to_lower().contains("hermes") else "")
    var texture := _load(portrait) if portrait else null
    if texture: Kit.face(head, texture, 40, Color("#f3e3cc"), FACE_FRAMES.get(portrait, {}))
    else: Kit.tile_rect(head, "bot", "r", 40)
    var names := Kit.vbox(head, Kit.of(1), BoxContainer.ALIGNMENT_CENTER)
    names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.trim(Kit.label(names, str(info.name), "type_control_px", "title")).add_theme_font_size_override(&"font_size", Kit.type(16))
    Kit.trim(Kit.label(names, L10n.text("Agent") + " · " + str(info.status), "type_secondary_px", "body", "soft"))
    var close := Kit.button(head, "plain", app.back, true, L10n.text("Close"))
    close.name = "AgentClose"
    close.custom_minimum_size.x = close.custom_minimum_size.y
    Kit.content(close, "x", "", "", "", true)
    var about := str(info.identity) if info.identity else ""
    about = ("%s · %s" % [about, info.where]) if about else L10n.text("Working in %s") % info.where
    var line := Kit.label(col, about, "type_secondary_px", "body", "soft")
    line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    line.custom_minimum_size.x = Kit.of(282)
    var choices: Array = info.choices
    var actions := Kit.hbox(col, Kit.of(8))
    var rest: Array = []
    var secondary := 0
    for item: Array in choices:
        if item[0] == "Open":
            var talk := Kit.button(actions, "pri", choose.bind("Open"), true, str(item[3]))
            talk.name = "AgentOpen"
            Kit.content(talk, "chat", L10n.text("Talk"), "", "E", true)
        elif secondary < 1 and item[0] in ["Follow", "StopFollowing", "Settle", "Resume"]:
            secondary += 1
            var b := Kit.button(actions, "sec", choose.bind(item[0]), true, str(item[3]))
            b.name = "Agent" + str(item[0])
            Kit.content(b, "", str(item[1]), "", "", true)
        else:
            rest.append(item)
    var list := Kit.vbox(null, Kit.of(2))
    list.visible = false
    if rest:
        var spacer := Control.new()
        spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
        actions.add_child(spacer)
        var more := Kit.button(actions, "sec", Callable(), true, L10n.text("More"))
        more.name = "AgentMore"
        more.custom_minimum_size.x = more.custom_minimum_size.y
        Kit.content(more, "more", "", "", "", true)
        more.pressed.connect(func():
            list.visible = not list.visible
            card.reset_size()
            _place_agent_card(card, info.at))
        for item: Array in rest:
            var row := _row_button(Kit.n("row_px"))
            row.name = "Agent" + str(item[0])
            row.tooltip_text = str(item[3])
            row.accessibility_name = str(item[1])
            row.pressed.connect(choose.bind(item[0]))
            var inner := Kit.hbox(row, Kit.of(10))
            inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
            inner.offset_left = Kit.of(8)
            var symbol := str(item[2])
            Kit.glyph(inner, CARD_SYMBOLS.get(symbol, symbol), true, "danger" if item[0] == "Archive" else "ink")
            Kit.label(inner, str(item[1]), "type_secondary_px", "control", "danger" if item[0] == "Archive" else "ink")
            list.add_child(row)
    col.add_child(list)
    card.reset_size()
    _place_agent_card(card, info.at)
    # E talks from anywhere in the card, as the key cap promises.
    if card.find_child("AgentOpen", true, false):
        for b: Node in card.find_children("*", "BaseButton", true, false):
            (b as Control).gui_input.connect(func(event: InputEvent):
                if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
                    b.accept_event()
                    choose.call("Open"))
    var first: Control = actions.get_child(0) if actions.get_child_count() else close
    first.grab_focus.call_deferred(true)


## Above the point the player clicked, centred on it, kept on screen.
func _place_agent_card(card: Control, at: Vector2) -> void:
    var point := at * Kit.density
    var edge := float(Kit.n("edge_px"))
    var spot := Vector2(point.x - card.size.x * .5, point.y - card.size.y - Kit.of(16))
    if spot.y < edge + Kit.n("bar_height_px"): spot.y = point.y + Kit.of(16)
    card.position = spot.clamp(Vector2(edge, edge), Kit.screen - card.size - Vector2(edge, edge)).round()


## The bell's list: agents waiting on you, finished work you have not read, then
## recent game messages. Agent rows open the agent's conversation.
func _bell_rows(col: Control) -> void:
    _popup_head(col, L10n.text("Notifications"), "", "", Callable())
    var shown := 0
    var waiting := _agents_waiting()
    for group: Array in [["ask", L10n.text("Needs you"), L10n.text("Answer")], ["done", L10n.text("Finished"), L10n.text("View")]]:
        var agents: Array = waiting.filter(func(r): return r.state == group[0]).slice(0, 5)
        if not agents: continue
        _section(col, group[1])
        for agent: Dictionary in agents:
            _switch_row(col, Kit.tile_rect(null, "bot" if group[0] == "ask" else "chat", "r" if group[0] == "ask" else "k", 40),
                agent.title, agent.task + " · " + agent.where, false, "", group[2], open_agent.bind(agent.name))
            shown += 1
    if _history:
        _section(col, L10n.text("Island"))
        for item: Dictionary in _history.slice(0, 4):
            var symbol: String = {"help": "info", "error": "info", "travel": "pin", "location": "pin"}.get(item.icon, "check")
            var row := _switch_row(col, Kit.tile_rect(null, symbol, "m" if symbol == "check" else "n", 40),
                str(item.words).get_slice("\n", 0), _ago(float(item.at)), false, "", "", Callable())
            row.focus_mode = Control.FOCUS_NONE
            row.mouse_default_cursor_shape = Control.CURSOR_ARROW
            shown += 1
    if shown == 0:
        var empty := Kit.vbox(null, Kit.of(6), BoxContainer.ALIGNMENT_CENTER)
        var m := MarginContainer.new()
        for side: String in ["margin_top", "margin_bottom"]: m.add_theme_constant_override(side, Kit.of(18))
        m.add_child(empty)
        col.add_child(m)
        var art := Kit.tile_rect(empty, "check", "m", 40)
        art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        Kit.label(empty, L10n.text("You’re all caught up"), "type_control_px", "title").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        Kit.label(empty, L10n.text("Agent replies and island news show here."), "type_secondary_px", "body", "soft").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _popup_foot(col, L10n.text("Agent settings"), L10n.text("Settings › Agents"), app.open.bind("settings", {"category": "agents"}))


func _section(col: Control, words: String) -> void:
    var m := MarginContainer.new()
    m.add_theme_constant_override(&"margin_left", Kit.of(10))
    m.add_theme_constant_override(&"margin_top", Kit.of(6))
    m.add_theme_constant_override(&"margin_bottom", Kit.of(4))
    col.add_child(m)
    Kit.label(m, words, "type_label_px", "control", "soft")


func _project_name(key: String) -> String:
    return str(db.projects.get(key, {}).get("name", L10n.text("Personal"))) if key else L10n.text("Island")


func _ago(at: float) -> String:
    if at <= 0.: return ""
    var seconds := Time.get_unix_time_from_system() - at
    if seconds < 60.: return L10n.text("Just now")
    if seconds < 3600.: return L10n.text("%d min ago") % int(seconds / 60.)
    if seconds < 86400.: return L10n.text("%d h ago") % int(seconds / 3600.)
    return L10n.text("%d d ago") % int(seconds / 86400.)


func _thumb(place: Dictionary) -> Control:
    var path: String = PLACE_PICTURES.get(place.get("kind", ""), "")
    var w := Kit.of(64)
    var h := Kit.of(40)
    var frame := Panel.new()
    frame.custom_minimum_size = Vector2(w, h)
    frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    frame.add_theme_stylebox_override("panel", Kit.box("tile_work", Kit.of(8), "", false))
    frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
    var texture := _load(path) if path else null
    if texture:
        var art := TextureRect.new()
        art.texture = texture
        art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
        art.mouse_filter = Control.MOUSE_FILTER_IGNORE
        frame.add_child(art)
        art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    else:
        var t := Kit.tile_rect(frame, "cols", "k", 22)
        t.position = (Vector2(w, h) - t.custom_minimum_size) * .5
    return frame


func _place_rows(col: Control) -> void:
    _popup_head(col, L10n.text("Places"), "map", L10n.text("Travel"), app.open.bind("islands"))
    var here: String = app.locations.current_instance()
    for place: Dictionary in places().slice(0, SWITCHER_ROWS):
        _switch_row(col, _thumb(place), place.name, app.locations.type_name(place.kind), place.id == here,
            L10n.text("Here"), L10n.text("Go"), app.locations.choose_instance.bind(place.id))
    _popup_foot(col, L10n.text("All places"), L10n.text("Menu › Places"), open_menu.bind("places"))


func _character_rows(col: Control) -> void:
    _popup_head(col, L10n.text("Characters"), "eye", L10n.text("Preview"), app.open.bind("player_characters"))
    var current := _current_character()
    var people: Array = characters()
    people.sort_custom(func(a, b): return a.key == current.key and b.key != current.key)
    for person: Dictionary in people.slice(0, SWITCHER_ROWS):
        _switch_row(col, character_face(null, person, 40), person.name, character_detail(person),
            person.key == current.key, L10n.text("You"), L10n.text("Play as"), _play_as.bind(person.key))
    _popup_foot(col, L10n.text("All characters"), L10n.text("Menu › Characters"), open_menu.bind("characters"))


func character_detail(person: Dictionary) -> String:
    return L10n.text("Your character") if person.key == "player" else L10n.text("Plugin character")


## Play as a character the way the Player characters page does: save the choice, then redraw.
func _play_as(key: String) -> void:
    var roster = app.plugins.player_characters
    var id := "" if key == "player" else key
    if roster.current == id: return
    var choice: Dictionary = roster.resolve(id)
    if choice.has("error"):
        app.toast(choice.error, "help")
        return
    var previous: Variant = db.settings.get(roster.PREFERENCE)
    if id.is_empty(): db.settings.erase(roster.PREFERENCE)
    else: db.settings[roster.PREFERENCE] = id
    if not db.remember():
        if previous == null: db.settings.erase(roster.PREFERENCE)
        else: db.settings[roster.PREFERENCE] = previous
        app.toast(L10n.text("Couldn’t save the character choice."), "help")
        return
    roster.sync()
    queue()


func _project_rows(col: Control) -> void:
    _popup_head(col, L10n.text("Projects"), "", "", Callable())
    for key: String in project_keys().slice(0, SWITCHER_ROWS):
        var active: bool = key == db.active
        _switch_row(col, Kit.tile_rect(null, "brief", "k", 40), str(db.projects[key].get("name", key)),
            L10n.text("Open now") if active else "", active, L10n.text("Open", &"state"), L10n.text("Go"), app.open_project.bind(key))
    _popup_foot(col, L10n.text("All projects"), L10n.text("Menu › Projects"), open_menu.bind("projects"))


## Every project, the open one first.
func project_keys() -> Array:
    var keys: Array = db.projects.keys()
    keys.sort_custom(func(a, b): return a == db.active and b != db.active)
    return keys


# ---------- toast ----------

func toast(words: String, icon := "check") -> bool:
    if not enabled: return false
    _history.push_front({"words": words, "icon": icon, "at": Time.get_unix_time_from_system()})
    if _history.size() > HISTORY_SIZE: _history.resize(HISTORY_SIZE)
    if is_instance_valid(_toast): _toast.queue_free()
    var card := PanelContainer.new()
    card.name = "BarsToast"
    var style := Kit.box("surface", Kit.n("card_radius_px"), "window")
    style.content_margin_left = Kit.of(14)
    style.content_margin_right = Kit.of(12)
    style.content_margin_top = Kit.of(12)
    style.content_margin_bottom = Kit.of(12)
    card.add_theme_stylebox_override("panel", style)
    card.mouse_filter = Control.MOUSE_FILTER_PASS
    var row := Kit.hbox(card, Kit.of(12), BoxContainer.ALIGNMENT_CENTER)
    var symbol: String = {"check": "check", "help": "info", "error": "info", "travel": "pin", "location": "pin"}.get(icon, "check")
    Kit.tile_rect(row, symbol, "m" if symbol == "check" else "n", 40)
    # A title line, and the rest under it when the message has a "\n" or " · " break.
    var parts := words.split("\n", false, 1)
    if parts.size() < 2 and words.length() > 48: parts = words.split(" · ", false, 1)
    var stack: VBoxContainer
    if parts.size() > 1:
        stack = Kit.two_lines(row)
        (stack.get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
    else:
        stack = Kit.vbox(row, 0, BoxContainer.ALIGNMENT_CENTER)
        stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var lines: Array[Label] = [Kit.label(stack, parts[0], "type_control_px", "title")]
    if parts.size() > 1: lines.append(Kit.label(stack, parts[1], "type_secondary_px", "body", "soft"))
    var dismiss := func() -> void:
        if is_instance_valid(card): card.queue_free()
    var close := Kit.button(row, "plain", dismiss, true, L10n.text("Dismiss"))
    close.name = "BarsToastClose"
    close.custom_minimum_size.x = close.custom_minimum_size.y
    Kit.content(close, "x", "", "", "", true)
    # As wide as the text, up to the toast width; longer text wraps.
    var chrome: float = Kit.of(14 + 12 + 40 + 12 + 12 + 4) + close.custom_minimum_size.x
    var room: float = Kit.n("toast_width_px") - chrome
    var widest := 0.
    for line: Label in lines:
        var wide: float = line.get_theme_font("font").get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
            line.get_theme_font_size("font_size")).x
        widest = maxf(widest, minf(wide, room))
        if wide > room:
            # A wrapping label needs a set width, or it measures one word per line.
            line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
            line.custom_minimum_size.x = room
    card.custom_minimum_size.x = ceilf(widest + chrome)
    float_root.add_child(card)
    card.reset_size()
    var top: float = Kit.n("edge_px") + rects.get("_top_band", Kit.n("bar_height_px")) + Kit.of(16)
    card.position = Vector2((Kit.screen.x - card.size.x) * .5, top).round()
    _toast = card
    var tween := card.create_tween()
    card.modulate.a = 0.
    tween.tween_property(card, "modulate:a", 1., .17)
    tween.tween_interval(Kit.value("toast_seconds"))
    tween.tween_property(card, "modulate:a", 0., .24)
    tween.tween_callback(card.queue_free)
    return true


func _process(delta: float) -> void:
    if not enabled: return
    _ticks -= delta
    if _ticks > 0.: return
    _ticks = 1.
    _tick_clock()
    _poll_agents()
