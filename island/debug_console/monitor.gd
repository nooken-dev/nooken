extends PanelContainer

const U = preload("res://ui/paint.gd")
const Logs = preload("res://debug_console/logs.gd")
const COLORS := [Color("d2f5e6"), U.SUN, Color("ff9a88")]
const FILTERS := ["All", "Warnings +", "Errors"]

var _logs: Logs
var _version := -1
var _minimum := 0
var _paused := false
var _messages: RichTextLabel
var _errors: Button
var _pause: Button
var _filter: Button
var _tools: HBoxContainer
var _fold: Button


func setup(logs: Logs) -> void:
    _logs = logs
    name = "DebugMonitor"
    mouse_force_pass_scroll_events = false
    add_theme_stylebox_override("panel", U.plate(Color("143c3df5"), 23, 14, 11, 0, U.TEAL, 2))
    var body := U.col(self, 8)
    var head := U.row(body, 9)
    U.texture(head, U.Art.icon("debug_console"), 38)
    U.txt(head, "Island log", 20, U.PAPER, 940)
    U.gap(head)
    _errors = U.button(head, "", _set_filter.bind(Logs.Level.ERROR), U.CORAL, U.WHITE, "", 30, 11, 14, 16)
    _errors.tooltip_text = "Show errors"
    _fold = U.round_btn(head, "up", "Collapse log", _collapse, 32, U.GHOST, U.MINT)
    _fold.name = "DebugFold"

    _messages = RichTextLabel.new()
    _messages.name = "DebugLog"
    _messages.accessibility_name = "Game log"
    _messages.scroll_following = true
    _messages.mouse_filter = Control.MOUSE_FILTER_STOP
    _messages.add_theme_font_size_override("normal_font_size", 16)
    _messages.add_theme_stylebox_override("normal", U.plate(Color("102e31"), 13, 10, 8))
    body.add_child(_messages)
    U.stretch(_messages, true)

    _tools = U.row(body, 7)
    _filter = U.button(_tools, FILTERS[0], _cycle, U.MINT, U.PINE, "", 34, 10, 13, 16)
    _filter.name = "DebugLogFilter"
    _filter.tooltip_text = "Cycle through all messages, warnings and errors, or errors only"
    _filter.custom_minimum_size.x = 115
    _pause = U.button(_tools, "Pause", _toggle_pause, U.GHOST, U.WHITE, "", 34, 11, 13, 16)
    _pause.name = "DebugPause"
    U.gap(_tools)
    U.round_btn(_tools, "copy", "Copy visible log", _copy, 34, U.GHOST, U.MINT)
    U.button(_tools, "Clear log", _clear, U.GHOST, U.WHITE, "", 34, 11, 13, 16).name = "DebugClearLog"
    size = Vector2(425, 285)


func _collapse() -> void:
    _messages.visible = not _messages.visible
    _tools.visible = _messages.visible
    _fold.icon = U.Ink.line("up" if _messages.visible else "down", U.MINT)
    _fold.tooltip_text = "Collapse log" if _messages.visible else "Expand log"
    size = Vector2(425, 285) if _messages.visible else Vector2(325, 0)
    _version = -1
    refresh()


func _cycle() -> void:
    _set_filter((_minimum + 1) % FILTERS.size())


func _set_filter(level: int) -> void:
    _minimum = level
    _filter.text = FILTERS[level]
    _messages.get_v_scroll_bar().value = _messages.get_v_scroll_bar().max_value
    if _paused: _toggle_pause()
    if not _messages.visible: _collapse()
    _version = -1
    refresh()


func _toggle_pause() -> void:
    _paused = not _paused
    _pause.text = "Resume" if _paused else "Pause"
    if not _paused:
        _messages.get_v_scroll_bar().value = _messages.get_v_scroll_bar().max_value
        _version = -1
        refresh()


func _copy() -> void:
    DisplayServer.clipboard_set(_messages.get_parsed_text())


func _clear() -> void:
    _logs.clear()
    _messages.clear()
    refresh()


func refresh() -> void:
    var update := _logs.snapshot(_version)
    if not update: return
    _version = update.version
    var errors := 0
    # Freeze the visible buffer while reading older lines, even if the ring
    # wraps. Resume jumps to the newest message, including any missed errors.
    var scroll := _messages.get_v_scroll_bar()
    if not _paused and _messages.visible and scroll.value + scroll.page < scroll.max_value - 1:
        _toggle_pause()
    var draw := not _paused and _messages.visible
    var first := true
    if draw: _messages.clear()
    for entry in update.entries:
        if entry[0] == Logs.Level.ERROR: errors += 1
        if not draw or entry[0] < _minimum: continue
        if not first: _messages.newline()
        first = false
        _messages.push_color(COLORS[entry[0]])
        _messages.add_text(entry[1])
        _messages.pop()
    _errors.visible = errors > 0
    _errors.text = "%d error%s" % [errors, "" if errors == 1 else "s"]
    if draw: _messages.call_deferred("scroll_to_line", _messages.get_line_count() - 1)
