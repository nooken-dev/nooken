extends Node
## The island visitor reflects the selected Hermes profile's events and opens its official dashboard.
const U := preload("res://ui/paint.gd")
const Props := preload("res://world/props.gd")
const Observer := preload("res://plugins/external/hermes/observer.gd")
const Character := preload("res://plugins/external/hermes/character/hermes.tscn")
const Service := preload("res://plugins/external/hermes/service.gd")
const Follow := preload("res://plugins/external/hermes/follow.gd")
const Helpers := preload("res://plugins/external/hermes/helpers.gd")
const ID := "puffin.hermes"
const VISITOR := "@hermes"
const LANDING := Vector2(1.86, 4.2)

var app
var observer := Observer.new()
var service := Service.new()
var character: Node3D
var helpers := Helpers.new()
var _visitors := Node3D.new()
var _follow := Follow.new()
var _area := ""
var _asked := false
var _motion_reduced := false
var _last_launch := -2000


func activate(controller, manager) -> void:
    app = controller
    _visitors.name = "HermesVisitors"
    app.stage.add_child(_visitors)
    manager.own(ID, _visitors)
    character = Character.instantiate()
    character.name = "HermesVisitor"
    Props.shade(character, .85, .65)
    _visitors.add_child(character)
    app.stage.interactive_characters[VISITOR] = {"actor": character,
        "bounds": Helpers.BOUNDS,
        "label": "Open Hermes dashboard", "open": open_dashboard}
    add_child(service)
    service.setup_changed.connect(func(_needed: bool): _activity(observer.activity))
    service.notice.connect(func(message: String): app.toast(message, "agent"))
    service.browser_ready.connect(_open_hosted)
    add_child(observer)
    observer.changed.connect(_activity)
    observer.children_changed.connect(_sync_children)
    observer.notice.connect(func(message: String): app.toast(message, "agent"))
    app.stage.regenerated.connect(_place_character)
    app.tick.connect(_tick)
    U.Config.watch(self, ["world.animation", "preferences.display", "profile"], _motion)
    U.Config.watch(self, ["plugins.hermes"], _configure_service)
    _place_character()
    _motion()
    observer.start(events_directory())
    _configure_service()


func deactivate() -> void:
    observer.stop()
    service.stop()
    helpers.clear(app)
    app.modules.crew.cancel_visitor_path(VISITOR)
    app.stage.interactive_characters.erase(VISITOR)
    app.stage.regenerated.disconnect(_place_character)
    app.tick.disconnect(_tick)
    character.hide()


func open_dashboard() -> void:
    var now := Time.get_ticks_msec()
    if now - _last_launch < 1200: return
    _last_launch = now
    if not _hosted():
        app.toast("The Hermes dashboard opens in Puffin Bay's hosted browser. Use the Linux or WSL desktop player.", "agent")
        return
    var address := _address()
    if address.is_empty():
        if OS.get_name() == "Linux": service.open()
        else: app.toast("Use the Linux or WSL desktop player to start the local Hermes service.", "agent")
    elif _dashboard_address(address): _open_hosted(address)
    else: app.toast("Set a Hermes HTTPS or loopback dashboard address in game.local.toml.", "agent")


func _configure_service() -> void:
    if OS.get_name() == "Linux" and _hosted() and _address().is_empty(): service.start()
    else: service.stop()


func _hosted() -> bool:
    return DisplayServer.get_name() != "headless" and app.feeds.nested and is_instance_valid(app.monitors.workspace)


func _open_hosted(address: String, page := "") -> void:
    if not _hosted(): return
    var workspace = app.monitors.workspace
    var owner: String = workspace.launch_owner()
    var opened: bool = workspace.launch(workspace.browser(owner), owner, false, -1, {"target": page}) if page \
        else workspace.open_web(owner, PackedStringArray([address]), false)
    if opened: observer.acknowledge_replies()


static func _address() -> String:
    return U.Config.text("plugins.hermes", "dashboard_url", "").strip_edges()


static func events_directory() -> String:
    if OS.has_feature("web"): return ""
    var home := OS.get_environment("HERMES_HOME")
    if home.is_empty():
        home = OS.get_environment("LOCALAPPDATA").path_join("hermes") if OS.get_name() == "Windows" else OS.get_environment("HOME").path_join(".hermes")
    return home.path_join("plugin-data/puffin-bay/events") if home.is_absolute_path() else ""


func _place_character() -> void:
    var stage = app.stage
    var was_visible := character.visible and not _area.is_empty()
    var arrived: bool = _area != app.db.area
    _area = app.db.area
    character.visible = _visible_here()
    _follow.reset()
    if character.visible:
        var at := Vector2(character.position.x, character.position.z)
        if arrived or not was_visible:
            at = LANDING if _area == "bay" else app.db.player + Vector2(1.6, .5)
            character.rotation.y = -.42
        at = stage.free_spot(_area, at)
        character.position = Vector3(at.x, stage.altitude(at), at.y)
    if app.modules.has("crew"):
        app.modules.crew.cancel_visitor_path(VISITOR)
        helpers.place(app, character, arrived)


func _visible_here() -> bool:
    return app.db.area == "bay" or service.needs_setup or observer.activity != "idle"


func _activity(state: String) -> void:
    var visitor: Dictionary = app.stage.interactive_characters[VISITOR]
    var attention := service.needs_setup or state == "attention"
    var label := "Open Hermes dashboard"
    if service.needs_setup: label = "Set up Hermes"
    elif attention: label = "Respond to Hermes"
    if visitor.label != label: _asked = false
    if visitor.get("seeking", false) and not attention:
        _follow.reset()
        if app.modules.has("crew"): app.modules.crew.cancel_visitor_path(VISITOR)
    visitor.label = label
    visitor.seeking = attention
    if character.visible != _visible_here(): _place_character()
    character.set_activity("attention" if attention else state)


func _sync_children() -> void:
    helpers.sync(app, _visitors, character, observer.children, open_dashboard)
    helpers.motion(_motion_reduced, character.gesture_speed)


func _motion() -> void:
    _motion_reduced = U.reduced_motion
    character.set_reduced_motion(_motion_reduced)
    character.gesture_speed = U.Config.number("world.animation", "character_gesture_speed", 1., .25, 3.)
    helpers.motion(_motion_reduced, character.gesture_speed)


func _tick(delta: float) -> void:
    if U.reduced_motion != _motion_reduced: _motion()
    var active: bool = app.mode.is_empty() and not app.busy and not app.stage.flight.active and not app.work_focus.active
    helpers.advance(app, character, delta, active, _motion_reduced)
    if not (service.needs_setup or observer.activity == "attention") or not character.visible \
            or not active or app.monitors.is_focused():
        character.set_walking(0.)
        return
    if _follow.advance(app, VISITOR, character, delta) and not _asked:
        _asked = true
        if not service.opening:
            var prompt := "Hermes needs your help getting set up." if service.needs_setup else "Hermes is waiting for your reply."
            app.toast(prompt + " Click her or press E.", "agent")


static func _dashboard_address(address: String) -> bool:
    if address.contains("\n") or address.contains("\r") or address.contains(" ") or address.contains("\\"): return false
    var authority := address.get_slice("://", 1).get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)
    var host := authority.get_slice(":", 0)
    var loopback := host in ["127.0.0.1", "localhost"] or authority == "[::1]" or authority.begins_with("[::1]:")
    return not authority.is_empty() and not authority.contains("@") and (address.begins_with("https://") or
        (address.begins_with("http://") and loopback))
