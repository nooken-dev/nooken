extends RefCounted
## Edit the shortcut order and choose shortcuts from the desktop catalog.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")

var _pins
var _search: LineEdit
var _body: VBoxContainer


func open(pins, body: VBoxContainer, search: LineEdit) -> void:
    _pins = pins
    _body = body
    _search = search
    _pins.changed.connect(_draw)
    _search.text_changed.connect(_filter)
    _draw()


func close() -> void:
    if not _pins: return
    _pins.changed.disconnect(_draw)
    _search.text_changed.disconnect(_filter)
    _pins = null
    _search = null
    _body = null


func _filter(_query: String) -> void:
    _draw()


func _draw() -> void:
    var owner := _body.get_viewport().gui_get_focus_owner()
    var focused: String = ""
    var focused_kind: String = ""
    if owner and _body.is_ancestor_of(owner):
        focused = owner.name
        focused_kind = owner.get_meta(&"dock_app", "")
    U.clear(_body)
    var query := _search.text.strip_edges()
    var installed := {}
    var apps: Array = _pins.apps()
    apps.sort_custom(func(a: Dictionary, b: Dictionary):
        return a.title.naturalnocasecmp_to(b.title) < 0)
    for app: Dictionary in apps:
        installed[app.kind] = true

    var pinned := _section("PinnedApps", L10n.text("Pinned apps"))
    var ids: Array[String] = _pins.ids
    for index in ids.size():
        var kind := ids[index]
        var title: String = _pins.app_title(kind)
        if not query or title.containsn(query):
            var row := _app_row(pinned, kind, title, installed.has(kind))
            _action(row, kind, "MoveLeft", "left", L10n.text("Move %s left") % title,
                _pins.move.bind(kind, -1), index > 0)
            _action(row, kind, "MoveRight", "right", L10n.text("Move %s right") % title,
                _pins.move.bind(kind, 1), index + 1 < ids.size())
            _action(row, kind, "Unpin", "minus", L10n.text("Unpin %s from the dock") % title,
                _pins.set_pinned.bind(kind, false))
    if pinned.get_child_count() == 1:
        _message(pinned, L10n.text("No apps pinned") if ids.is_empty() else L10n.text("No matching apps"))

    var available := _section("AvailableDockApps", L10n.text("Installed Linux apps"))
    var matching := false
    for app: Dictionary in apps:
        var kind: String = app.kind
        var title: String = app.title
        if query and not title.containsn(query): continue
        matching = true
        if kind in ids: continue
        var row := _app_row(available, kind, title)
        _action(row, kind, "Pin", "pin", L10n.text("Pin %s to the dock") % title,
            _pins.set_pinned.bind(kind, true))
    if available.get_child_count() == 1:
        var empty := L10n.text("No Linux apps available")
        if matching: empty = L10n.text("All matching apps are pinned")
        elif not apps.is_empty(): empty = L10n.text("No matching apps")
        _message(available, empty)

    if focused_kind:
        var target := _body.find_child(focused, true, false) as Button
        if not target or target.disabled:
            var action := "Unpin" if focused_kind in ids else "Pin"
            target = _body.find_child("%s-%s" % [action, focused_kind], true, false) as Button
        (target if target else _search).grab_focus()


func _section(key: String, title: String) -> VBoxContainer:
    var section := U.col(_body, U.XXS)
    section.name = key
    var caption := Enamel.label(U.wrap(U.txt(section, title, U.MICRO, &"sandbox.muted")))
    U.type_size(caption, U.MICRO)
    U.min_height(caption, U.ICON)
    return section


func _app_row(parent: VBoxContainer, kind: String, title: String, available := true) -> HBoxContainer:
    var row := U.row(parent, U.SNUG)
    U.min_height(row, U.MINI)
    var icon: Texture2D = _pins.app_icon(kind)
    if icon: U.texture(row, icon, U.ICON_MD)
    else: U.glyph(row, Enamel.fallback(kind), U.ICON_MD, &"sandbox.muted")
    var words := U.col(row, U.HAIR)
    U.stretch(words)
    var label := Enamel.label(U.trim(U.txt(words, title, U.BODY, &"sandbox.readout")))
    label.tooltip_text = title
    if not available: _message(words, L10n.text("Unavailable"))
    return row


static func _message(parent: VBoxContainer, text: String) -> void:
    Enamel.label(U.wrap(U.txt(parent, text, U.BODY, &"sandbox.muted")))


static func _action(parent: HBoxContainer, kind: String, id: String, icon: String,
        title: String, callback: Callable, enabled := true) -> void:
    var button := Enamel.symbol(U.secondary(parent, "", callback, icon, U.MINI))
    button.name = "%s-%s" % [id, kind]
    button.set_meta(&"dock_app", kind)
    button.accessibility_name = title
    button.tooltip_text = title
    button.disabled = not enabled
