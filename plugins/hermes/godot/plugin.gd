extends Node
## The island visitor reflects the selected Hermes profile's events and opens its official dashboard.
const U := preload("res://ui/paint.gd")
const Observer := preload("res://plugins/external/hermes/observer.gd")
const Character := preload("res://plugins/external/hermes/character/hermes.gd")
const Service := preload("res://plugins/external/hermes/service.gd")
const VISITOR := "hermes"
const HELPER_PREFIX := "hermes-subagent-"
const LANDING := Vector2(1.86, 4.2)
const ACTIONS := {"thinking": "think", "working": "tool", "speaking": "reply"}
const FINISH_POSE_SECONDS := .65
const OFFSCREEN_FINISH_MS := 15000

var app
var observer := Observer.new()
var service := Service.new()
var _crew
var _hermes
var _helpers: Dictionary[String, Dictionary] = {}
var _last_launch := -2000


func activate(controller, _manager) -> void:
    app = controller
    add_child(service)
    service.setup_changed.connect(func(_needed: bool): _activity(observer.activity))
    service.notice.connect(func(message: String): app.toast(message, "agent"))
    service.browser_ready.connect(_open_hosted)
    add_child(observer)
    observer.changed.connect(_activity)
    observer.children_changed.connect(_sync_children)
    observer.notice.connect(func(message: String): app.toast(message, "agent"))
    if app.modules.has("crew"): _join_crew()
    else: app.started.connect(_join_crew, CONNECT_ONE_SHOT)
    U.Config.watch(self, ["plugins.hermes"], _configure_service)
    observer.start(events_directory())
    _configure_service()


func _join_crew() -> void:
    _crew = app.modules.crew
    _hermes = _crew.add_guest(VISITOR, Character.new(), "Hermes", "bay", LANDING, open_dashboard)
    app.tick.connect(_advance_helpers)
    _activity(observer.activity)
    _sync_children()


func deactivate() -> void:
    observer.stop()
    service.stop()
    if app.started.is_connected(_join_crew): app.started.disconnect(_join_crew)
    if app.tick.is_connected(_advance_helpers): app.tick.disconnect(_advance_helpers)
    if not is_instance_valid(_crew): return
    for visitor: String in _crew.by_visitor.keys():
        if visitor == VISITOR or visitor.begins_with(HELPER_PREFIX):
            _crew.remove_guest(visitor, true)
    _hermes = null
    _helpers.clear()


func open_dashboard() -> void:
    var now := Time.get_ticks_msec()
    if now - _last_launch < 1200: return
    _last_launch = now
    if not _hosted():
        app.toast(L10n.text("The Hermes dashboard opens in Puffin Bay's hosted browser. Use the Linux or WSL desktop player."), "agent")
        return
    var address := _address()
    if address.is_empty():
        if OS.get_name() == "Linux": service.open()
        else: app.toast(L10n.text("Use the Linux or WSL desktop player to start the local Hermes service."), "agent")
    elif _dashboard_address(address): _open_hosted(address)
    else: app.toast(L10n.text("Set a Hermes HTTPS or loopback dashboard address in game.local.toml."), "agent")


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


func _activity(state: String) -> void:
    if not _hermes: return
    var attention := service.needs_setup or state == "attention"
    _hermes.interaction_label = "Open Hermes dashboard"
    if service.needs_setup: _hermes.interaction_label = "Set up Hermes"
    elif attention: _hermes.interaction_label = "Respond to Hermes"
    _hermes.push("question" if attention else ACTIONS.get(state, "ready"))


func _sync_children() -> void:
    if not _hermes: return
    for id: String in observer.children:
        var child: Dictionary = observer.children[id]
        if not _helpers.has(id):
            var work = _crew.add_guest(HELPER_PREFIX + id, Character.new(), "Hermes", app.db.area, app.db.player, open_dashboard, true)
            work.interaction_label = "Open Hermes dashboard"
            _helpers[id] = {"work": work, "remaining": Observer.CHILD_VISIBLE_SECONDS, "finished": 0}
        if not child.done and not _helpers[id].finished:
            _helpers[id].work.push(ACTIONS.get(child.phase, "ready"))
    for id: String in _helpers:
        var visit := _helpers[id]
        if not visit.finished and observer.children.get(id, {"done": true}).done:
            visit.finished = Time.get_ticks_msec()
            visit.remaining = maxf(visit.remaining, FINISH_POSE_SECONDS)
            visit.work.push("ready")


func _advance_helpers(delta: float) -> void:
    if _helpers.is_empty(): return
    var world_visible: bool = not app.mode and not app.busy and not get_viewport().disable_3d \
        and not app.stage.flight.active and not app.work_focus.active
    for id: String in _helpers.keys():
        var visit := _helpers[id]
        var work = visit.work
        var guest: Dictionary = app.stage.visitors.get(work.name, {})
        if guest.is_empty():
            if not observer.children.has(id): _helpers.erase(id)
            continue
        if work.dismissed: continue
        # Give very fast children time to finish the spell and take a few
        # idle steps. Count the visible animation rather than gateway time.
        if world_visible and guest.actor.is_visible_in_tree() and not work.passage and work.area == app.db.area:
            visit.remaining = maxf(0., visit.remaining - minf(delta, .066))
        if not visit.finished: continue
        if visit.remaining <= FINISH_POSE_SECONDS and work.live != "done": work.push("done")
        if visit.remaining <= 0. or Time.get_ticks_msec() - visit.finished >= OFFSCREEN_FINISH_MS:
            _crew.remove_guest(work.name)


static func _dashboard_address(address: String) -> bool:
    if address.contains("\n") or address.contains("\r") or address.contains(" ") or address.contains("\\"): return false
    var authority := address.get_slice("://", 1).get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)
    var host := authority.get_slice(":", 0)
    var loopback := host in ["127.0.0.1", "localhost"] or authority == "[::1]" or authority.begins_with("[::1]:")
    return not authority.is_empty() and not authority.contains("@") and (address.begins_with("https://") or
        (address.begins_with("http://") and loopback))
