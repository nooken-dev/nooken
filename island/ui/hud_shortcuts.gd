extends RefCounted
## Save stable action IDs separately from the look of each group.
const U := preload("res://ui/paint.gd")
const Config := U.Config
const Apps := preload("res://desktop/linux_apps.gd")
const Catalog := preload("res://ui/hud_shortcut_catalog.gd")
const PREFERENCES := "preferences.hud_shortcuts"
const DIRECTIONS := {"horizontal":"Horizontal", "vertical":"Vertical", "both":"Both"}
const ICON_SIZE_LIMITS := Vector2i(60,160)
const ICON_SIZE_STEP := 5
const APPEARANCE_DEFAULTS := {"icon_size_percent":100, "custom_icon_circles":false,
    "top_direction":"both", "bottom_direction":"both"}
const EDIT_HINT := "\nRight-click to edit HUD shortcuts"
const COLUMNS := {"top":4, "bottom":6}
const NAMES := {"launcher":"HudLauncher", "system_panel":"HudSystemTray", "t3":"HudT3"}
const KEYS := {"bag":"I", "build":"B", "camera":"C", "projects":"M", "islands":"T", "help":"F1", "settings":"Esc"}
const TIPS := {"help":"Controls and shortcuts    F1", "launcher":"Launcher    Super + Space",
    "camera":"Take a picture    C", "system_panel":"System tray and controls", "t3":"T3 Code    Ctrl + T",
    "codex":"Pip chat    Ctrl + J", "app_library":"All apps", "build":"Arrange and build    B"}
var app
var ui
var actions := {}
var pins := {}
var appearance := APPEARANCE_DEFAULTS.duplicate()
var _top: ScrollContainer
var _bottom: ScrollContainer
var _revision := -1
var _buttons: Dictionary[String, Button] = {}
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


func _frame(parent: Control, id: String) -> ScrollContainer:
    var frame := U.scroll(parent)
    frame.name = id
    frame.mouse_filter = Control.MOUSE_FILTER_PASS
    frame.gui_input.connect(_horizontal_wheel.bind(frame))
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
    var bottom := ["camera","tuner","codex","app_library" if OS.get_name() == "macOS" else "t3"]
    if app.feeds.nested:
        bottom.push_front("launcher")
        if app.modules.options.system.supported(): bottom.push_front("system_panel")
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
    ui._size_shortcut(ui.phone_btn)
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
    return corner.capitalize() + " " + _alignment(corner)


func rebuild() -> void:
    _layout = {} if ui.teaching() else _shortcut_layout()
    _ordered_pins = pins if ui.teaching() else _theme_order()
    var focus_owner := ui.get_viewport().gui_get_focus_owner() as Button
    var focused: Variant = _buttons.find_key(focus_owner) if focus_owner else null
    _buttons.clear()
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


func _restore_focus(id: String) -> void:
    var button := button_for(id)
    if is_instance_valid(button) and button.is_visible_in_tree() and not ui.get_viewport().gui_get_focus_owner():
        button.grab_focus()


func button_for(id: String) -> Button:
    return _buttons.get(id)


func _available_space() -> Array[Rect2]:
    var space: Array[Rect2] = [ui.shortcut_space(true),ui.shortcut_space(false),ui.shortcut_space(false,true)]
    for corner: String in ["top","bottom"]:
        if _alignment(corner) != "right": space.append(ui.composed_shortcut_space(corner == "top"))
    return space


func relayout() -> void:
    # Refreshing pocket contents and widget values can signal several layout
    # changes together. Keep focus and hovered buttons when their area is stable.
    if not pins.is_empty() and _space != _available_space(): rebuild()


