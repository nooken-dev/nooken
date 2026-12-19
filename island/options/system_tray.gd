extends RefCounted
## The native watcher owns icons even while the tray is closed. Only fetch
## snapshots on this page. A late reply must not reopen a dismissed menu.
const U := preload("res://ui/paint.gd")
var app
var _request: Callable
var _session: Callable
var _panel: VBoxContainer
var _items: VBoxContainer
var _audio: Button
var _power: Button
var _clock: Button
var _icons := []
var _menu := {}
var _serial := 0
var _delay := 0.
var _fetching := false
var _acting := false
var _problem := ""
var _reading := false
var _buttons := {}


func setup(controller, host) -> void:
    app = controller
    _request = host.request
    _session = host.session


func draw(parent: VBoxContainer, change: Callable) -> void:
    _panel = parent
    var shortcuts := U.row(parent, 10)
    _audio = U.button(shortcuts, "Sound", change.bind("sound"), U.MINT, U.PINE, "volume", 55)
    _power = U.button(shortcuts, "Power", change.bind("power"), &"settings.tray_power_background", U.INK, "power", 55)
    _clock = U.button(shortcuts, app.ui.stamp.text, change.bind("clock"), &"settings.tray_clock_background", U.INK, "clock", 55)
    _clock.tooltip_text = "Date & time"
    _power.name = "TrayPower"
    for button in [_audio, _power, _clock]: U.stretch(button)
    var sheet := U.sheet(parent, U.WHITE, 26, 20, 17, 0)
    U.stretch(sheet, true)
    _items = U.col(sheet, 10)
    var session_buttons := U.row(parent, 10)
    for key: String in preload("res://options/controls.gd").SESSION:
        var spec: Array = preload("res://options/controls.gd").SESSION[key]
        var danger := key == "shutdown"
        var button := U.button(session_buttons, spec[0], _session.bind(key), &"settings.warning_background" if danger else U.FOG,
            &"settings.warning_text" if danger else U.DARK, spec[1], 46, 12, 16, 17)
        button.name = "Tray" + key.capitalize()
        button.disabled = true
        _buttons[spec[2]] = button
        U.stretch(button)
    _render()
    _refresh(true)


func leave() -> void:
    _serial += 1
    _panel = null
    _items = null
    _icons = []
    _buttons.clear()
    _menu = {}
    _acting = false
    _fetching = false
    _reading = false
    _problem = ""


func tick(dt: float) -> void:
    _delay -= dt
    if _delay <= 0. and not _menu and not _acting: _refresh(false)


func _refresh(full: bool) -> void:
    _delay = 5.
    _clock.text = app.ui.stamp.text
    if not _reading:
        _reading = true
        _request.call("controls", {"action":"status" if full else "summary"}, _summary.bind(_serial))
    if not _fetching and not _acting:
        _fetching = true
        _request.call("tray", {"action":"status"}, _snapshot.bind(_serial))


func _summary(data: Dictionary, ticket: int) -> void:
    if ticket != _serial: return
    _reading = false
    var level := int(data.get("volume",-1))
    var battery := int(data.get("battery",-1))
    _audio.text = "Sound" if level < 0 else ("Muted" if data.get("muted",false) else "Volume  %d%%" % level)
    _power.text = "AC power" if data.get("ac") == true else "Power"
    if battery >= 0:
        var state := "Charging" if data.get("battery_status") == "Charging" else "Battery"
        _power.text = "%s  %d%%" % [state,battery]
    for key in _buttons:
        if data.has(key): _buttons[key].disabled = not data[key]


func _snapshot(result: Dictionary, ticket: int) -> void:
    if ticket != _serial: return
    _fetching = false
    if _menu or _acting: return
    var rows: Array = result.get("items", [])
    var error: String = result.get("error","")
    if rows != _icons or error != _problem:
        _icons = rows
        _problem = error
        _render()


