extends RefCounted
## Save stable action IDs separately from the look of each group.
const U := preload("res://ui/paint.gd")
const Config := U.Config
const Apps := preload("res://desktop/linux_apps.gd")
const AppKeys := preload("res://desktop/app_key_shortcuts.gd")
const Catalog := preload("res://ui/hud_shortcut_catalog.gd")
const Overflow := preload("res://ui/hud_overflow.gd")
const Agents := preload("res://ui/tutorial_agents.gd")
const PREFERENCES := "preferences.hud_shortcuts"
const DIRECTIONS := {"horizontal":"Horizontal", "vertical":"Vertical", "both":"Both"}
const PLACEMENTS := {
    "top_left":"Top left", "top_center":"Top center", "top_right":"Top right",
    "bottom_left":"Bottom left", "bottom_center":"Bottom center", "bottom_right":"Bottom right",
}
const ICON_SIZE_LIMITS := Vector2i(60,160)
const ICON_SIZE_STEP := 5
const APPEARANCE_DEFAULTS := {"icon_size_percent":100, "custom_icon_circles":false,
    "top_direction":"both", "bottom_direction":"both"}
const EDIT_HINT := "\nRight-click or Shift + F10 to edit HUD shortcuts"
const COLUMNS := {"top":4, "bottom":6}
const NAMES := {"launcher":"HudLauncher", "system_panel":"HudSystemTray", "t3":"HudT3"}
const KEYS := {"bag":"I", "build":"B", "islands":"T", "help":"F1", "settings":"Esc"}
const TIPS := {"help":"Controls and shortcuts    F1", "launcher":"Launcher    Super + Space",
    "system_panel":"System tray and controls", "t3":"T3 Code    Ctrl + T",
    "app_library":"All apps", "build":"Arrange and build    B"}
var app
var ui
var actions := {}
var pins := {}
var appearance := APPEARANCE_DEFAULTS.duplicate()
var _top: Panel
var _bottom: Panel
var _revision := -1
var _buttons: Dictionary[String, Button] = {}
var _more: Dictionary[String, Button] = {}
var _overflow: Overflow
var _overflow_anchor: Button
var _space: Array[Rect2] = []
var _layout := {}
var _ordered_pins := {}


func setup(controller) -> void:
    app = controller
    ui = app.ui
    _top = _frame(ui.play_top,"HudTop")
    _bottom = _frame(ui.play_bottom,"HudBottom")
    ui.play.resized.connect(func(): relayout.call_deferred())
    U.watch_palette(ui,_theme_changed)


func _frame(parent: Control, id: String) -> Panel:
    var frame := Panel.new()
    frame.name = id
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(frame)
    return frame


func start() -> void:
    if app.feeds.nested: app.modules.app_library.indexed.connect(_catalog)
    app.modules.devices.links.changed.connect(_catalog.bind(true))
    app.plugins.changed.connect(_catalog.bind(true))
    _catalog()
    Config.watch(ui,[PREFERENCES,"profile"],_load_pins)
    ui.refresh_keys()


func defaults() -> Dictionary:
    return read_pins(null)


func _default_pins() -> Dictionary:
    var bottom := ["browser","app_library" if OS.get_name() == "macOS" else "t3"]
    if app.feeds.nested:
        bottom = ["browser","selected_agent","build"]
    return {"top":Catalog.DEFAULT_TOP, "bottom":bottom}


func _catalog(force := false) -> void:
    if not force and _revision == Apps.revision: return
    _revision = Apps.revision
    actions = Catalog.entries(app)
    _load_pins()


func refresh_plugins() -> void:
    _catalog(true)


func _load_pins() -> void:
    pins = read_pins(app.db.settings.get("hud_shortcuts"))
    _load_appearance()
    rebuild()
    if app.mode == "hud_shortcuts": app.modules.options.shortcut_editor.refresh()


