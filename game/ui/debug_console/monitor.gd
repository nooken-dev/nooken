extends PanelContainer

const U = preload("res://ui/paint.gd")
const Logs = preload("res://ui/debug_console/logs.gd")
const LOG_INKS := [&"debug_console.message", &"debug_console.warning", &"debug_console.error"]
const FILTERS := ["All levels", "Warnings +", "Errors"]
const PAGE_SIZE := 200
const DOCK_SIZE := Vector2(704, 384)
const MARGIN := Vector2(14, 14)

var write_clipboard: Callable = DisplayServer.clipboard_set
var _app
var _screen: Control
var _logs: Logs
var _frame: StyleBoxFlat
var _body: VBoxContainer
var _badge: Button
var _full: Button
var _title_bar: Control
var _messages: RichTextLabel
var _search: LineEdit
var _errors: Button
var _pause: Button
var _filter: Button
var _older: Button
var _newer: Button
var _range: Label
var _copy_button: Button
var _save_button: Button

var _version := -1
var _notice_version := -1
var _entries: Array[Dictionary] = []
var _matches: Array[Dictionary] = []
var _page: Array[Dictionary] = []
var _log_inks: Array[Color] = []
var _end := 0
var _minimum := 0
var _font_size := U.metric(U.CAPTION)
var _paused := false
var _minimized := false
var _expanded := false
var _builder := false
var _dock := Vector2.INF
var _grab := Vector2.INF
var _dragged := false


func setup(controller, logs: Logs) -> void:
    _app = controller
    _screen = get_parent()
    _logs = logs
    name = "DebugMonitor"
    mouse_force_pass_scroll_events = false
    _frame = U.plate(&"debug_console.panel", U.R_CARD, U.MD, U.GAP, 0, U.TEAL, U.FOCUS)
    _read_preferences()
    _body = U.col(self, U.SNUG)
    _header()
    _search_row()
    _log_view()
    _footer()
    _badge = U.round_btn(self, "terminal", L10n.text("Open island log · Drag to move"), _restore, U.HERO, U.DARK, U.MINT)
    _badge.name = "DebugBadge"
    U.bind_color(_badge, ^"modulate", &"debug_console.badge_neutral")
    _badge.gui_input.connect(_drag_input)
    _badge.mouse_default_cursor_shape = Control.CURSOR_DRAG
    _screen.resized.connect(_layout)
    _set_minimized(_minimized)
    U.watch_palette(self, _draw)


func _header() -> void:
    var head := U.row(_body, U.SNUG)
    _title_bar = U.row(head, U.SM)
    _title_bar.name = "DebugLogTitle"
    _title_bar.mouse_filter = Control.MOUSE_FILTER_STOP
    _title_bar.mouse_default_cursor_shape = Control.CURSOR_DRAG
    _title_bar.tooltip_text = L10n.text("Drag to move the island log")
    _title_bar.gui_input.connect(_drag_input)
    U.stretch(_title_bar)
    U.texture(_title_bar, U.Art.icon("debug_console"), U.ICON_XL)
    U.txt(_title_bar, L10n.text("Island log"), U.BODY, U.PAPER, U.HEAVY).mouse_filter = Control.MOUSE_FILTER_IGNORE
    _errors = U.button(head, "", _set_filter.bind(Logs.Level.ERROR), U.CORAL, U.WHITE, "", U.MINI)
    _errors.tooltip_text = L10n.text("Show errors")
    _errors.hide()
    _full = U.round_btn(head, "full", L10n.text("Expand log"), _expand, U.DENSE, U.GHOST, U.MINT)
    _full.name = "DebugExpand"
    U.round_btn(head, "minus", L10n.text("Minimize to a movable icon"), _minimize, U.DENSE, U.GHOST, U.MINT).name = "DebugFold"


func _search_row() -> void:
    var row := U.row(_body, U.SNUG)
    _search = U.input(row, L10n.text("Search log messages"), "", U.DENSE)
    _search.name = "DebugLogSearch"
    _search.max_length = 160
    U.type_size(_search, U.CAPTION)
    _search.text_changed.connect(func(_text): _filter_matches())
    _filter = U.button(row, FILTERS[0], _cycle, U.MINT, U.PINE, "down", U.DENSE)
    _filter.name = "DebugLogFilter"
    _filter.tooltip_text = L10n.text("Cycle all levels, warnings and errors, or errors only")
    _filter.custom_minimum_size.x = 127
    _pause = U.button(row, L10n.text("Pause"), _toggle_pause, U.GHOST, U.WHITE, "", U.DENSE)
    _pause.name = "DebugPause"
    _pause.custom_minimum_size.x = 76


