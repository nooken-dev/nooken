extends CanvasLayer
## Ask about the Linux desktop before loading or creating the first island.
signal finished

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Book := preload("res://ui/menu_book.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const PLUGIN_HOST_PATH := "res://plugins/host/manager.gd"

enum Step { CHOOSE, PLUGINS, DEDICATED, READY, PORTABLE }
enum Mode { ALONGSIDE, DEDICATED }
const INSTALL_PORTABLE := 24

var portable := false
var appearance := ""
var confirm_plugins: Callable
var current_plugins: Array[Dictionary] = []
var _mode := Mode.ALONGSIDE
var _options: Array[Dictionary] = []
var _plugin_records: Dictionary = {}
var _plugin_choices: Dictionary = {}
var _plugin_count: Label

var _step := Step.CHOOSE
var _center: CenterContainer
var _panel: PanelContainer
var _perch_layer: Control
var _mark: TextureRect
var _status: Label
var _back: Button
var _open: Button
var _command: LineEdit
var _terminal := -1
var _installer := OS.get_environment("NOOKEN_INSTALLER")


static func mode_file() -> String:
    return OS.get_environment("HOME").path_join(".config/puffin-bay/install-mode")


static func should_offer(profile: String) -> bool:
    return Config.flag("game.session", "install_prompt_enabled", true) \
        and OS.get_name() == "Linux" and DisplayServer.get_name() == "Wayland" \
        and not OS.has_environment("NOOKEN_WSLG") and not OS.has_environment("WSL_DISTRO_NAME") \
        and not OS.has_environment("WSL_INTEROP") and _supported_distro() \
        and FileAccess.file_exists(OS.get_environment("NOOKEN_INSTALLER")) \
        and not _desktop_configured() and not FileAccess.file_exists(StartupChoices.path(profile)) \
        and not FileAccess.file_exists(profile.path_join("island.json")) \
        and not FileAccess.file_exists(profile.path_join("island.last.json"))


static func _desktop_configured() -> bool:
    return OS.get_environment("XDG_CURRENT_DESKTOP") in ["Nooken", "PuffinBay"] or FileAccess.file_exists(mode_file())


static func _supported_distro() -> bool:
    for line in FileAccess.get_file_as_string("/etc/os-release").split("\n"):
        if line.begins_with("ID="):
            return line.trim_prefix("ID=").strip_edges().trim_prefix('"').trim_suffix('"') in ["omarchy", "arch", "ubuntu"]
    return false


func _ready() -> void:
    name = "InstallChoice"
    layer = 60
    U.apply_theme(appearance if appearance else U.theme_mode({}), "" if appearance else U.accent_mode({}))
    U.watch_appearance(self)
    var background := ColorRect.new()
    add_child(background)
    U.fill(background)
    U.bind_appearance(background, ^"color", U.color.bind(&"loading.background"))
    background.theme = U.theme()
    var inset := U.fill(U.pad(background, U.LG, U.LG))
    U.bind_appearance(inset, ^"theme_override_constants/margin_top", _perch_clearance)
    var scroll := U.scroll(inset)
    _center = U.center(scroll)
    U.stretch(_center, true)
    get_viewport().size_changed.connect(_resize_panel)
    U.watch_palette(self, _resize_panel)
    var watch := Timer.new()
    watch.wait_time = .5
    watch.timeout.connect(_check_setup)
    add_child(watch)
    watch.start()
    _show(Step.PLUGINS if confirm_plugins.is_valid() else (Step.PORTABLE if portable else Step.CHOOSE))


func _show(step: Step) -> void:
    _step = step
    if is_instance_valid(_panel):
        _center.remove_child(_panel)
        _panel.queue_free()
    _options.clear()
    _panel = U.sheet(_center, U.PAPER, U.R_DIALOG, U.XXL, U.XXL)
    _perch_layer = U.layer(_panel)
    _mark = U.texture(_perch_layer, Book.MARK, 0.)
    _mark.name = "SetupMark"
    _perch_layer.item_rect_changed.connect(_place_mark)
    _resize_panel()
    var body := U.col(_panel, U.LG)
    var focus: Button
    match step:
        Step.CHOOSE, Step.PORTABLE:
            var trial := step == Step.PORTABLE
            _header(body, L10n.text("Welcome to Nooken"), L10n.text("Choose how the game opens on this PC."))
            var options := _flow(body)
            if trial:
                _option(options, Mode.ALONGSIDE, L10n.text("Try without installing"),
                    L10n.text("Play for this session. The trial clears its saves when you quit."), "play")
                _option(options, Mode.DEDICATED, L10n.text("Install for this account"),
                    L10n.text("Keep your saves. Register Nooken as a sign-in session with administrator approval."), "download")
                _options[Mode.ALONGSIDE].button.name = "TryWithoutInstalling"
                _options[Mode.DEDICATED].button.name = "InstallForAccount"
            else:
                _option(options, Mode.ALONGSIDE, L10n.text("Alongside your desktop"),
                    L10n.text("Play as an app in your current Linux desktop."), "desktop")
                _option(options, Mode.DEDICATED, L10n.text("Boot into Nooken"),
                    L10n.text("Start this PC at the Nooken lock screen."), "power")
            _select_mode(_mode)
            var footer := _flow(body, FlowContainer.ALIGNMENT_END)
            _action(footer, L10n.text("Continue"), _continue_mode, U.ACTIVE, "right").name = "ContinueStartup"
            focus = _options[_mode].button
        Step.PLUGINS:
            focus = _show_plugins(body)
        Step.DEDICATED:
            _header(body, L10n.text("Boot into Nooken"), L10n.text("Setup opens a Linux terminal for administrator approval."))
            var note := U.row(U.sheet(body, U.WHITE, U.R_CARD, U.MD, U.MD), U.MD)
            U.glyph(note, "lock", U.ICON_LG)
            var copy := U.col(note, U.XS)
            U.stretch(copy)
            U.txt(copy, L10n.text("At the next boot"), U.LEAD, U.INK, U.HEAVY)
            _label(copy, L10n.text("Nooken opens at its lock screen. Unlock with your Linux account password."))
            _label(body, L10n.text("You can restore your previous desktop from a Linux terminal."))
            var footer := _flow(body, FlowContainer.ALIGNMENT_END)
            _back = _action(footer, L10n.text("Back"), _show.bind(Step.CHOOSE), U.FOG, "back")
            _action(footer, L10n.text("Copy setup command"), _copy_command, U.FOG, "copy")
            _open = _action(footer, L10n.text("Open setup terminal"), _open_terminal, U.ACTIVE, "terminal")
            _open.disabled = not FileAccess.file_exists("/usr/bin/foot")
            _command = U.input(body, L10n.text("Setup command"))
            _command.name = "SetupCommand"
            _command.editable = false
            _command.accessibility_name = L10n.text("Setup command")
            _command.clear_button_enabled = false
            U.interface_text(_command)
            _command.hide()
            focus = _back
        Step.READY:
            _header(body, L10n.text("Ready for the next boot"), L10n.text("Nooken will open when this PC restarts."))
            var footer := _flow(body, FlowContainer.ALIGNMENT_END)
            focus = _action(footer, L10n.text("Continue to the island"), finished.emit, U.ACTIVE, "play")
    _status = U.wrap(U.txt(body, "", U.BODY, U.SOFT))
    _status.hide()
    if step == Step.DEDICATED and _open.disabled:
        _message(L10n.text("Copy the setup command and run it in a Linux terminal."))
    _focus_choice.call_deferred(focus)


func _focus_choice(control: Button) -> void:
    if is_instance_valid(control) and control.is_inside_tree():
        control.grab_focus()


func _resize_panel() -> void:
    if not is_instance_valid(_panel): return
    var available := get_viewport().get_visible_rect().size.x - 2 * U.px(U.LG)
    _panel.custom_minimum_size.x = minf(U.px(U.BOOK_WIDTH), available)
    _place_mark()


func _place_mark() -> void:
    Book.place_mark(_mark, U.px(U.SECTION), U.px(U.EMBLEM))
    _mark.position -= _perch_layer.position


func _perch_clearance() -> int:
    return U.px(U.LG) + U.px(U.ICON_HERO)


func _header(parent: Node, title: String, subtitle: String) -> void:
    var header := U.col(parent, U.XS)
    U.wrap(U.txt(header, title, U.DISPLAY, U.HEADING_INK))
    U.wrap(U.txt(header, subtitle, U.BODY, U.SOFT))


func _flow(parent: Node, alignment := FlowContainer.ALIGNMENT_BEGIN) -> HFlowContainer:
    var flow := HFlowContainer.new()
    flow.alignment = alignment
    U.separation(flow, U.MD, &"h_separation")
    U.separation(flow, U.MD, &"v_separation")
    parent.add_child(flow)
    U.stretch(flow)
    return flow


func _option(parent: Node, mode: Mode, title: String, summary: String, symbol: String) -> void:
    var tile := U.pad(parent, 0, 0)
    U.stretch(tile, true)
    U.min_width(tile, U.LIMIT)
    var button := U.button(tile, "", _select_mode.bind(mode), U.FOG)
    button.name = "AlongsideDesktop" if mode == Mode.ALONGSIDE else "DedicatedDesktop"
    button.accessibility_description = summary
    U.stretch(button, true)
    U.min_height(button, U.TILE_MD)
    var copy := U.col(U.pad(tile, U.MD, U.MD), U.SM, BoxContainer.ALIGNMENT_CENTER)
    var header := U.row(copy, U.SM)
    var icon := U.glyph(header, symbol, U.ICON)
    var label := U.wrap(U.txt(header, title, U.LEAD, U.INK, U.HEAVY))
    U.stretch(label)
    U.gap(header, U.ICON_LG)
    var details := U.wrap(U.txt(copy, summary, U.BODY, U.SOFT))
    _options.append({"button": button, "title": label, "details": details, "icon": icon, "symbol": symbol})


func _select_mode(mode: Mode) -> void:
    _mode = mode
    for index in _options.size():
        var option := _options[index]
        var active := index == mode
        var ink := U.ACTIVE_INK if active else U.INK
        U.set_choice(option.button, active)
        option.button.focus_mode = Control.FOCUS_ALL if active else Control.FOCUS_CLICK
        option.button.accessibility_name = option.title.text + (L10n.text(", selected") if active else "")
        U.font_color(option.title, ink)
        U.font_color(option.details, ink if active else U.SOFT)
        U.glyph_icon(option.icon, option.symbol, ink)


func _continue_mode() -> void:
    if portable:
        var path := OS.get_environment("NOOKEN_PORTABLE_CHOICE_FILE")
        if _mode == Mode.DEDICATED:
            if not _portable_choice(path, "install"):
                _message(L10n.text("Couldn’t contact the portable installer. You can still try the game for this session."))
                return
            get_tree().quit(INSTALL_PORTABLE)
        else:
            _portable_choice(path, "trial")
            finished.emit()
    elif _mode == Mode.DEDICATED:
        _show(Step.DEDICATED)
    else:
        _alongside()


func _portable_choice(path: String, value: String) -> bool:
    if not path.is_absolute_path(): return false
    var request := FileAccess.open(path, FileAccess.WRITE)
    if not request: return false
    request.store_line(value)
    request.flush()
    return request.get_error() == OK


func _show_plugins(parent: Control) -> Button:
    if _plugin_records.is_empty():
        var host := load(PLUGIN_HOST_PATH) as GDScript
        _plugin_records = host.bundled_definitions()
        for id: String in _plugin_records.keys():
            if _plugin_records[id].get("blocked", false): _plugin_records.erase(id)
        var saved := {}
        for entry in current_plugins:
            if entry.bundled: saved[entry.id] = entry.enabled
        for id: String in _plugin_records:
            var value: Variant = saved.get(id)
            _plugin_choices[id] = value if value is bool else _plugin_records[id].default_enabled
    var header := U.col(parent, U.XS)
    var heading := U.row(header, U.MD)
    U.wrap(U.txt(heading, L10n.text("Choose plugins"), U.DISPLAY, U.HEADING_INK))
    _plugin_count = U.txt(heading, "", U.BODY, U.INK, U.HEAVY)
    _plugin_count.name = "SetupPluginCount"
    _update_plugin_count()
    U.wrap(U.txt(header, L10n.text("Plugins are optional. Change them in Settings → Integrations → Plugins."), U.BODY, U.SOFT))
    var surface := U.sheet(parent, U.WHITE, U.R_CARD, 0, 0)
    var scroll := U.scroll(surface)
    # The inner scroller reveals a complete row. The outer one only needs
    # to keep the list or the final action in view on short windows.
    var outer := _center.get_parent() as ScrollContainer
    outer.follow_focus = false
    scroll.follow_focus = false
    scroll.name = "SetupPluginList"
    scroll.accessibility_name = L10n.text("Available plugins")
    U.min_height(scroll, U.EDIT_PAGE)
    var list := U.col(U.stretch(U.pad(scroll, U.MD, U.SM)), U.SM)
    var ids := _plugin_records.keys()
    ids.sort_custom(func(a: String, b: String) -> bool:
        var left := L10n.text(_plugin_records[a].manifest.name)
        return left.naturalnocasecmp_to(L10n.text(_plugin_records[b].manifest.name)) < 0)
    var focus: Button
    for id: String in ids:
        var record: Dictionary = _plugin_records[id]
        var manifest: Dictionary = record.manifest
        var row := U.row(list, U.MD)
        var art := U.badge_texture("res://assets/badges/%s.svg" % record.badge)
        U.texture(row, art if art else U.glyph_texture(record.badge, U.PINE), U.BADGE)
        var copy := U.stretch(U.col(row, U.XXS))
        var title := L10n.text(manifest.name)
        var description := L10n.text(manifest.description)
        U.wrap(U.txt(copy, title, U.BODY, U.INK, U.HEAVY))
        U.wrap(U.txt(copy, description, U.SMALL, U.SOFT))
        var toggle := U.toggle(row, L10n.text("Enable %s") % title, _plugin_choices[id], Callable())
        toggle.name = "SetupPlugin_" + id.validate_node_name()
        toggle.accessibility_description = description
        toggle.focus_entered.connect(scroll.ensure_control_visible.bind(row))
        toggle.focus_entered.connect(outer.ensure_control_visible.bind(scroll))
        toggle.pressed.connect(_toggle_plugin.bind(id, toggle))
        if not focus: focus = toggle
    var footer := U.row(parent, U.MD, BoxContainer.ALIGNMENT_END)
    var hint := U.stretch(U.row(footer, U.SM))
    hint.name = "SetupPluginScrollHint"
    U.glyph(hint, "down", U.ICON_MD, U.SOFT)
    U.wrap(U.txt(hint, L10n.text("Scroll for more"), U.SMALL, U.SOFT))
    var bar := scroll.get_v_scroll_bar()
    # Stop prompting when only the list's bottom inset remains out of view.
    var update := func(): hint.visible = bar.value + bar.page < bar.max_value - U.px(U.SM)
    bar.changed.connect(update)
    bar.value_changed.connect(update.unbind(1))
    update.call()
    var next := U.primary(footer, L10n.text("Enter island"), _confirm_plugins, "right")
    next.name = "ApplyPluginChoices"
    next.focus_entered.connect(outer.ensure_control_visible.bind(next))
    return focus if focus else next


func _toggle_plugin(id: String, toggle: Button) -> void:
    _plugin_choices[id] = not _plugin_choices[id]
    U.set_toggle(toggle, _plugin_choices[id])
    _update_plugin_count()


func _update_plugin_count() -> void:
    _plugin_count.text = L10n.text("%d of %d enabled") % [_plugin_choices.values().count(true), _plugin_choices.size()]


func _confirm_plugins() -> void:
    var problem: String = confirm_plugins.call(_plugin_choices)
    if problem: _message(problem)
    else: finished.emit()


func _action(parent: Node, words: String, activate: Callable, fill: StringName, symbol: String) -> Button:
    var control := U.button(parent, words, activate, fill, U.INK, symbol)
    control.alignment = HORIZONTAL_ALIGNMENT_LEFT
    return control


func _label(parent: Node, words: String, size := U.BODY) -> void:
    U.wrap(U.txt(parent, words, size, U.INK))


func _message(words: String) -> void:
    _status.text = words
    _status.show()


func _alongside() -> void:
    var path := mode_file()
    var staged := "%s.%d" % [path, OS.get_process_id()]
    if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) == OK:
        var file := FileAccess.open(staged, FileAccess.WRITE)
        if file:
            file.store_line("alongside")
            var written := file.get_error() == OK
            file.close()
            if written and DirAccess.rename_absolute(staged, path) == OK:
                finished.emit()
                return
            DirAccess.remove_absolute(staged)
    _message(L10n.text("Nooken couldn’t save your choice. Check that your home directory is writable."))