func read_pins(saved: Variant) -> Dictionary:
    var fallback := _default_pins()
    var result := {"top":[], "bottom":[]}
    for corner: String in result:
        var key := _pin_key(corner)
        var saved_ids: Variant = saved.get(corner) if saved is Dictionary else null
        var prior := {key:saved_ids} if saved_ids is Array else {}
        var ids: Array = Config.preferred(prior,PREFERENCES,key,fallback[corner])
        for id in ids:
            if id=="quick_find": id="launcher"
            if result[corner].size() >= capacity(corner): break
            if id is String and actions.has(id) and id not in result.top and id not in result.bottom:
                result[corner].append(id)
    return result


func _pin_key(corner: String) -> String:
    if corner != "bottom": return corner
    if app.feeds.nested: return "bottom_wayland"
    return "bottom_macos" if OS.get_name() == "macOS" else "bottom"


func capacity(corner: String) -> int:
    return COLUMNS[corner] * 4


func save() -> void:
    app.db.settings.hud_shortcuts = pins.duplicate(true)
    app.db.remember()
    pins = read_pins(app.db.settings.hud_shortcuts)
    rebuild()


func icon_scale() -> float:
    return appearance.icon_size_percent * .01


func _load_appearance() -> void:
    var saved: Variant = app.db.settings.get("hud_shortcut_appearance")
    var values: Dictionary = saved if saved is Dictionary else {}
    for key: String in APPEARANCE_DEFAULTS:
        var fallback: Variant = APPEARANCE_DEFAULTS[key]
        var value: Variant = Config.preferred(values,PREFERENCES,key,fallback,DIRECTIONS.keys())
        if fallback is int:
            if (value is float or value is int) and is_finite(float(value)):
                value = clampi(roundi(float(value) / ICON_SIZE_STEP) * ICON_SIZE_STEP,ICON_SIZE_LIMITS.x,ICON_SIZE_LIMITS.y)
            else:
                value = fallback
        elif fallback is bool and not value is bool:
            value = fallback
        elif fallback is String and not DIRECTIONS.has(value):
            value = fallback
        appearance[key] = value
    ui.widgets.reflow()


func set_appearance(key: String, value: Variant) -> void:
    if not APPEARANCE_DEFAULTS.has(key) or Config.prefers_file(PREFERENCES,key): return
    if appearance[key] == value: return
    var saved: Variant = app.db.settings.get("hud_shortcut_appearance")
    var values: Dictionary = saved if saved is Dictionary else {}
    values[key] = value
    app.db.settings.hud_shortcut_appearance = values
    _load_appearance()
    rebuild()
    app.modules.options._save_delay = .24


func reset_appearance() -> void:
    app.db.settings.erase("hud_shortcut_appearance")
    _load_appearance()


func top_gap() -> int:
    return U.scaled(ui.hud_gap("top_shortcut_gap_px",U.MD),"spacing")


func _theme_changed() -> void:
    if pins.is_empty() or ui.teaching(): return
    if not _layout.is_empty() or not _shortcut_layout().is_empty() or _ordered_pins != _theme_order():
        ui._queue_hud_layout()


func _shortcut_layout() -> Dictionary:
    var layout := U.Interface.layout("hud")
    layout.erase("pocket_shape")
    layout.erase("style")
    return layout


func _theme_order() -> Dictionary:
    var saved: Variant = app.db.settings.get("hud_shortcuts")
    var result := pins.duplicate()
    for corner: String in pins:
        var key := _pin_key(corner)
        if (saved is Dictionary and saved.get(corner) is Array) or Config.prefers_file(PREFERENCES,key) \
                or Config.local_value(PREFERENCES,key) is Array:
            continue
        result[corner] = U.Interface.ordered("hud_" + corner,pins[corner])
    return result


func displayed_pins(corner: String) -> Array:
    return _ordered_pins.get(corner,pins[corner])


func begin_pin_edit() -> void:
    pins = _ordered_pins.duplicate(true)