func _log_view() -> void:
    _messages = RichTextLabel.new()
    _messages.name = "DebugLog"
    _messages.accessibility_name = L10n.text("Game log")
    _messages.selection_enabled = true
    _messages.context_menu_enabled = true
    _messages.drag_and_drop_selection_enabled = false
    _messages.deselect_on_focus_loss_enabled = false
    _messages.focus_mode = Control.FOCUS_CLICK
    _messages.mouse_filter = Control.MOUSE_FILTER_STOP
    _messages.scroll_following = true
    _messages.gui_input.connect(_read_input)
    _messages.get_v_scroll_bar().gui_input.connect(_read_input)
    var mono := SystemFont.new()
    mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Cascadia Mono", "Menlo", "Consolas", "monospace"])
    _messages.add_theme_font_override("normal_font", mono)
    U.type_size(_messages,_font_size,&"normal_font_size")
    U.font_color(_messages, &"debug_console.selection_background", &"selection_color")
    _messages.add_theme_stylebox_override("normal", U.plate(&"debug_console.log_surface", U.R_SMALL, U.GAP, U.SNUG))
    _body.add_child(_messages)
    U.stretch(_messages, true)


func _footer() -> void:
    var row := U.row(_body, U.XS)
    _older = U.round_btn(row, "left", L10n.text("Older messages"), _turn_page.bind(-1), U.DENSE, U.GHOST, U.MINT)
    _older.name = "DebugOlder"
    _newer = U.round_btn(row, "right", L10n.text("Newer messages"), _turn_page.bind(1), U.DENSE, U.GHOST, U.MINT)
    _newer.name = "DebugNewer"
    _range = U.trim(U.txt(row, "", U.CAPTION, U.MINT), 100)
    _range.name = "DebugLogRange"
    var smaller := U.button(row, L10n.text("A−"), _change_font.bind(-1), U.GHOST, U.MINT, "", U.DENSE)
    smaller.name = "DebugSmaller"
    smaller.tooltip_text = L10n.text("Smaller log text")
    var larger := U.button(row, L10n.text("A+"), _change_font.bind(1), U.GHOST, U.MINT, "", U.DENSE)
    larger.name = "DebugLarger"
    larger.tooltip_text = L10n.text("Larger log text")
    _copy_button = U.button(row, L10n.text("Copy"), _copy, U.MINT, U.PINE, "copy", U.DENSE)
    _copy_button.name = "DebugCopy"
    _copy_button.tooltip_text = L10n.text("Copy the selection or all matching messages")
    _save_button = U.round_btn(row, "download", L10n.text("Save matching messages to a file"), _choose_export, U.DENSE, U.GHOST, U.MINT)
    _save_button.name = "DebugSaveLog"
    U.round_btn(row, "trash", L10n.text("Clear log history"), _clear, U.DENSE, U.GHOST, U.MINT).name = "DebugClearLog"
    _draw()


func _read_preferences() -> void:
    var prefs = _app.db.settings.get("debug_log", {})
    if not prefs is Dictionary: return
    _minimized = prefs.get("minimized", false) == true
    var font_size = prefs.get("font_size", U.metric(U.CAPTION))
    if font_size is float or font_size is int:
        _font_size = clampi(int(font_size), 11, 22)
    var dock = prefs.get("dock", [])
    if dock is Array and dock.size() == 2 and (dock[0] is int or dock[0] is float) and (dock[1] is int or dock[1] is float):
        _dock = Vector2(dock[0], dock[1]).clamp(Vector2.ZERO, Vector2.ONE)


func _remember() -> void:
    var settings: Dictionary = _app.db.settings
    settings.debug_log = {"minimized": _minimized, "font_size": _font_size,
        "dock": [_dock.x, _dock.y] if _dock.is_finite() else []}
    _app.db.persist("settings", settings)


func set_builder(active: bool) -> void:
    if _builder == active: return
    _builder = active
    _layout()


func _layout() -> void:
    var canvas := _screen.size
    if _expanded:
        position = Vector2(34, 104)
        size = canvas - Vector2(68, 238 if _builder else 220)
        return
    size = _badge.custom_minimum_size if _minimized else DOCK_SIZE.min(canvas - MARGIN * 2)
    var origin := _dock * canvas if _dock.is_finite() else (Vector2(118, 108) if _builder else Vector2(34, 188))
    position = _clamp_position(origin)


func _clamp_position(point: Vector2) -> Vector2:
    return point.clamp(MARGIN, (_screen.size - size - MARGIN).max(MARGIN))


func _drag_input(event: InputEvent) -> void:
    if _expanded or not event is InputEventMouse: return
    var pointer: Vector2 = event.global_position
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        if event.pressed:
            _grab = pointer - position
            _dragged = false
        else:
            _grab = Vector2.INF
            if _dragged: _remember()
            set_deferred("_dragged", false)
    elif event is InputEventMouseMotion and _grab.is_finite() and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
        if not _dragged and pointer.distance_to(position + _grab) < 5: return
        _dragged = true
        position = _clamp_position(pointer - _grab)
        _dock = position / _screen.size


func _minimize() -> void:
    _set_minimized(true)
    _remember()


func _restore() -> void:
    if _dragged: return
    _set_minimized(false)
    _remember()


func _set_minimized(value: bool) -> void:
    _minimized = value
    _body.visible = not value
    _badge.visible = value
    add_theme_stylebox_override("panel", StyleBoxEmpty.new() if value else _frame)
    if _expanded: _expand()
    _layout()
    refresh()