func _copy_command() -> void:
    var path := "'" + _installer.replace("'", "'\"'\"'") + "'"
    _command.text = "/bin/bash " + path + " --mode dedicated" # l10n: verbatim shell command
    DisplayServer.clipboard_set(_command.text)
    _command.show()
    _command.grab_focus()
    _command.select_all()
    _message(L10n.text("Run this command in a Linux terminal."))


func _open_terminal() -> void:
    _terminal = OS.create_process("/usr/bin/foot", ["--hold", "--title=Nooken setup",
        "/bin/bash", _installer, "--mode", "dedicated"])
    if _terminal < 0:
        _message(L10n.text("Couldn’t open the setup terminal. Copy the command to run it yourself."))
        return
    _open.disabled = true
    _back.disabled = true
    _message(L10n.text("Finish setup in the terminal, then return here."))


func _check_setup() -> void:
    if _step != Step.DEDICATED: return
    if FileAccess.file_exists(mode_file()) and FileAccess.get_file_as_string(mode_file()).strip_edges() == "dedicated":
        _terminal = -1
        _show(Step.READY)
    elif _terminal >= 0 and not OS.is_process_running(_terminal):
        _terminal = -1
        _open.disabled = false
        _back.disabled = false
        _message(L10n.text("Setup hasn’t finished. Open the terminal again or copy the setup command."))


func _input(event: InputEvent) -> void:
    if not event is InputEventKey or not is_instance_valid(_panel): return
    if _step == Step.DEDICATED and not _back.disabled and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        _show(Step.CHOOSE)
    elif _step in [Step.CHOOSE, Step.PORTABLE]:
        if not (event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right") \
                or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")): return
        var focused := get_viewport().gui_get_focus_owner()
        if focused != _options[Mode.ALONGSIDE].button and focused != _options[Mode.DEDICATED].button: return
        get_viewport().set_input_as_handled()
        _select_mode(Mode.DEDICATED if focused == _options[Mode.ALONGSIDE].button else Mode.ALONGSIDE)
        _options[_mode].button.grab_focus()