func _render() -> void:
    U.clear(_items)
    var header := U.row(_items, 10)
    if _menu:
        U.round_btn(header, "back", "Return to the tray", cancel_prompt, 38, U.FOG, U.PINE)
    U.trim(U.txt(header, _menu.get("title", "System tray"), 22, U.DARK, 940))
    if not _menu:
        U.button(header, "Refresh", _refresh.bind(true), U.MINT, U.PINE, "reload", 38, 12, 13, 16)
    if _problem:
        U.wrap(U.txt(_items, _problem, 16, &"settings.warning_text", 820))
    var rows: Array = _menu.get("rows", _icons)
    if rows.is_empty():
        U.gap(_items)
        U.glyph(U.row(_items, 0, BoxContainer.ALIGNMENT_CENTER), "grid", 36, U.PINE)
        U.txt(_items, "No menu actions" if _menu else "No tray apps", 21, U.DARK, 920, HORIZONTAL_ALIGNMENT_CENTER)
        if not _menu:
            U.txt(_items, "Apps that publish a tray icon will appear here.", 17, U.SOFT, 730, HORIZONTAL_ALIGNMENT_CENTER)
        U.gap(_items)
        return
    var list := U.col(U.scroll(_items), 7)
    U.stretch(list)
    for i in rows.size():
        var row: Dictionary = rows[i]
        var title: String = row.get("title", "Application")
        if _menu:
            var glyph := "right" if row.get("submenu",false) else ("check" if row.get("checked",false) else "")
            var entry := U.button(list, title, _act.bind({"action":"menu","id":_menu.id,"entry":row.id}, _menu.title),
                U.FOG, U.INK, glyph, 44, 15, 15, 17)
            entry.name = "TrayEntry" + str(i)
            entry.clip_text = true
            entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
            entry.tooltip_text = title
            entry.disabled = not row.get("enabled",true)
            continue
        var strip := U.row(list, 8)
        var tint := &"settings.tray_attention_background" if row.get("status") == "NeedsAttention" else &"settings.tray_item_background"
        var button := U.button(strip, title, _act.bind({"action":"activate","id":row.id},title),
            tint, U.INK, _icon(row), 52, 16, 17, 18)
        button.name = "TrayItem" + str(i)
        button.clip_text = true
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.tooltip_text = title
        button.gui_input.connect(_pointer.bind(row))
        U.stretch(button)
        U.round_btn(strip, "more", "Open menu", _act.bind({"action":"context","id":row.id}, title),
            48, U.MINT, U.PINE).name = "TrayMenu" + str(i)


func _icon(row: Dictionary) -> Variant:
    var raw: String = row.get("icon","")
    if not raw.is_empty():
        var image := Image.new()
        if image.load_png_from_buffer(Marshalls.base64_to_raw(raw)) == OK:
            return ImageTexture.create_from_image(image)
    return "grid"


func _pointer(event: InputEvent, row: Dictionary) -> void:
    if not event is InputEventMouseButton or not event.pressed: return
    if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
        var verb := "context" if event.button_index == MOUSE_BUTTON_RIGHT else "secondary"
        _act({"action":verb, "id":row.id}, row.title)
        app.consume()


func _act(args: Dictionary, title: String) -> void:
    if _acting: return
    _acting = true
    _request.call("tray",args,_acted.bind(_serial, args, title))


func _acted(result: Dictionary, ticket: int, args: Dictionary, title: String) -> void:
    if ticket != _serial: return
    _acting = false
    _problem = result.get("error","")
    _menu = {}
    if result.has("menu"):
        _menu = {"id":args.id, "title":title, "rows":result.menu}
    elif args.action == "activate" and result.get("token","") and app.feeds.nested:
        var space = app.monitors.workspace
        if space.find_window(result.token):
            app.close_all()
            space.attach(result.token)
            return
    _render()


func cancel_prompt() -> bool:
    if not _menu: return false
    _menu = {}
    _problem = ""
    _render()
    return true
