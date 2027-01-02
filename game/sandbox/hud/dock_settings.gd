extends RefCounted
## Edit one numbered shortcut at a time, even when the dock itself is hidden.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const DockPins := preload("res://sandbox/hud/dock_pins.gd")
const SYMBOLS := preload("res://sandbox/hud/symbols.svg")

var _pins: DockPins
var _body: VBoxContainer
var _search: LineEdit
var _slots: GridContainer
var _selected := 0
var _selection: Label
var _empty: Button
var _builtins: GridContainer
var _available: VBoxContainer
var _message: Label
var _first: Button
var _catalog: Array = []
var _revision := -1


func open(pins: DockPins, body: VBoxContainer, search: LineEdit) -> void:
    _pins = pins
    _body = body
    _search = search
    _search.placeholder_text = L10n.text("Search actions and apps")
    _search.accessibility_name = _search.placeholder_text
    _search.text_changed.connect(_filter)
    _search.text_submitted.connect(_submit)
    _search.gui_input.connect(_search_input)
    _selected = 0
    var header := U.row(body, U.SM)
    Enamel.label(U.wrap(U.txt(header, L10n.text("Choose a slot, then an action or app."), U.CAPTION, &"sandbox.muted")))
    var add := Enamel.button(U.secondary(header, L10n.text("Add slot"), _add, "plus", U.MINI))
    add.name = "AddDockSlot"
    _slots = U.grid(body, 4, U.XS)
    _slots.name = "DockSlots"
    var current := U.row(body, U.SM)
    _selection = Enamel.label(U.wrap(U.txt(current, "", U.SMALL, &"sandbox.windows")), true)
    _selection.name = "DockSelection"
    _empty = Enamel.button(U.secondary(current, L10n.text("Empty"), _assign.bind(""), "minus", U.MINI))
    _empty.name = "DockEmpty"

    _builtins = U.grid(_section("DockActions", L10n.text("Built-in actions")), 2, U.XXS)
    var titles := [L10n.text("Apps", &"sandbox"), L10n.text("Windows"), L10n.text("Next", &"sandbox"),
        L10n.text("Tile"), L10n.text("Hide"), L10n.text("Left"), L10n.text("Right"), L10n.text("Center")]
    for index in DockPins.DEFAULT_ACTIONS.size():
        var action: String = DockPins.DEFAULT_ACTIONS[index]
        var button := _choice(_builtins, action, titles[index])
        button.name = "DockAction_" + action
        # The dock sprite includes space for a bezel. Crop it to the symbol.
        var art := AtlasTexture.new()
        art.atlas = SYMBOLS
        var edge := SYMBOLS.get_height()
        art.region = Rect2(index * edge, 0, edge, edge).grow(-edge * .18)
        button.icon = art
        _artwork(button, false)

    _available = U.col(_section("AvailableDockApps", L10n.text("Installed Linux apps")), U.HAIR)
    _message = Enamel.label(U.wrap(U.txt(body, "", U.CAPTION, &"sandbox.muted")))
    body.resized.connect(_fit)
    U.watch_palette(body, _fit)
    _pins.changed.connect(_refresh)
    _refresh()


func close() -> void:
    if not _pins: return
    _pins.changed.disconnect(_refresh)
    _search.text_changed.disconnect(_filter)
    _search.text_submitted.disconnect(_submit)
    _search.gui_input.disconnect(_search_input)
    _pins = null
    _body = null
    _search = null
    _first = null
    _catalog.clear()
    _revision = -1


func _fit() -> void:
    var width := _body.size.x + U.px(U.XS)
    _slots.columns = clampi(floori(width / (U.px(U.HERO) + U.px(U.XS))), 1, 4)
    _builtins.columns = 2 if width >= U.px(U.PICKER) else 1


