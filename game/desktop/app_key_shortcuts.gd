extends RefCounted
## Launch shortcuts are profile-wide and follow the registry ID across workspaces.
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const Bindings := preload("res://desktop/keybindings.gd")
const SECTION := "input.app_shortcuts"
const SAVE := "app_key_shortcuts"
const OVERRIDES := "app_shortcut_overrides"
const NATIVE_MIGRATED := "_native_defaults_recovered"
const PAGE := "app_key_shortcut"
# These desktop commands are only dispatched by the native Linux keyboard model.
const NATIVE_ACTIONS := ["lock","escape","sound","bluetooth","wifi","power","settings","system_panel","clock","capture"]

var space
var app
var _stock: Bindings
var _active_overrides := {}
var _field: LineEdit
var _record: Button
var _recording := false

func setup(workspace) -> void:
    space = workspace
    app = space.desk.app
    if not space.keys.bindings: _stock = Bindings.new()
    _recover_legacy_defaults()
    catalog_changed()
    app.pages[PAGE] = present
    U.Config.watch(space,[SECTION],_refresh)

static func _code(value: Variant) -> int:
    if not value is String: return 0
    var code := Bindings._file_chord(value)
    var key := code & KEY_CODE_MASK
    return code if key >= KEY_A and key <= KEY_Z and code > 0 else 0

static func _label(code: int) -> String:
    return Bindings.physical_label(code,"Super") if code else ""

static func event_code(event: InputEventKey) -> int:
    var key: int = event.keycode if event.keycode else event.physical_keycode
    return key | event.get_modifiers_mask() if key >= KEY_A and key <= KEY_Z else 0

func _saved() -> Dictionary:
    var saved: Variant = app.db.settings.get(SAVE)
    return saved if saved is Dictionary else {}

func _overrides() -> Dictionary:
    var saved: Variant = app.db.settings.get(OVERRIDES)
    return saved if saved is Dictionary else {}

func _recover_legacy_defaults() -> void:
    var native: Bindings = space.keys.bindings
    if not native or _saved().is_empty() or _overrides().has(NATIVE_MIGRATED): return
    var codes := _saved().values().map(_code)
    var restored := native.recover_app_defaults(codes)
    var overrides := _overrides().duplicate()
    for id: String in restored: overrides[id] = _label(restored[id])
    overrides[NATIVE_MIGRATED] = true
    app.db.settings[OVERRIDES] = overrides
    native.save()

func catalog_changed() -> void:
    var claimed := _chords().values()
    var active := {}
    var overrides := _overrides()
    for id: String in overrides:
        var code := _code(overrides[id])
        if code in claimed: active[id] = code
    _active_overrides = active
    if space.keys.bindings: space.keys.bindings.app_reservations = active

func _chords() -> Dictionary:
    var saved := _saved()
    var result := {}
    for kind: String in saved:
        var key := _code(saved[kind])
        if key and Apps.available(kind) and key not in result.values(): result[kind] = key
    for entry in U.Config.array(SECTION,"defaults",[]):
        if not entry is Dictionary: continue
        var kind := str(entry.get("app",""))
        var key := _code(entry.get("key"))
        if key and Apps.available(kind) and not saved.has(kind) and not result.has(kind) and key not in result.values():
            result[kind] = key
    return result

func assignments() -> Dictionary:
    var result := _chords()
    for kind: String in result:
        result[kind] = _label(result[kind])
    return result

func action_conflicts(code: int) -> Array[String]:
    var result: Array[String] = []
    if not code: return result
    var native: Bindings = space.keys.bindings
    var model := native if native else _stock
    var alias: bool = not native and space.keys.alternate() and (code & (Bindings.CTRL | Bindings.ALT | Bindings.WIN)) == (Bindings.CTRL | Bindings.ALT)
    for id: String in model.rows:
        var row: Dictionary = model.rows[id]
        if row.scope in ["build","drag","wheel"]: continue
        if native:
            if model.translate(model.active_code(id)) == code: result.append(id)
        elif stock_action_enabled(id) and id not in NATIVE_ACTIONS:
            if row.code == code or (alias and row.code == (code ^ (Bindings.CTRL | Bindings.ALT | Bindings.WIN))
                    and id not in ["select_all","copy","cut","paste"]):
                result.append(id)
    return result

func stock_action_enabled(id: String) -> bool:
    return not _active_overrides.has(id)

