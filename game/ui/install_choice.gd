extends CanvasLayer
## Ask about the Linux desktop before loading or creating the first island.
signal finished

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
enum Step { CHOOSE, DEDICATED, READY }

var _step := Step.CHOOSE
var _center: CenterContainer
var _panel: PanelContainer
var _status: Label
var _back: Button
var _open: Button
var _command: LineEdit
var _terminal := -1
var _installer := OS.get_environment("PUFFIN_INSTALLER")


static func mode_file() -> String:
    return OS.get_environment("HOME").path_join(".config/puffin-bay/install-mode")


static func should_offer(profile: String) -> bool:
    return OS.get_name() == "Linux" and DisplayServer.get_name() == "Wayland" \
        and not OS.has_environment("PUFFIN_WSLG") and not OS.has_environment("WSL_DISTRO_NAME") \
        and not OS.has_environment("WSL_INTEROP") and OS.get_environment("XDG_CURRENT_DESKTOP") != "PuffinBay" \
        and _supported_distro() and Config.flag("game.session", "install_prompt_enabled", true) \
        and FileAccess.file_exists(OS.get_environment("PUFFIN_INSTALLER")) \
        and not FileAccess.file_exists(mode_file()) \
        and not FileAccess.file_exists(profile.path_join("island.json")) \
        and not FileAccess.file_exists(profile.path_join("island.last.json"))


static func _supported_distro() -> bool:
    for line in FileAccess.get_file_as_string("/etc/os-release").split("\n"):
        if line.begins_with("ID="):
            return line.trim_prefix("ID=").strip_edges().trim_prefix('"').trim_suffix('"') in ["omarchy", "arch", "ubuntu"]
    return false


func _ready() -> void:
    name = "InstallChoice"
    layer = 60
    U.apply_theme(U.theme_mode({}))
    U.watch_appearance(self)
    var background := ColorRect.new()
    add_child(background)
    U.fill(background)
    U.bind_appearance(background, ^"color", U.color.bind(&"loading.background"))
    background.theme = U.theme()
    var scroll := U.scroll(U.fill(U.pad(background, U.LG, U.LG)))
    _center = U.center(scroll)
    U.stretch(_center, true)
    get_viewport().size_changed.connect(_resize_panel)
    U.watch_palette(self, _resize_panel)
    var watch := Timer.new()
    watch.wait_time = .5
    watch.timeout.connect(_check_setup)
    add_child(watch)
    watch.start()
    _show(Step.CHOOSE)


func _show(step: Step) -> void:
    _step = step
    if is_instance_valid(_panel):
        _center.remove_child(_panel)
        _panel.queue_free()
    _panel = U.sheet(_center)
    _resize_panel()
    var body := U.col(_panel, U.MD)
    var focus: Button
    match step:
        Step.CHOOSE:
            _label(body, "How will you use Puffin Bay?", U.HEADING)
            focus = _action(body, "Use alongside my desktop", _alongside, U.ACTIVE, "desktop")
            U.wrap(U.txt(body, "Play inside your current Linux desktop.", U.BODY, U.SOFT))
            _action(body, "Boot into Puffin Bay", _show.bind(Step.DEDICATED), U.FOG, "power")
            U.wrap(U.txt(body, "Make Puffin Bay your desktop and open it when this PC starts.", U.BODY, U.SOFT))
        Step.DEDICATED:
            _label(body, "Boot into Puffin Bay", U.HEADING)
            _label(body, "Setup needs administrator approval. On the next boot, Puffin Bay opens at its lock screen. Use your Linux account password to unlock.")
            _label(body, "You can switch back to your previous desktop from a Linux terminal.")
            _open = _action(body, "Open setup terminal", _open_terminal, U.ACTIVE, "terminal")
            _open.disabled = not FileAccess.file_exists("/usr/bin/foot")
            _action(body, "Copy setup command", _copy_command, U.FOG, "copy")
            _back = _action(body, "Back", _show.bind(Step.CHOOSE), U.FOG, "back")
            _command = U.input(body, "Setup command")
            _command.name = "SetupCommand"
            _command.editable = false
            _command.accessibility_name = "Setup command"
            _command.clear_button_enabled = false
            U.interface_text(_command)
            _command.hide()
            focus = _back
        Step.READY:
            _label(body, "Puffin Bay is ready to boot", U.HEADING)
            _label(body, "Restart when you’re ready. You can play in this session now.")
            focus = _action(body, "Continue to the island", finished.emit, U.ACTIVE, "play")
    _status = U.wrap(U.txt(body, "", U.BODY, U.SOFT))
    _status.hide()
    if step == Step.DEDICATED and _open.disabled:
        _message("Copy the setup command and run it in a Linux terminal.")
    focus.grab_focus.call_deferred()


func _resize_panel() -> void:
    if not is_instance_valid(_panel): return
    var available := get_viewport().get_visible_rect().size.x - 2 * U.px(U.LG)
    _panel.custom_minimum_size.x = minf(U.px(U.BOOK_WIDTH), available)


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
    _message("Puffin Bay couldn’t save your choice. Check that your home directory is writable.")


func _copy_command() -> void:
    var path := "'" + _installer.replace("'", "'\"'\"'") + "'"
    _command.text = "/bin/bash " + path + " --mode dedicated"
    DisplayServer.clipboard_set(_command.text)
    _command.show()
    _command.grab_focus()
    _command.select_all()
    _message("Run this command in a Linux terminal.")


func _open_terminal() -> void:
    _terminal = OS.create_process("/usr/bin/foot", ["--hold", "--title=Puffin Bay setup",
        "/bin/bash", _installer, "--mode", "dedicated"])
    if _terminal < 0:
        _message("Couldn’t open the setup terminal. Copy the command to run it yourself.")
        return
    _open.disabled = true
    _back.disabled = true
    _message("Finish setup in the terminal, then return here.")


func _check_setup() -> void:
    if _step != Step.DEDICATED: return
    if FileAccess.file_exists(mode_file()) and FileAccess.get_file_as_string(mode_file()).strip_edges() == "dedicated":
        _terminal = -1
        _show(Step.READY)
    elif _terminal >= 0 and not OS.is_process_running(_terminal):
        _terminal = -1
        _open.disabled = false
        _back.disabled = false
        _message("Setup hasn’t finished. Open the terminal again or copy the setup command.")


func _unhandled_key_input(event: InputEvent) -> void:
    if _step == Step.DEDICATED and not _back.disabled and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        _show(Step.CHOOSE)