func _alignment(corner: String) -> String:
    return String(_layout.get(corner + "_anchor",corner + "_right")).get_slice("_",1)


func placement_label(corner: String) -> String:
    return L10n.text(PLACEMENTS[corner + "_" + _alignment(corner)])


func rebuild() -> void:
    _layout = {} if ui.teaching() else _shortcut_layout()
    _ordered_pins = pins if ui.teaching() else _theme_order()
    var focus_owner := ui.get_viewport().gui_get_focus_owner() as Button
    var focused: Variant = _buttons.find_key(focus_owner) if focus_owner else null
    var focused_corner: Variant = _more.find_key(_overflow_anchor if overflow_open() else focus_owner)
    close_overflow(false)
    _buttons.clear()
    _more.clear()
    ui.pocket_btn = null
    ui.place_settings("settings" in pins.top or "settings" in pins.bottom)
    _space = _available_space()
    _group(_bottom,"bottom")
    _group(_top,"top")
    var margin: Vector2 = ui.shortcut_margin(true)
    var y: float = _top.get_rect().end.y + U.px(U.MD) if _top.visible and _alignment("top") == "right" else margin.y
    if ui.settings_btn.visible: y = maxf(y,ui.settings_btn.get_rect().end.y + U.px(U.MD))
    U.anchor(app.modules.options._fps,Control.PRESET_TOP_RIGHT,Vector2(66,25),Vector2(-margin.x,y))
    ui.arrange_hud()
    if focused != null: _restore_focus.call_deferred(focused)
    elif focused_corner != null: _grab_focus.call_deferred(_more.get(focused_corner))


func _restore_focus(id: String) -> void:
    var button := button_for(id)
    if not button:
        button = _more.get("top" if id in _ordered_pins.top else "bottom")
    _grab_focus(button)


func _grab_focus(button: Button) -> void:
    if is_instance_valid(button) and button.is_visible_in_tree() and not ui.get_viewport().gui_get_focus_owner():
        button.grab_focus()


func button_for(id: String) -> Button:
    return _buttons.get(id)


func _available_space() -> Array[Rect2]:
    var space: Array[Rect2] = [ui.shortcut_space(true),ui.shortcut_space(true,true),
        ui.shortcut_space(false),ui.shortcut_space(false,true)]
    for corner: String in ["top","bottom"]:
        if _alignment(corner) != "right": space.append(ui.composed_shortcut_space(corner == "top"))
    return space


func relayout() -> void:
    # Refreshing pocket contents and widget values can signal several layout
    # changes together. Keep focus and hovered buttons when their area is stable.
    if not pins.is_empty() and _space != _available_space(): rebuild()