func stock_claimed(event: InputEventKey, desktop_only: bool) -> bool:
    var code := event_code(event)
    if not code: return false
    for id: String in _active_overrides:
        var row: Dictionary = _stock.rows.get(id,{})
        if desktop_only and row.get("scope") != "desktop": continue
        if _active_overrides[id] == code or row.get("code") == code: return true
    return false

func bound_app(code: int) -> String:
    var kind: Variant = _chords().find_key(code)
    return kind if kind != null else ""

func app_for(event: InputEventKey) -> String:
    var code := event_code(event)
    if not code: return ""
    var kind := bound_app(code)
    if kind: return kind if action_conflicts(code).is_empty() else ""
    if not space.keys.bindings and space.keys.alternate() and (code & (Bindings.CTRL | Bindings.ALT | Bindings.WIN)) == (Bindings.CTRL | Bindings.ALT):
        var super_code := code ^ (Bindings.CTRL | Bindings.ALT | Bindings.WIN)
        if action_conflicts(code).is_empty() and action_conflicts(super_code).is_empty(): return bound_app(super_code)
    return ""

func clear_app(code: int) -> void:
    var kind := bound_app(code)
    if not kind: return
    var saved := _saved().duplicate()
    saved[kind] = ""
    _store_assignments(saved)
    _refresh(false)

func _store_assignments(saved: Dictionary, code := 0, conflicts: Array[String] = []) -> void:
    app.db.settings[SAVE] = saved
    var overrides := _overrides().duplicate()
    var claimed := _chords().values()
    for id: String in overrides.keys():
        if id != NATIVE_MIGRATED and _code(overrides[id]) not in claimed: overrides.erase(id)
    for id: String in conflicts: overrides[id] = _label(code)
    if space.keys.bindings: overrides[NATIVE_MIGRATED] = true
    app.db.settings[OVERRIDES] = overrides
    catalog_changed()

static func context_event(event: InputEvent) -> bool:
    if event is InputEventMouseButton:
        return event.pressed and event.button_index == MOUSE_BUTTON_RIGHT
    return event is InputEventKey and event.pressed and not event.echo and (
        event.keycode == KEY_MENU or (event.keycode == KEY_F10 and event.get_modifiers_mask() == KEY_MASK_SHIFT))

func decorate(host: Control, button: Button, key: String) -> void:
    if not key: return
    var compact := key.replace("Super + ","⊞").replace("Ctrl + ","⌃").replace("Alt + ","⌥").replace("Shift + ","⇧")
    app.ui._hotkey(button,compact,host).name = "AppShortcutBadge"
    button.accessibility_description = (button.accessibility_description + " · " if button.accessibility_description else "") + L10n.text("Launch shortcut ") + key

# A reusable result button disconnects this handler before changing apps.
func bind_button(host: Control, button: Button, kind: String, key: String) -> Callable:
    if not Apps.available(kind): return Callable()
    button.set_meta("app_id",kind)
    decorate(host,button,key)
    button.tooltip_text += ("    " + key if key else "") + L10n.text("\nRight-click or Shift + F10 for keyboard shortcut")
    var handler := func(event: InputEvent):
        if not context_event(event): return
        button.accept_event()
        edit(kind)
    button.gui_input.connect(handler)
    return handler

func edit(kind: String, hud := {}) -> void:
    if Apps.available(kind): app.open(PAGE,{"kind":kind,"hud":hud})

func record(event: InputEventKey) -> bool:
    if not _recording or not is_instance_valid(_field): return false
    if event.echo: return true
    if event.keycode == KEY_ESCAPE and not event.get_modifiers_mask():
        _set_recording(false)
        return true
    var code := event_code(event)
    if code and not space.keys.altgr(event):
        _field.text = _label(code)
        _field.text_changed.emit(_field.text)
        _set_recording(false)
    return true

func _set_recording(active: bool) -> void:
    _recording = active
    _record.text = L10n.text("Listening…") if active else L10n.text("Record",&"shortcut")
    if not active: _field.grab_focus()

func _conflict_names(kind: String, code: int) -> PackedStringArray:
    var model: Bindings = space.keys.bindings if space.keys.bindings else _stock
    var names := PackedStringArray()
    var other := bound_app(code)
    if other and other != kind: names.append(Apps.display_name(other))
    for id in action_conflicts(code): names.append(model.rows[id].title)
    return names

