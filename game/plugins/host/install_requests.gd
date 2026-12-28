extends Timer
## A copied command or desktop link can only open a review. Never execute clipboard text.
const Catalog := preload("res://plugins/host/catalog.gd")
const INBOX := "user://plugin-install.request"
var _app
var _pending := ""
var _last_copy := ""
var _generation := 0
var _read_host := false


func start_listening(app) -> void:
    _app = app
    wait_time = 0.4
    ignore_time_scale = true
    timeout.connect(_poll)
    if DisplayServer.get_name() != "headless":
        get_window().focus_entered.connect(_focus)
        if GameConfig.flag("plugins", "detect_install_commands", true):
            _last_copy = _host_copy()
    start()


func _focus() -> void:
    # Give Wayland time to deliver the new selection after keyboard focus.
    _read_host = true


func _host_copy() -> String:
    if not DisplayServer.clipboard_has(): return ""
    return Catalog.parse(DisplayServer.clipboard_get())


func _poll() -> void:
    if OS.get_name() == "Linux" and FileAccess.file_exists(INBOX):
        var file := FileAccess.open(INBOX, FileAccess.READ)
        if file:
            var request := file.get_buffer(2049).get_string_from_utf8()
            file.close()
            var age := Time.get_unix_time_from_system() - FileAccess.get_modified_time(INBOX)
            DirAccess.remove_absolute(ProjectSettings.globalize_path(INBOX))
            if age >= 0 and age < 300: receive(request)
    var detect := GameConfig.flag("plugins", "detect_install_commands", true)
    if _read_host:
        _read_host = false
        if detect: _copied(_host_copy())
    var native = _app.db.native
    if native.has_method("desktop_plugin_copy"):
        var generation: int = native.desktop_clipboard_generation()
        if generation != _generation:
            _generation = generation
            if detect and generation:
                _app.service.watch(native.desktop_plugin_copy(), _app_copy.bind(generation))
    if not _pending or _app.busy or _app._choosing_file() or _app.ui.teaching(): return
    if _app.mode not in ["", "settings", "plugins", "plugin_catalog"]: return
    var slug := _pending
    _pending = ""
    _app.open("plugin_install", {"slug": slug})


func _app_copy(data: Dictionary, generation: int) -> void:
    if generation == _generation and GameConfig.flag("plugins", "detect_install_commands", true):
        _copied(Catalog.parse(data.get("clipboard_text", "")))


func _copied(slug: String) -> void:
    if slug == _last_copy: return
    _last_copy = slug
    if slug: _queue(slug)


func receive(value: String) -> void:
    var slug := Catalog.parse(value)
    if slug: _queue(slug)


func _queue(slug: String) -> void:
    if _app.mode == "plugin_install" and _app.args.get("slug") == slug: return
    _pending = slug