func _group(frame: Panel, corner: String) -> void:
    var ids: Array = ui.tutorial.shortcuts(corner) if ui.teaching() else _ordered_pins[corner]
    ids = ids.filter(func(id): return actions.has(id))
    var top := corner == "top"
    var alignment := _alignment(corner)
    var labeled: bool = _layout.get("labels",false)
    U.clear(frame)
    ui._reveal(frame,not ids.is_empty())
    if ids.is_empty(): return
    var panel: StyleBox = U.plate(U.PAPER,U.R_CONTROL,U.SM,U.XS,0,U.CONTROL_OUTLINE,U.RULE,true,"toolbar") if labeled else StyleBoxEmpty.new()
    frame.add_theme_stylebox_override("panel",panel)
    var padding := Vector2(panel.get_margin(SIDE_LEFT),panel.get_margin(SIDE_TOP))
    var gap := top_gap() if top else U.scaled(Config.integer("ui.hud","bottom_shortcut_gap_px",14,0,24),"spacing")
    var bounds: Rect2 = ui.shortcut_space(top) if alignment == "right" else ui.composed_shortcut_space(top)
    var edge: Rect2 = ui.shortcut_space(true,true) if top and alignment == "right" else bounds
    bounds = Rect2(bounds.position + padding,bounds.size - panel.get_minimum_size())
    edge = Rect2(edge.position + padding,edge.size - panel.get_minimum_size())
    var direction: String = appearance[corner + "_direction"]
    if labeled and direction == "both": direction = "horizontal"
    var label_width := clampf((edge if direction == "vertical" else bounds).size.x,1.,U.px(U.PICKER)) if labeled else 0.
    var buttons: Array[Button] = []
    var sizes: Array[Vector2] = []
    for id: String in ids:
        var button := _build_button(ui.play_motion.slot(frame),corner,id,label_width)
        buttons.append(button)
        sizes.append(button.get_combined_minimum_size())
    if not top and not labeled and alignment == "right":
        var minimum_width := sizes[0].x
        if direction == "horizontal" and not ui.bottom_dock_visible():
            for i in range(1,sizes.size()): minimum_width += gap + sizes[i].x
        if minimum_width > bounds.size.x:
            bounds = ui.shortcut_space(false,true)
            edge = bounds

    var placed := _fit(sizes,corner,alignment,direction,bounds,edge,gap)
    var visible_count := placed.size()
    if visible_count < ids.size():
        var more := _more_button(frame,corner,ids,labeled)
        var more_size := more.get_combined_minimum_size()
        sizes.resize(visible_count)
        sizes.append(more_size)
        placed = _fit(sizes,corner,alignment,direction,bounds,edge,gap)
        while placed.size() < sizes.size() and visible_count > 0:
            visible_count -= 1
            sizes.remove_at(visible_count)
            placed = _fit(sizes,corner,alignment,direction,bounds,edge,gap)
        if placed.is_empty():
            # Large HUD margins can exhaust the corner's band. Keep its launcher on screen.
            var point := Vector2(edge.end.x - more_size.x,edge.position.y if top else edge.end.y - more_size.y)
            placed.append(Rect2(point.clamp(Vector2.ZERO,(ui.play.size - more_size).max(Vector2.ZERO)),more_size))
        buttons.insert(visible_count,more)
    for i in range(visible_count):
        _buttons[ids[i]] = buttons[i]
        if ids[i] == "bag": ui.pocket_btn = buttons[i]
    for i in range(placed.size(),buttons.size()):
        var slot := buttons[i].get_parent()
        frame.remove_child(slot)
        slot.queue_free()
    var rect := placed[0]
    for item: Rect2 in placed: rect = rect.merge(item)
    U.anchor(frame,Control.PRESET_TOP_LEFT,rect.size + panel.get_minimum_size(),rect.position - padding)
    for i in placed.size():
        U.anchor(buttons[i].get_parent(),Control.PRESET_TOP_LEFT,placed[i].size,placed[i].position - rect.position + padding)


func _fit(sizes: Array[Vector2], corner: String, alignment: String, direction: String,
        bounds: Rect2, edge: Rect2, gap: int) -> Array[Rect2]:
    var placed: Array[Rect2] = []
    var top := corner == "top"
    if direction != "vertical":
        var row := _fit_line(placed,sizes,bounds,gap,COLUMNS[corner] if direction == "both" else sizes.size(),false,top,alignment)
        if direction == "horizontal" or placed.size() == sizes.size(): return placed
        if row.has_area():
            if top:
                var y := maxf(edge.position.y,row.end.y + gap)
                edge = Rect2(Vector2(edge.position.x,y),Vector2(edge.size.x,edge.end.y - y))
            else: edge.end.y = minf(edge.end.y,row.position.y - gap)
    var column_start := placed.size()
    var free := edge
    var right := alignment == "right"
    while placed.size() < sizes.size():
        var column := _fit_line(placed,sizes,free,gap,sizes.size(),true,top,"right" if right else "left")
        if not column.has_area() or direction == "vertical": break
        if right: free.end.x = column.position.x - gap
        else: free = Rect2(Vector2(column.end.x + gap,free.position.y),Vector2(free.end.x - column.end.x - gap,free.size.y))
    if alignment == "center" and placed.size() > column_start:
        var last_x := edge.position.x
        for i in range(column_start,placed.size()): last_x = maxf(last_x,placed[i].end.x)
        var shift := (edge.end.x - last_x) * .5
        for i in range(column_start,placed.size()): placed[i].position.x += shift
    return placed


