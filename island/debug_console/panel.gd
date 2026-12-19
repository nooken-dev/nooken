extends Node

const U = preload("res://ui/paint.gd")
const Logs = preload("res://debug_console/logs.gd")
const INK := Color("c9ead6")
const SCREEN := Color("18312f")

var app
var _logs: Logs
var _view: TextEdit
var _filter: OptionButton
var _command: LineEdit
var _response: Label
var _version := -1


func setup(controller) -> void:
    app = controller
    _logs = Logs.start() as Logs
    app.pages.debug_console = present


func present(params: Dictionary) -> void:
    if app.db.objects.get(params.get("id", ""), {}).get("kind") != "debug_console":
        app.back.call_deferred()
        return
    var profile := "Test save" if app.session_profile else "Main save"
    var frame: VBoxContainer = app.ui.window("Debug Console", 880, 574, profile+"   ·   "+app.db.title(app.db.area))
    var tools := U.row(frame, 8)
    _filter = OptionButton.new()
    _filter.name = "DebugLogFilter"
    _filter.accessibility_name = "Log level"
    _filter.custom_minimum_size = Vector2(185, 38)
    _filter.add_theme_font_size_override("font_size", 16)
    _filter.add_theme_color_override("font_color", U.INK)
    _filter.add_theme_stylebox_override("normal", U.plate(U.FOG, 12, 10))
    for label in ["All logs", "Warnings and errors", "Errors only"]:
        _filter.add_item(label)
    tools.add_child(_filter)
    _filter.item_selected.connect(_change_filter)
    U.gap(tools)
    U.button(tools, "Copy log", _copy, U.FOG, U.INK, "copy", 38, 13, 13, 16)

    var mono := SystemFont.new()
    mono.font_names = ["Cascadia Mono", "Consolas", "Menlo", "DejaVu Sans Mono", "monospace"]
    _view = TextEdit.new()
    _view.name = "DebugLog"
    _view.accessibility_name = "Game log"
    _view.editable = false
    _view.placeholder_text = "No messages at this log level."
    _view.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
    _view.custom_minimum_size.y = 240
    _view.add_theme_font_override("font", mono)
    _view.add_theme_font_size_override("font_size", 16)
    _view.add_theme_color_override("font_readonly_color", INK)
    _view.add_theme_color_override("font_placeholder_color", Color("9dbcb0"))
    _view.add_theme_stylebox_override("read_only", U.plate(SCREEN, 15, 14, 12))
    frame.add_child(_view)
    U.stretch(_view, true)

    var prompt := U.row(frame, 9)
    U.glyph(prompt, "terminal", 24, U.PINE)
    _command = U.input(prompt, "Enter a command   ·   help", "", 42)
    _command.name = "DebugCommand"
    _command.max_length = 64
    _command.add_theme_font_override("font", mono)
    _command.add_theme_font_size_override("font_size", 16)
    _command.text_submitted.connect(_run)
    U.button(prompt, "Run", func(): _run(_command.text), U.PINE, U.WHITE, "", 42)
    _response = U.wrap(U.txt(frame, "", 16, U.SOFT, 740))
    _response.name = "DebugResponse"
    _response.custom_minimum_size.y = 23

    var actions := U.row(frame, 9)
    U.button(actions, "Reset game", _request.bind("reset"), U.FOG, U.INK, "history", 42).name = "DebugReset"
    U.button(actions, "Start fresh", _request.bind("fresh"), U.MINT, U.PINE, "home", 42).name = "DebugFresh"
    if app.session_profile:
        U.button(actions, "Return to main save", _request.bind("main"), U.PINE, U.WHITE, "back", 42).name = "DebugMain"

    var refresh := Timer.new()
    refresh.wait_time = .4
    refresh.autostart = true
    refresh.timeout.connect(_refresh)
    frame.add_child(refresh)
    _version = -1
    _refresh()


func _change_filter(_index: int) -> void:
    _view.deselect()
    _version = -1
    _refresh()


func _refresh() -> void:
    if _view.has_selection(): return
    var update := _logs.snapshot(_version, _filter.selected)
    if update.is_empty(): return
    _version = update.version
    if _view.text == update.text: return
    var scroll := _view.get_v_scroll_bar()
    var follow := scroll.value + scroll.page >= scroll.max_value - 1.
    var previous := scroll.value
    _view.text = update.text
    _view.set_deferred("scroll_vertical", float(_view.get_total_visible_line_count()) if follow else previous)


func _copy() -> void:
    if not _view.text: return
    DisplayServer.clipboard_set(_view.text)
    _response.text = "Copied the visible log."


func _run(input: String) -> void:
    _command.clear()
    match input.strip_edges().to_lower():
        "": pass
        "help": _response.text = "help   ·   status   ·   clear   ·   reset   ·   fresh" + ("   ·   main" if app.session_profile else "")
        "status":
            _response.text = "Save revision %d   ·   %s   ·   %d FPS" % [app.db.revision,
                RenderingServer.get_current_rendering_method(), Engine.get_frames_per_second()]
        "clear":
            _logs.clear()
            _view.deselect()
            _refresh()
            _response.text = "Cleared the console log."
        "reset": _request("reset")
        "fresh": _request("fresh")
        "main":
            if app.session_profile: _request("main")
            else: _response.text = "You’re already in your main save."
        _: _response.text = "Unknown command. Type help for the available commands."


func _request(action: String) -> void:
    if app.mode != "debug_console" or app.checking_quit: return
    app.checking_quit = true
    await app.modules.editor.prepare_quit()
    app.checking_quit = false
    if app.mode == "debug_console":
        app.open("confirm_quit", {"session_action": action})