func _group(frame: ScrollContainer, corner: String) -> void:
    var ids: Array = ui.tutorial.shortcuts(corner) if ui.teaching() else _ordered_pins[corner]
    var top := corner == "top"
    var alignment := _alignment(corner)
    var labeled: bool = _layout.get("labels",false)
    # Preserve the distance from the anchored edge when resized or rebuilt.
    var from_right: bool = frame.get_meta(&"right_aligned",true)
    var offset := Vector2(_scroll_end(frame.get_h_scroll_bar()) - frame.scroll_horizontal if from_right else frame.scroll_horizontal,
        frame.scroll_vertical if top else _scroll_end(frame.get_v_scroll_bar()) - frame.scroll_vertical)
    frame.set_meta(&"right_aligned",alignment == "right")
    U.clear(frame)
    if labeled and not frame.has_theme_stylebox_override("panel"):
        frame.add_theme_stylebox_override("panel",U.plate(U.PAPER,U.R_CONTROL,U.SM,U.XS,0,U.CONTROL_OUTLINE,U.RULE))
    elif not labeled and frame.has_theme_stylebox_override("panel"):
        frame.remove_theme_stylebox_override("panel")
    ui._reveal(frame,not ids.is_empty())
    if ids.is_empty(): return

    var gap: Variant = ui.hud_gap("top_shortcut_gap_px",U.MD) if top else Config.integer("ui.hud","bottom_shortcut_gap_px",14,0,24)
    var body := U.col(frame,gap)
    var separation := body.get_theme_constant("separation")
    var side: float = U.control_size(ui.shortcut_side(top))
    var direction: String = appearance[corner + "_direction"]
    var bounds: Rect2 = ui.shortcut_space(top) if alignment == "right" else ui.composed_shortcut_space(top)
    # Long horizontal strips sit above the inventory so they can use the full width.
    if not top and not labeled and alignment == "right" and (bounds.size.x < side or (direction == "horizontal" and
        ids.size() * (side + separation) - separation > bounds.size.x)):
        bounds = ui.shortcut_space(false,true)

    var v_thickness := frame.get_v_scroll_bar().get_combined_minimum_size().x
    var h_thickness := frame.get_h_scroll_bar().get_combined_minimum_size().y
    var padding := frame.get_theme_stylebox("panel").get_minimum_size() if labeled else Vector2.ZERO
    var label_width := clampf(bounds.size.x - padding.x - v_thickness,1.,U.px(U.PICKER)) if labeled else 0.
    _place_buttons(body,corner,ids,direction,gap,separation,side,bounds.size,label_width)
    var natural := body.get_combined_minimum_size() + padding
    var vertical := natural.y > bounds.size.y
    var horizontal := natural.x + (v_thickness if vertical else 0.) > bounds.size.x
    vertical = natural.y + (h_thickness if horizontal else 0.) > bounds.size.y
    frame.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
    frame.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if vertical else ScrollContainer.SCROLL_MODE_DISABLED
    frame.clip_contents = horizontal or vertical
    var size := (natural + Vector2(v_thickness if vertical else 0.,h_thickness if horizontal else 0.)).min(bounds.size)
    if alignment == "right":
        U.anchor(frame,Control.PRESET_TOP_RIGHT if top else Control.PRESET_BOTTOM_RIGHT,size,
            Vector2(bounds.end.x - ui.play.size.x,bounds.position.y if top else bounds.end.y - ui.play.size.y))
    else:
        var x := bounds.position.x
        if alignment == "center":
            x = clampf((ui.play.size.x - size.x) * .5,x,bounds.end.x - size.x)
        U.anchor(frame,Control.PRESET_TOP_LEFT if top else Control.PRESET_BOTTOM_LEFT,size,
            Vector2(x,bounds.position.y if top else bounds.end.y - ui.play.size.y))
    if frame.clip_contents: _restore_scroll.call_deferred(frame,body,offset,top,alignment == "right")


func _place_buttons(body: VBoxContainer, corner: String, ids: Array, direction: String,
        gap: Variant, separation: int, side: float, available: Vector2, label_width: float) -> void:
    var top := corner == "top"
    var right := _alignment(corner) == "right"
    var align := BoxContainer.ALIGNMENT_END if right else BoxContainer.ALIGNMENT_BEGIN
    var step := side + separation
    var row_length := ids.size()
    if direction == "both" and label_width == 0.:
        row_length = clampi(floori((available.x + separation) / step),1,COLUMNS[corner])
    var column_length := maxi(1,floori((available.y - side) / step))
    var group: BoxContainer = body if direction == "vertical" else U.row(body,gap,align)
    var overflow: HBoxContainer
    for index in ids.size():
        if index >= row_length:
            if not overflow:
                overflow = U.row(body,gap,align)
                if not top: body.move_child(overflow,0)
            if (index - row_length) % column_length == 0:
                group = U.col(overflow,gap,BoxContainer.ALIGNMENT_BEGIN if top else BoxContainer.ALIGNMENT_END)
                if right: overflow.move_child(group,0)
        _build_button(group,corner,ids[index],top,label_width)
        if not top and group is VBoxContainer: group.move_child(group.get_child(-1),0)