func _fit_line(placed: Array[Rect2], sizes: Array[Vector2], bounds: Rect2, gap: int,
        limit: int, vertical: bool, top: bool, alignment: String) -> Rect2:
    var start := placed.size()
    var end := start
    var extent := Vector2.ZERO
    for i in range(start,mini(start + limit,sizes.size())):
        var size := sizes[i]
        var space := gap if i > start else 0
        var next := Vector2(maxf(extent.x,size.x),extent.y + space + size.y) if vertical \
            else Vector2(extent.x + space + size.x,maxf(extent.y,size.y))
        if next.x > bounds.size.x or next.y > bounds.size.y: break
        extent = next
        end += 1
    if end == start: return Rect2()
    var origin := bounds.position
    if alignment == "right": origin.x = bounds.end.x - extent.x
    elif alignment == "center": origin.x += (bounds.size.x - extent.x) * .5
    if not top: origin.y = bounds.end.y - extent.y
    var cursor := origin.y + extent.y if vertical and not top else (origin.y if vertical else origin.x)
    for i in range(start,end):
        var size := sizes[i]
        if vertical:
            var x := origin.x + (extent.x - size.x if alignment == "right" else 0.)
            placed.append(Rect2(Vector2(x,cursor if top else cursor - size.y),size))
            cursor += (size.y + gap) * (1 if top else -1)
        else:
            placed.append(Rect2(Vector2(cursor,origin.y + (extent.y - size.y) * .5),size))
            cursor += size.x + gap
    return Rect2(origin,extent)


func _more_button(frame: Control, corner: String, ids: Array, labeled: bool) -> Button:
    var edge := L10n.text("top") if corner == "top" else L10n.text("bottom")
    var label := L10n.text("Show all %s HUD shortcuts") % edge
    var slot: Control = ui.play_motion.slot(frame)
    var button: Button = U.round_btn(slot,"more",label,Callable(),U.TOOL) if labeled \
        else ui._shortcut(slot,"more","",Callable(),label,corner == "top")
    button.name = "HudMore_" + corner
    button.pressed.connect(_show_overflow.bind(button,corner,ids))
    button.gui_input.connect(_edit.bind(corner,""))
    button.tooltip_text += L10n.text(EDIT_HINT)
    _more[corner] = button
    return button


func _show_overflow(anchor: Button, corner: String, ids: Array) -> void:
    close_overflow(false)
    _overflow_anchor = anchor
    _overflow = Overflow.new()
    _overflow.theme = ui.screen.theme
    ui.floating.add_child(_overflow)
    _overflow.dismiss_requested.connect(close_overflow)
    _overflow.open_at(anchor,corner,_alignment(corner),ids,_overflow_button.bind(corner),app.db.settings.get("hud_animation"))


func _overflow_button(parent: Control, id: String, corner: String) -> Button:
    var button := _build_button(parent,corner,id,0.,true)
    button.name = "HudOverflow_" + id
    return button


func overflow_open() -> bool:
    return is_instance_valid(_overflow)


func close_overflow(restore_focus := true) -> void:
    if not overflow_open(): return
    var overlay := _overflow
    var anchor := _overflow_anchor
    _overflow = null
    _overflow_anchor = null
    overlay.dismiss(ui,app.db.settings.get("hud_animation"))
    if restore_focus and is_instance_valid(anchor) and anchor.is_visible_in_tree(): anchor.grab_focus()