func _refresh() -> void:
    var owner := _body.get_viewport().gui_get_focus_owner()
    var focused := owner.name if owner and _body.is_ancestor_of(owner) else &""
    var apps := _pins.apps()
    if _revision != DockPins.Apps.revision or _catalog != apps:
        _catalog = apps
        _revision = DockPins.Apps.revision
        U.clear(_available)
        var sorted := apps.duplicate()
        sorted.sort_custom(func(a: Dictionary, b: Dictionary): return a.title.naturalnocasecmp_to(b.title) < 0)
        for app: Dictionary in sorted:
            var button := _choice(_available, DockPins.LAUNCH_PREFIX + app.kind, app.title, app.kind)
            button.name = "DockAppChoice_" + app.kind
    _filter(_search.text)

    U.clear(_slots)
    var slots := _pins.slots
    _selected = mini(_selected, slots.size() - 1)
    for index in slots.size():
        var action := slots[index]
        var source := DockPins.DEFAULT_ACTIONS.find(action)
        var icon: Texture2D
        var title := L10n.text("Empty")
        var fallback := "minus"
        if source >= 0:
            var choice := _builtins.get_child(source) as Button
            title = choice.text
            icon = choice.icon
        elif action:
            var kind := action.trim_prefix(DockPins.LAUNCH_PREFIX)
            title = _pins.app_title(kind)
            if not _pins.app_available(kind): title = L10n.text("%s unavailable") % title
            icon = _pins.app_icon(kind)
            fallback = Enamel.fallback(kind)
        var number := index + 1
        var slot := U.secondary(_slots, str(number), _select.bind(index), "" if icon else fallback, U.DENSE)
        slot.name = "DockSlot%d" % number
        slot.tooltip_text = L10n.text("Slot %d · %s") % [number, title]
        slot.gui_input.connect(_slot_input.bind(slot, index))
        U.stretch(slot)
        if icon: slot.icon = icon
        _style_slot(slot, index == _selected)
    if focused:
        var target := _body.find_child(focused, true, false) as Button
        (target if target and target.is_visible_in_tree() else _search).grab_focus()


func _style_slot(slot: Button, selected: bool) -> void:
    U.set_choice(slot, selected, false)
    Enamel.button(slot, selected, U.XS)
    U.min_height(slot, U.DENSE)
    if not slot.has_meta(&"button_symbol"): _artwork(slot, not slot.icon is AtlasTexture)
    slot.accessibility_name = slot.tooltip_text + (L10n.text(", selected") if selected else "")
    if selected: _selection.text = slot.tooltip_text


func _select(index: int) -> void:
    if index != _selected:
        _style_slot(_slots.get_child(_selected), false)
        _selected = index
        _style_slot(_slots.get_child(index), true)
    _slots.get_child(index).grab_focus()


func _add() -> void:
    var index := _pins.add_slot()
    if index >= 0: _select(index)


func _assign(action: String) -> void:
    _pins.assign_slot(_selected, action)
    _slots.get_child(_selected).grab_focus()


func _slot_input(event: InputEvent, slot: Button, index: int) -> void:
    if not event is InputEventKey or not event.pressed or event.echo or event.get_modifiers_mask(): return
    match event.keycode:
        KEY_DELETE:
            slot.accept_event()
            _select(index)
            _assign("")
        KEY_ENTER, KEY_KP_ENTER:
            slot.accept_event()
            _select(index)
            _search.grab_focus()
            _search.select_all()


func _search_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and event.keycode == KEY_DOWN and _first:
        _search.accept_event()
        _first.grab_focus()


func _filter(text: String) -> void:
    var query := text.strip_edges()
    _first = null
    for group: Container in [_builtins, _available]:
        var matches := false
        for choice: Button in group.get_children():
            choice.visible = not query or choice.text.containsn(query)
            if not choice.visible: continue
            matches = true
            if not _first: _first = choice
        group.get_parent().visible = matches
    if query and not _first and _empty.text.nocasecmp_to(query) == 0: _first = _empty
    _message.visible = not _first or (not query and _catalog.is_empty())
    _message.text = L10n.text("No matches") if query else L10n.text("No Linux apps available")


func _submit(text: String) -> void:
    if text.strip_edges() and _first: _first.pressed.emit()


func _section(key: String, title: String) -> VBoxContainer:
    var section := U.col(_body, U.XXS)
    section.name = key
    var caption := Enamel.label(U.wrap(U.txt(section, title, U.MICRO, &"sandbox.muted")))
    U.type_size(caption, U.MICRO)
    U.min_height(caption, U.ICON)
    return section


func _choice(parent: Container, action: String, title: String, kind := "") -> Button:
    var fallback := Enamel.fallback(kind) if kind else ""
    var button := Enamel.menu_row(U.secondary(parent, title, _assign.bind(action), fallback), kind)
    button.tooltip_text = title
    button.accessibility_name = title
    button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    U.stretch(button)
    return button


static func _artwork(button: Button, native: bool) -> void:
    U.icon_width(button, U.ICON_MD)
    button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    if not native: return
    for state: StringName in U.BUTTON_STATES:
        U.font_color(button, Color.WHITE, StringName("icon_" + state + "_color"))
