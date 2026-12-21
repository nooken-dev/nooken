extends Node
## The island visitor reflects the selected Hermes profile's events and opens its official dashboard.
const U := preload("res://ui/paint.gd")
const Props := preload("res://world/props.gd")
const Observer := preload("res://plugins/external/hermes/observer.gd")
const Character := preload("res://plugins/external/hermes/character/hermes.tscn")
const ID := "puffin.hermes"
const VISITOR := "@hermes"
const LANDING := Vector2(1.86, 4.2)

var app
var observer := Observer.new()
var character: Node3D
var _motion_reduced := false
var _last_launch := -2000


func activate(controller, manager) -> void:
    app = controller
    character = Character.instantiate()
    character.name = "HermesVisitor"
    Props.shade(character, .85, .65)
    app.stage.add_child(character)
    manager.own(ID, character)
    app.stage.interactive_characters[VISITOR] = {"actor": character,
        "bounds": AABB(Vector3(-.38, 0., -.29), Vector3(.76, 1.55, .58)),
        "label": "Open Hermes dashboard", "open": open_dashboard}
    add_child(observer)
    observer.changed.connect(character.set_activity)
    observer.notice.connect(func(message: String): app.toast(message, "agent"))
    observer.start(events_directory())
    app.stage.regenerated.connect(_place_character)
    app.tick.connect(_tick)
    U.Config.watch(self, ["world.animation", "preferences.display", "profile"], _motion)
    _place_character()
    _motion()


func deactivate() -> void:
    observer.stop()
    app.stage.interactive_characters.erase(VISITOR)
    app.stage.regenerated.disconnect(_place_character)
    app.tick.disconnect(_tick)
    character.hide()


func open_dashboard() -> void:
    if OS.has_feature("web"): return
    var now := Time.get_ticks_msec()
    if now - _last_launch < 1200: return
    _last_launch = now
    var address := U.Config.text("plugins.hermes", "dashboard_url", "").strip_edges()
    if not address.is_empty():
        if not _dashboard_address(address):
            app.toast("Set a Hermes HTTPS or loopback dashboard address in game.local.toml.", "agent")
        elif app.feeds.nested and app.monitors.workspace:
            var workspace = app.monitors.workspace
            workspace.open_web(workspace.launch_owner(), PackedStringArray([address]), false)
        elif OS.shell_open(address) != OK:
            app.toast("Couldn't open the Hermes dashboard.", "agent")
        return
    var command := dashboard_command()
    if command.is_empty():
        app.toast("Install Hermes Agent on this computer to open its dashboard.", "agent")
    elif OS.create_process(command[0], command.slice(1), false) <= 0:
        app.toast("Couldn't start the Hermes dashboard.", "agent")


func dashboard_command() -> PackedStringArray:
    var windows := OS.get_name() == "Windows"
    var executable := OS.get_environment("PUFFIN_HERMES_EXECUTABLE")
    if not executable.is_absolute_path() or not FileAccess.file_exists(executable) or (windows and executable.get_extension().to_lower() != "exe"):
        executable = _find_executable("hermes.exe" if windows else "hermes")
    if executable.is_empty(): return PackedStringArray()
    var interface := U.Config.text("plugins.hermes", "interface", "webapp", ["webapp", "dashboard"])
    if OS.has_environment("WSL_DISTRO_NAME"):
        # Hermes can print its one-use sign-in link on WSL. Keep the official
        # launcher output in a native terminal so the player can follow it.
        var terminal := _find_executable("xfce4-terminal")
        if terminal: return PackedStringArray([terminal, "--title=Hermes Agent", "--hold", "--execute", executable, interface])
    return PackedStringArray([executable, interface])


static func events_directory() -> String:
    if OS.has_feature("web"): return ""
    var home := OS.get_environment("HERMES_HOME")
    if home.is_empty():
        home = OS.get_environment("LOCALAPPDATA").path_join("hermes") if OS.get_name() == "Windows" else OS.get_environment("HOME").path_join(".hermes")
    return home.path_join("plugin-data/puffin-bay/events") if home.is_absolute_path() else ""


func _place_character() -> void:
    character.visible = app.db.area == "bay"
    if not character.visible: return
    var stage = app.stage
    var at: Vector2 = stage.free_spot(app.db.area, LANDING)
    character.position = Vector3(at.x, stage.altitude(at), at.y)
    character.rotation.y = -.42


func _motion() -> void:
    _motion_reduced = U.reduced_motion
    character.set_reduced_motion(_motion_reduced)
    character.gesture_speed = U.Config.number("world.animation", "character_gesture_speed", 1., .25, 3.)


func _tick(_delta: float) -> void:
    if U.reduced_motion != _motion_reduced: _motion()


static func _find_executable(name: String) -> String:
    var windows := OS.get_name() == "Windows"
    var paths := OS.get_environment("PATH").split(";" if windows else ":", false)
    if windows: paths.append(OS.get_environment("LOCALAPPDATA").path_join("hermes/bin"))
    else: paths.append(OS.get_environment("HOME").path_join(".local/bin"))
    for directory: String in paths:
        var folder := directory.strip_edges().trim_prefix('"').trim_suffix('"')
        if not folder.is_absolute_path(): continue
        var candidate := folder.path_join(name)
        if FileAccess.file_exists(candidate): return candidate
    return ""


static func _dashboard_address(address: String) -> bool:
    if address.contains("\n") or address.contains("\r") or address.contains(" "): return false
    var authority := address.get_slice("://", 1).get_slice("/", 0)
    var host := authority.get_slice(":", 0)
    var loopback := host in ["127.0.0.1", "localhost"] or authority == "[::1]" or authority.begins_with("[::1]:")
    return not authority.is_empty() and not authority.contains("@") and (address.begins_with("https://") or
        (address.begins_with("http://") and loopback))