func present(params: Dictionary) -> void:
    var kind := str(params.get("kind",""))
    var current: String = assignments().get(kind,"")
    app.ui.dim()
    var center := U.center(app.ui.overlay)
    U.fill(center,U.XL)
    var sheet := U.sheet(center,U.PAPER,U.R_DIALOG,U.XL,U.XL)
    sheet.name = "AppKeyShortcut"
    var fit := func(): sheet.custom_minimum_size.x = minf(center.size.x,U.px(U.BOOK_WIDTH))
    center.resized.connect(fit)
    U.watch_palette(sheet,fit)
    fit.call()
    var body := U.col(sheet,U.MD)
    var header := U.row(body,U.SM)
    U.texture(header,app.ui.badge(Apps.choice(kind)[2]),U.ICON_XL)
    var titles := U.stretch(U.col(header,U.XXS))
    U.wrap(U.txt(titles,L10n.text("App keyboard shortcut"),U.HEADING,U.INK,U.HEAVY))
    U.trim(U.txt(titles,Apps.display_name(kind),U.SMALL,U.SOFT))
    U.round_btn(header,"close",L10n.text("Cancel    Esc"),app.back,U.COMPACT)
    U.wrap(U.txt(body,L10n.text("Type a letter or a combination such as Ctrl + Z, or record it below."),U.SMALL,U.SOFT))
    var entry := U.row(body,U.SM)
    var field := U.input(entry,L10n.text("e.g. C or Ctrl + Z"),current,U.ACTION)
    field.name = "AppShortcutLetter"
    field.accessibility_name = L10n.text("App keyboard shortcut")
    _field = field
    _recording = false
    _record = U.secondary(entry,L10n.text("Record",&"shortcut"),func(): _set_recording(not _recording),"keyboard")
    _record.name = "RecordAppShortcut"
    var status := U.wrap(U.txt(body,"",U.SMALL,U.SOFT))
    status.name = "AppShortcutStatus"
    var actions := Layout.flow(body)
    actions.alignment = FlowContainer.ALIGNMENT_END
    if current:
        U.button(actions,L10n.text("Remove"),_save.bind(kind,0),U.FOG,U.INK,"trash",U.COMPACT).name = "RemoveAppShortcut"
    U.button(actions,L10n.text("Cancel"),app.back,U.FOG,U.INK,"",U.COMPACT)
    var save := U.button(actions,L10n.text("Save"),Callable(),U.PINE,U.WHITE,"check",U.COMPACT)
    save.name = "SaveAppShortcut"
    var proposal := {"conflicts":PackedStringArray()}
    var validate := func(_value: String):
        var code := _code(field.text)
        var conflicts := _conflict_names(kind,code)
        proposal.conflicts = conflicts
        status.text = L10n.text("%s is assigned to %s. Replace shortcut will give it to this app.") % [_label(code),", ".join(conflicts)] if conflicts else (
            "Use a letter with optional Ctrl, Alt, Shift or Super." if field.text and not code else "")
        status.visible = not status.text.is_empty()
        save.text = L10n.text("Replace shortcut") if conflicts else L10n.text("Save")
        save.disabled = not code
    save.pressed.connect(func():
        var code := _code(field.text)
        if _conflict_names(kind,code) != proposal.conflicts:
            validate.call(field.text)
        elif code: _save(kind,code))
    field.text_changed.connect(validate)
    field.text_submitted.connect(func(_value: String):
        if not save.disabled and _conflict_names(kind,_code(field.text)).is_empty(): save.pressed.emit())
    if params.get("hud",{}):
        U.button(body,L10n.text("Edit HUD shortcuts"),app.open.bind("hud_shortcuts",params.hud,false),U.FOG,U.INK,"grid",U.COMPACT)
    validate.call(field.text)
    field.grab_focus()
    field.select_all()
    app.ui.set_window_panel(sheet)

func _save(kind: String, code: int) -> void:
    var conflicts := action_conflicts(code)
    var saved := _saved().duplicate()
    if code:
        var previous := bound_app(code)
        if previous and previous != kind: saved[previous] = ""
        for other: String in saved:
            # An uninstalled app cannot reserve a letter indefinitely.
            if other != kind and _code(saved[other]) == code and not Apps.available(other):
                saved.erase(other)
    saved[kind] = _label(code)
    _store_assignments(saved,code,conflicts)
    app.db.remember()
    app.back()
    _refresh(false)

func _refresh(redraw := true) -> void:
    catalog_changed()
    if not app.initialized: return
    app.ui.shortcuts.rebuild()
    app.ui.refresh_keys()
    space.dock._last = ""
    space.refresh_dock()
    if redraw and app.mode in ["app_library","quick_find","computer",PAGE]: app.redraw()
    elif app.monitors.mode == app.monitors.Mode.PICK: app.monitors.controls.populate_shortcuts()