func _expand() -> void:
    _expanded = not _expanded
    U.glyph_icon(_full, "collapse" if _expanded else "full", U.MINT)
    _full.tooltip_text = L10n.text("Return to floating log") if _expanded else L10n.text("Expand log")
    _title_bar.mouse_default_cursor_shape = Control.CURSOR_ARROW if _expanded else Control.CURSOR_DRAG
    _title_bar.tooltip_text = "" if _expanded else L10n.text("Drag to move the island log")
    _layout()


func dismiss_expanded() -> bool:
    if not _expanded: return false
    _expand()
    return true


func has_text_focus() -> bool:
    return is_visible_in_tree() and (_search.has_focus() or _messages.has_focus())


func _change_font(amount: int) -> void:
    _font_size = clampi(_font_size + amount, 11, 22)
    U.type_size(_messages,_font_size,&"normal_font_size")
    _remember()


func _cycle() -> void:
    _set_filter((_minimum + 1) % FILTERS.size())


func _set_filter(level: int) -> void:
    _minimum = level
    _filter.text = FILTERS[level]
    _filter_matches()


func _filter_matches() -> void:
    var query := _search.text.strip_edges()
    _matches = []
    for entry in _entries:
        if entry.level >= _minimum and (query.is_empty() or entry.message.findn(query) >= 0):
            _matches.append(entry)
    _end = _matches.size()
    _draw()


func _turn_page(direction: int) -> void:
    _set_paused(true)
    _end = clampi(_end + direction * PAGE_SIZE, 0, _matches.size())
    _draw()


func _draw() -> void:
    var start := maxi(0, _end - PAGE_SIZE)
    var page := _matches.slice(start, _end)
    _older.disabled = start == 0
    _newer.disabled = _end >= _matches.size()
    _range.text = L10n.text("%d–%d of %d") % [start + 1, _end, _matches.size()] if _end else L10n.text("No matches")
    _copy_button.disabled = _end == 0
    _save_button.disabled = _end == 0
    var inks: Array[Color] = []
    for role in LOG_INKS: inks.append(U.foreground(role))
    var changed := page != _page
    if not changed and inks == _log_inks: return
    var scroll := _messages.get_v_scroll_bar()
    var prior := scroll.value
    _page = page
    _log_inks = inks
    _messages.clear()
    for i in _page.size():
        var entry := _page[i]
        if i: _messages.newline()
        _messages.push_color(_log_inks[entry.level])
        _messages.add_text(Logs.format(entry))
        _messages.pop()
    if changed and not page.is_empty():
        _messages.call_deferred("scroll_to_line", _messages.get_line_count() - 1)
    elif _paused:
        scroll.set_deferred("value", prior)


func _read_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP]:
        _set_paused(true)
    if event is InputEventKey and event.is_action_pressed("ui_text_select_all"):
        _set_paused(true)


func _set_paused(value: bool) -> void:
    _paused = value
    _pause.text = L10n.text("Resume") if _paused else L10n.text("Pause")
    _messages.scroll_following = not _paused


func _toggle_pause() -> void:
    _set_paused(not _paused)
    if not _paused:
        _messages.deselect()
        var scroll := _messages.get_v_scroll_bar()
        scroll.value = scroll.max_value
        _version = -1
        refresh()


func _matching_text() -> String:
    var lines := PackedStringArray()
    for entry in _matches: lines.append(Logs.format(entry))
    return "\n".join(lines)


func _copy() -> void:
    var selection := _messages.get_selected_text()
    var copy_text := selection if selection else _matching_text()
    if copy_text.is_empty(): return
    write_clipboard.call(copy_text)
    _app.toast(L10n.text("Log selection copied") if selection else L10n.text("%d log messages copied") % _matches.size(), "copy")


func _choose_export() -> void:
    _app.file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Save matching log messages",
        _export.bind(_matching_text()), "puffin-bay.log", PackedStringArray(["*.log ; Log file", "*.txt ; Text file"]))


func _export(path: String, contents: String) -> void:
    var file := FileAccess.open(path, FileAccess.WRITE)
    var saved := file != null and file.store_string(contents + "\n")
    if file: file.close()
    _app.toast(L10n.text("Log saved") if saved else L10n.text("Couldn’t save the log"), "check" if saved else "help")


func _clear() -> void:
    _logs.clear()
    _entries.clear()
    _filter_matches()
    refresh()


func refresh() -> void:
    var follow := not _paused and not _minimized
    var update := _logs.snapshot(_version if follow else _notice_version, follow)
    if not update: return
    _notice_version = update.version
    var errors: int = update.errors
    _errors.visible = errors > 0
    _errors.text = L10n.text("%d error%s") % [errors, "" if errors == 1 else "s"]
    U.bind_color(_badge, ^"modulate", &"debug_console.badge_error" if errors else &"debug_console.badge_neutral")
    if follow:
        _version = update.version
        _entries = update.entries
        _filter_matches()