func _build_button(parent: Control, corner: String, id: String, label_width := 0., in_overflow := false) -> Button:
    var title: String = actions[id][0]
    if not id.begins_with(Catalog.PAIRED_DEVICE):
        title = L10n.text(title)
    var icon: String = actions[id][1]
    var action := _activate.bind(id)
    var top := corner == "top"
    var compact := top and id in ["launcher","help","system_panel"]
    var key: String = ui.key_hint(id,actions[id][2] if actions[id].size() > 2 else KEYS.get(id,""))
    var native_app: String = icon.trim_prefix("app_") if Apps.uses_native_icon(icon) else ""
    var app_keys = app.monitors.workspace.app_keys if app.feeds.nested else null
    var button: Button
    if label_width > 0.:
        button = _label_button(parent,icon,title,action,label_width)
    else:
        button = ui._shortcut(parent,icon,key if key.length()<=3 and not in_overflow and not native_app else "",action,title,top,compact)
    button.name = NAMES.get(id,"Hud_" + id)
    if in_overflow: button.set_meta("shortcut_title",title)
    button.accessibility_name = L10n.text(TIPS[id]) if TIPS.has(id) else title
    if app_keys and (app.monitors.workspace.keys.bindings or not app_keys.stock_action_enabled(id)):
        button.accessibility_name = title + ("    " + key if key else "")
    button.tooltip_text = button.accessibility_name
    var edit_hint := L10n.text(EDIT_HINT)
    if app_keys and native_app:
        var chord: String = app_keys.assignments().get(native_app,"")
        app_keys.decorate(null,button,chord)
        button.set_meta("app_id",native_app)
        button.tooltip_text = title + ("    " + chord if chord else "")
        edit_hint = L10n.text("\nRight-click or Shift + F10 for keyboard shortcut")
    if not ui.teaching():
        button.tooltip_text += edit_hint
        button.gui_input.connect(_edit.bind(corner,id))
    app.plugins.call_hook(&"hud_shortcut_built", [id, button])
    return button


func _label_button(slot: Control, icon: String, title: String, action: Callable, width: float) -> Button:
    var bare: bool = Apps.uses_native_icon(icon) and Apps.custom_icon(icon) != null and not appearance.custom_icon_circles
    var button := U.button(slot,title,action,U.CLEAR if bare else U.FACE,U.INK,"",U.TOOL,null,null,null,true,
        "" if bare else "toolbar_button")
    button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    U.bind_icon(button,ui.shortcut_texture.bind(icon))
    U.bind_appearance(button,^"theme_override_constants/icon_max_width",func(): return roundi(U.px(U.ICON_MD) * icon_scale()))
    U.bind_appearance(button,^"custom_minimum_size:y",func(): return maxf(U.px(U.DENSE),U.px(U.TOOL) * icon_scale()))
    if button.get_combined_minimum_size().x > width:
        button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        button.custom_minimum_size.x = width
    return button


func _edit(event: InputEvent, corner: String, id: String) -> void:
    if not AppKeys.context_event(event): return
    app.consume()
    close_overflow(false)
    # More opens this corner's editor and has no action in the catalog.
    if app.feeds.nested and actions.has(id):
        var icon: String = actions[id][1]
        if Apps.uses_native_icon(icon):
            app.monitors.workspace.app_keys.edit(icon.trim_prefix("app_"),{"corner":corner,"shortcut":id})
            return
    app.open("hud_shortcuts",{"corner":corner,"shortcut":id})


func _activate(id: String) -> void:
    close_overflow()
    if true in app.plugins.call_hook(&"hud_action", [id]): return
    if Catalog.open_paired_device(app,id): return
    if id == "mac_claude": app.open("t3",{"native":"claude"})
    elif id == "mac_claude_chat": app.open("t3",{"native":"claude_chat"})
    elif id == "selected_agent":
        var launcher := Agents.new(app)
        if not launcher.open_saved(): app.open("launcher",{"filter":"Agents"})
    elif id.begins_with("app_") and id != "app_library":
        app.open("linux_app",{"kind":id.trim_prefix("app_")})
    else: app.open(id)
