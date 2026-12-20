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


func setup(controller) -> void:
    app = controller
    ui = app.ui
    _top = _frame(ui.play_top,"HudTop")
    _bottom = _frame(ui.play_bottom,"HudBottom")
    ui.play.resized.connect(func(): relayout.call_deferred())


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
        var key := corner
        if corner == "bottom":
            if app.feeds.nested: key = "bottom_wayland"
            elif OS.get_name() == "macOS": key = "bottom_macos"
        var saved_ids: Variant = saved.get(corner) if saved is Dictionary else null
        var prior := {key:saved_ids} if saved_ids is Array else {}
        var ids: Array = Config.preferred(prior,PREFERENCES,key,fallback[corner])
        for id in ids:
            if id=="quick_find": id="launcher"
            if result[corner].size() >= capacity(corner): break
            if id is String and actions.has(id) and id not in result.top and id not in result.bottom:
                result[corner].append(id)
    return result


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


func rebuild() -> void:
    _buttons.clear()
    ui.pocket_btn = null
    ui.place_settings("settings" in pins.top or "settings" in pins.bottom)
    _space = _available_space()
    _group(_bottom,"bottom")
    _group(_top,"top")
    var margin: Vector2 = ui.shortcut_margin(true)
    var y: float = _top.get_rect().end.y + U.px(U.MD) if _top.visible else margin.y
    if ui.settings_btn.visible: y = maxf(y,ui.settings_btn.get_rect().end.y + U.px(U.MD))
    U.anchor(app.modules.options._fps,Control.PRESET_TOP_RIGHT,Vector2(66,25),Vector2(-margin.x,y))
    ui.arrange_hud()


func button_for(id: String) -> Button:
    return _buttons.get(id)


func _available_space() -> Array[Rect2]:
    return [ui.shortcut_space(true),ui.shortcut_space(false),ui.shortcut_space(false,true)]


func relayout() -> void:
    # Refreshing pocket contents and widget values can signal several layout
    # changes together. Keep focus and hovered buttons when their area is stable.
    if not pins.is_empty() and _space != _available_space(): rebuild()


func _group(frame: ScrollContainer, corner: String) -> void:
    var ids: Array = ui.tutorial.shortcuts(corner) if ui.teaching() else pins[corner]
    var top := corner == "top"
    # Preserve the distance from the anchored edge when resized or rebuilt.
    var offset := Vector2(_scroll_end(frame.get_h_scroll_bar()) - frame.scroll_horizontal,
        frame.scroll_vertical if top else _scroll_end(frame.get_v_scroll_bar()) - frame.scroll_vertical)
    U.clear(frame)
    ui._reveal(frame,not ids.is_empty())
    if ids.is_empty(): return

    var gap: Variant = ui.hud_gap("top_shortcut_gap_px",U.MD) if top else Config.integer("ui.hud","bottom_shortcut_gap_px",14,0,24)
    var body := U.col(frame,gap)
    var separation := body.get_theme_constant("separation")
    var side: float = U.control_size(ui.shortcut_side(top))
    var direction: String = appearance[corner + "_direction"]
    var bounds: Rect2 = ui.shortcut_space(top)
    # Long horizontal strips sit above the inventory so they can use the full width.
    if not top and (bounds.size.x < side or (direction == "horizontal" and
        ids.size() * (side + separation) - separation > bounds.size.x)):
        bounds = ui.shortcut_space(false,true)
    _place_buttons(body,corner,ids,direction,gap,separation,side,bounds.size)

    var natural := body.get_combined_minimum_size()
    var v_thickness := frame.get_v_scroll_bar().get_combined_minimum_size().x
    var h_thickness := frame.get_h_scroll_bar().get_combined_minimum_size().y
    var vertical := natural.y > bounds.size.y
    var horizontal := natural.x + (v_thickness if vertical else 0.) > bounds.size.x
    vertical = natural.y + (h_thickness if horizontal else 0.) > bounds.size.y
    frame.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
    frame.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if vertical else ScrollContainer.SCROLL_MODE_DISABLED
    frame.clip_contents = horizontal or vertical
    var size := (natural + Vector2(v_thickness if vertical else 0.,h_thickness if horizontal else 0.)).min(bounds.size)
    U.anchor(frame,Control.PRESET_TOP_RIGHT if top else Control.PRESET_BOTTOM_RIGHT,size,
        Vector2(bounds.end.x - ui.play.size.x,bounds.position.y if top else bounds.end.y - ui.play.size.y))
    if frame.clip_contents: _restore_scroll.call_deferred(frame,body,offset,top)


func _place_buttons(body: VBoxContainer, corner: String, ids: Array, direction: String,
        gap: Variant, separation: int, side: float, available: Vector2) -> void:
    var top := corner == "top"
    var step := side + separation
    var row_length := ids.size()
    if direction == "both":
        row_length = clampi(floori((available.x + separation) / step),1,COLUMNS[corner])
    var column_length := maxi(1,floori((available.y - side) / step))
    var group: BoxContainer = body if direction == "vertical" else U.row(body,gap,BoxContainer.ALIGNMENT_END)
    var overflow: HBoxContainer
    for index in ids.size():
        if direction == "both" and index >= row_length:
            if not overflow:
                overflow = U.row(body,gap,BoxContainer.ALIGNMENT_END)
                if not top: body.move_child(overflow,0)
            if (index - row_length) % column_length == 0:
                group = U.col(overflow,gap,BoxContainer.ALIGNMENT_BEGIN if top else BoxContainer.ALIGNMENT_END)
                overflow.move_child(group,0)
        _build_button(group,corner,ids[index],top)
        if not top and group is VBoxContainer: group.move_child(group.get_child(-1),0)


static func _scroll_end(bar: ScrollBar) -> float:
    return maxf(0.,bar.max_value - bar.page)


func _restore_scroll(frame: ScrollContainer, body: Control, offset: Vector2, top: bool) -> void:
    if not is_instance_valid(body) or body.get_parent() != frame: return
    frame.scroll_horizontal = roundi(_scroll_end(frame.get_h_scroll_bar()) - offset.x)
    frame.scroll_vertical = roundi(offset.y if top else _scroll_end(frame.get_v_scroll_bar()) - offset.y)


func _horizontal_wheel(event: InputEvent, frame: ScrollContainer) -> void:
    if frame.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED         or frame.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED: return
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP: frame.scroll_horizontal -= roundi(52. * event.factor)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: frame.scroll_horizontal += roundi(52. * event.factor)
        else: return
        frame.accept_event()


func _build_button(group: BoxContainer, corner: String, id: String, top: bool) -> void:
    var title: String = actions[id][0]
    var icon: String = actions[id][1]
    var action := _activate.bind(id)
    var slot: Control = ui.play_motion.slot(group)
    if group is VBoxContainer: slot.size_flags_horizontal = Control.SIZE_SHRINK_END
    var compact := top and id in ["launcher","help","system_panel"]
    var key: String = ui.key_hint(id,actions[id][2] if actions[id].size() > 2 else KEYS.get(id,""))
    var button: Button = ui._shortcut(slot,icon,key if key.length()<=3 else "",action,title,top,compact)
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