static func _scroll_end(bar: ScrollBar) -> float:
    return maxf(0.,bar.max_value - bar.page)


func _restore_scroll(frame: ScrollContainer, body: Control, offset: Vector2, top: bool, right: bool) -> void:
    if not is_instance_valid(body) or body.get_parent() != frame: return
    frame.scroll_horizontal = roundi(_scroll_end(frame.get_h_scroll_bar()) - offset.x if right else offset.x)
    frame.scroll_vertical = roundi(offset.y if top else _scroll_end(frame.get_v_scroll_bar()) - offset.y)


func _horizontal_wheel(event: InputEvent, frame: ScrollContainer) -> void:
    if frame.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED         or frame.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED: return
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP: frame.scroll_horizontal -= roundi(52. * event.factor)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: frame.scroll_horizontal += roundi(52. * event.factor)
        else: return
        frame.accept_event()


func _build_button(group: BoxContainer, corner: String, id: String, top: bool, label_width := 0.) -> void:
    var title: String = actions[id][0]
    var icon: String = actions[id][1]
    var action := _activate.bind(id)
    var slot: Control = ui.play_motion.slot(group)
    if group is VBoxContainer:
        var alignment := _alignment(corner)
        if alignment == "right": slot.size_flags_horizontal = Control.SIZE_SHRINK_END
        elif alignment == "center": slot.size_flags_horizontal = U.MID
        else: slot.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    var compact := top and id in ["launcher","help","system_panel"]
    var key: String = ui.key_hint(id,actions[id][2] if actions[id].size() > 2 else KEYS.get(id,""))
    var button: Button
    if label_width > 0.:
        button = _label_button(slot,icon,title,action,label_width)
    else:
        button = ui._shortcut(slot,icon,key if key.length()<=3 else "",action,title,top,compact)
    button.name = NAMES.get(id,"Hud_" + id)
    button.accessibility_name = TIPS.get(id,title)
    if app.monitors.workspace and app.monitors.workspace.keys.bindings:
        var binding: String = ui.key_hint(id,"")
        button.accessibility_name = title + ("    " + binding if binding else "")
    button.tooltip_text = button.accessibility_name + EDIT_HINT
    button.gui_input.connect(_edit.bind(corner,id))
    _buttons[id] = button
    if id == "bag": ui.pocket_btn = button
    app.plugins.call_hook(&"hud_shortcut_built", [id, button])


func _label_button(slot: Control, icon: String, title: String, action: Callable, width: float) -> Button:
    var bare: bool = Apps.uses_native_icon(icon) and Apps.custom_icon(icon) != null and not appearance.custom_icon_circles
    var button := U.button(slot,title,action,U.CLEAR if bare else U.FACE,U.INK,"",U.TOOL)
    button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    U.bind_appearance(button,^"icon",ui.shortcut_texture.bind(icon))
    U.bind_appearance(button,^"theme_override_constants/icon_max_width",func(): return roundi(U.px(U.ICON_MD) * icon_scale()))
    U.bind_appearance(button,^"custom_minimum_size:y",func(): return maxf(U.px(U.DENSE),U.px(U.TOOL) * icon_scale()))
    if button.get_combined_minimum_size().x > width:
        button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        button.custom_minimum_size.x = width
    return button


func _edit(event: InputEvent, corner: String, id: String) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
        app.consume()
        app.open("hud_shortcuts",{"corner":corner,"shortcut":id})


func _activate(id: String) -> void:
    if true in app.plugins.call_hook(&"hud_action", [id]): return
    if Catalog.open_paired_device(app,id): return
    if id == "mac_claude": app.open("claude")
    elif id == "mac_claude_chat": app.open("claude_chats")
    elif id == "codex": app.open("pip_chat")
    elif id.begins_with("app_") and id != "app_library":
        app.open("linux_app",{"kind":id.trim_prefix("app_")})
    else: app.open(id)
