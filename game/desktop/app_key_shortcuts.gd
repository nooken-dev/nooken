extends RefCounted
## Launch shortcuts are profile-wide and follow the registry ID across workspaces.
const U := preload("res://ui/paint.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const SECTION := "input.app_shortcuts"
const SAVE := "app_key_shortcuts"
const PAGE := "app_key_shortcut"

var space
var app

func setup(workspace) -> void:
    space = workspace
    app = space.desk.app
    app.pages[PAGE] = present
    U.Config.watch(space,[SECTION],_refresh)

static func _letter(value: Variant) -> String:
    if not value is String: return ""
    var key: String = value.strip_edges().to_upper()
    return key if key.length() == 1 and key >= "A" and key <= "Z" else ""

func _saved() -> Dictionary:
    var saved: Variant = app.db.settings.get(SAVE)
    return saved if saved is Dictionary else {}

func assignments() -> Dictionary:
    var saved := _saved()
    var result := {}
    for kind: String in saved:
        var key := _letter(saved[kind])
        if key and Apps.available(kind) and key not in result.values(): result[kind] = key
    for entry in U.Config.array(SECTION,"defaults",[]):
        if not entry is Dictionary: continue
        var kind := str(entry.get("app",""))
        var key := _letter(entry.get("key"))
        if key and Apps.available(kind) and not saved.has(kind) and not result.has(kind) and key not in result.values():
            result[kind] = key
    return result

func app_for(event: InputEventKey) -> String:
    if event.get_modifiers_mask() or event.keycode < KEY_A or event.keycode > KEY_Z: return ""
    var kind: Variant = assignments().find_key(String.chr(event.keycode))
    return kind if kind != null else ""

static func context_event(event: InputEvent) -> bool:
    if event is InputEventMouseButton:
        return event.pressed and event.button_index == MOUSE_BUTTON_RIGHT
    return event is InputEventKey and event.pressed and not event.echo and (
        event.keycode == KEY_MENU or (event.keycode == KEY_F10 and event.get_modifiers_mask() == KEY_MASK_SHIFT))

func decorate(art: TextureRect, button: Button, key: String) -> void:
    if not key: return
    var badge := U.sheet(art,U.ACTIVE,U.R_CHIP,U.XXS,U.HAIR)
    badge.name = "AppShortcutBadge"
    badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.txt(badge,key,U.MICRO,U.ACTIVE_INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    U.anchor(badge,Control.PRESET_TOP_RIGHT)
    button.accessibility_description = (button.accessibility_description + " · " if button.accessibility_description else "") + "Launch shortcut " + key

func bind_icon(art: TextureRect, button: Button, kind: String, key: String) -> void:
    if not Apps.available(kind): return
    button.set_meta("app_id",kind)
    decorate(art,button,key)
    button.tooltip_text += ("    " + key if key else "") + "\nRight-click or Shift + F10 for keyboard shortcut"
    button.gui_input.connect(func(event: InputEvent):
        if not context_event(event): return
        button.accept_event()
        edit(kind))

func edit(kind: String) -> void:
    if Apps.available(kind): app.open(PAGE,{"kind":kind})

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
    U.trim(U.txt(titles,"App keyboard shortcut",U.HEADING,U.INK,U.HEAVY))
    U.trim(U.txt(titles,Apps.display_name(kind),U.SMALL,U.SOFT))
    U.round_btn(header,"close","Cancel    Esc",app.back,U.COMPACT)
    U.wrap(U.txt(body,"Choose one letter from A to Z. Press it on the Puffin Bay desktop or with an app icon focused.",U.SMALL,U.SOFT))
    var field := U.input(body,"A–Z",current,U.ACTION)
    field.name = "AppShortcutLetter"
    field.accessibility_name = "Shortcut letter"
    var status := U.wrap(U.txt(body,"",U.SMALL,U.SOFT))
    status.name = "AppShortcutStatus"
    var actions := U.row(body,U.SM,BoxContainer.ALIGNMENT_END)
    if current:
        U.button(actions,"Remove",_save.bind(kind,""),U.FOG,U.INK,"trash",U.COMPACT).name = "RemoveAppShortcut"
    U.button(actions,"Cancel",app.back,U.FOG,U.INK,"",U.COMPACT)
    var save := U.button(actions,"Save",func(): _save(kind,_letter(field.text)),U.PINE,U.WHITE,"check",U.COMPACT)
    save.name = "SaveAppShortcut"
    var validate := func(_value: String):
        var key := _letter(field.text)
        var owner: Variant = assignments().find_key(key)
        var taken: bool = owner != null and owner != kind
        status.text = "%s is already assigned to %s." % [key,Apps.display_name(owner)] if taken else (
            "Enter one letter from A to Z." if field.text and not key else "")
        status.visible = not status.text.is_empty()
        save.disabled = not key or taken
    field.text_changed.connect(validate)
    field.text_submitted.connect(func(_value: String):
        if not save.disabled: save.pressed.emit())
    validate.call(field.text)
    field.grab_focus()
    field.select_all()
    app.ui.set_window_panel(sheet)

func _save(kind: String, key: String) -> void:
    var saved := _saved().duplicate()
    if key:
        for other: String in saved:
            # An uninstalled app cannot reserve a letter indefinitely.
            if other != kind and _letter(saved[other]) == key and not Apps.available(other):
                saved.erase(other)
    saved[kind] = key
    app.db.settings[SAVE] = saved
    app.db.remember()
    app.back()
    _refresh(false)

func _refresh(redraw := true) -> void:
    if not app.initialized: return
    space.dock._last = ""
    space.refresh_dock()
    if redraw and app.mode in ["app_library","quick_find","computer","projects",PAGE]: app.redraw()
    elif app.monitors.mode == app.monitors.Mode.PICK: app.monitors.controls.populate_shortcuts()
