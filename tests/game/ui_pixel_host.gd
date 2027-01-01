extends RefCounted
## Use sample radios and read the other Wayland panels without recording host names.

const AppCatalogSample := preload("res://desktop/app_catalog_sample.gd")
const ConnectionsSample := preload("res://ui/settings/connections_sample.gd")
const TailnetPreview := preload("res://qa/fixtures/tailscale_preview_service.gd")
const SystemSample := preload("res://qa/ui_pixel_system_fixture.gd")
const READS := {
    "controls": ["status", "summary"],
    "clock": ["status", "zones"], "accounts": ["status"], "tray": ["status"],
}

var allow_terminal := false
var _game: Node
var _generation := 0
var _answers := {}
var _system: SystemSample
var _connections := ConnectionsSample.new()
var _tailnet: TailnetPreview
var _display_request: Callable


func sample_displays(app: Node, count: int, background := "") -> void:
    if not count:
        app.displays.request = _display_request
        return
    var sample := {
        "game": "eDP-1", "companion_workspaces": true, "backgrounds": {},
        "outputs": [{"name": "eDP-1", "rect": {"x": 0, "y": 0, "width": 1920, "height": 1080},
            "current_mode": {"width": 1920, "height": 1080, "refresh": 144000}}]}
    if count == 2:
        sample.outputs.push_front({"name": "DP-1", "rect": {"x": 1920, "y": 0, "width": 2560, "height": 1440},
            "current_mode": {"width": 2560, "height": 1440, "refresh": 60000}})
    if background: sample.backgrounds["eDP-1"] = {"mode": background, "color": "#000000"}
    app.displays.request = func(_job: String, args: Dictionary, reply: Callable) -> void:
        if args.action == "move": sample.game = args.output
        if args.action == "set_background": sample.backgrounds[args.output] = args.background
        if args.action == "arrange":
            for output: Dictionary in sample.outputs:
                output.rect.x = args.positions[output.name][0]
                output.rect.y = args.positions[output.name][1]
        reply.call_deferred(sample.duplicate(true))


func prepare_apps(app: Node) -> void:
    if app.qa_path: _prepare_catalog(app.feeds)


func prepare_sandbox(scene: Node) -> void:
    if not scene.qa_path: return
    _prepare_catalog(scene.desktop.host.feeds)
    var sample := SystemSample.new()
    scene.hud.clock_source = func() -> Dictionary: return sample.local_datetime()
    scene.hud.refresh_clock()
    if OS.get_environment("NOOKEN_UI_PIXELS_SYSTEM_SAMPLE") == "1":
        scene.tray.connect_controls(func(job: String, args: Dictionary, reply: Callable) -> void:
            var network: bool = job == "wifi" and args.get("action") == "connectivity"
            reply.call_deferred({"connectivity": "full"} if network else sample.respond(job, args)))


func _prepare_catalog(feeds: Node) -> void:
    if not feeds or not feeds.nested: return
    match OS.get_environment("NOOKEN_UI_PIXELS_APP_CATALOG"):
        "1":
            feeds.desktop_command_override = _sample_command
        "catalog":
            feeds.desktop_command_override = func(action: String, slot: int, argument: String) -> Variant:
                if action in ["catalog", "catalog_poll"]: return AppCatalogSample.respond(action, slot, argument)
                return null  # Keep real client windows available to native-only cases.


func _sample_command(action: String, slot: int, argument: String) -> Variant:
    # The Web window fixture has a real Wayland terminal as its native counterpart.
    if allow_terminal and action == "launch":
        var request: Variant = JSON.parse_string(argument)
        if request is Dictionary and request.get("kind") == "terminal": return null
    return AppCatalogSample.respond(action, slot, argument)


func setup(app: Node) -> void:
    if not app.qa_path: return
    app.modules.options.plugin_settings.sample_catalog = preload("res://qa/fixtures/plugin_catalog.gd").get_page
    _display_request = app.displays.request
    app.modules.options.connections.request = _connections.request
    # Injected UI input cannot claim a selection from a physical Wayland seat.
    if OS.get_environment("NOOKEN_UI_PIXELS_SYSTEM_SAMPLE") == "1":
        _system = SystemSample.new()
        app.plugins.set_qa_metrics_source(_system)
    # Even a native audit clicks Disconnect. Never send fixture actions to a real client.
    _tailnet = TailnetPreview.new()
    _tailnet.setup(app.plugins)
    if DisplayServer.get_name() != "Wayland" or not app.feeds.nested: return
    _game = app
    _game.modules.options.system.transport = _read
    if _system:
        _game.ui.clock_source = _system.local_datetime
        _game.ui._clock()


func reset() -> void:
    _generation += 1
    _answers.clear()
    _connections.reset()
    if _system: _system.reset()
    if _tailnet: _tailnet.reset()


func wait_for(tree: SceneTree, keys: Array) -> String:
    if keys.is_empty(): return ""
    if not is_instance_valid(_game): return "Native Wayland host controls are unavailable."
    for key: Variant in keys:
        var parts := String(key).split("/")
        if parts.size() != 2 or parts[1] not in READS.get(parts[0], []):
            return "Unsupported host read %s." % key
    var deadline := Time.get_ticks_msec() + 12000
    while keys.any(func(key: String) -> bool: return not _answers.has(key)):
        if Time.get_ticks_msec() >= deadline:
            return "Host reads timed out: %s." % ", ".join(keys.filter(func(key: String) -> bool: return not _answers.has(key)))
        await tree.create_timer(.05).timeout
    for key: String in keys:
        if not _answers[key]: return "Host read %s returned an error." % key
    return ""


func _read(job: String, args: Dictionary, reply: Callable) -> void:
    var action: String = args.get("action", "")
    if _system and SystemSample.READS.has(job):
        _deliver.call_deferred(_system.respond(job, args), job, action, reply, _generation)
        return
    if action not in READS.get(job, []):
        reply.call_deferred({"error": "Host changes are disabled during UI capture."})
        return
    _game.service.request(job, args, _reply.bind(job, action, reply, _generation))


func _reply(data: Dictionary, job: String, action: String, reply: Callable, generation: int) -> void:
    match job:
        "accounts":
            for index in data.get("users", []).size():
                var user: Dictionary = data.users[index]
                var current: bool = user.get("current", false)
                user.username = "local-user" if current else "user-%02d" % (index + 1)
                user.full_name = "Local account" if current else "Local account %02d" % (index + 1)
        "controls":
            _name_devices(data.get("outputs", []), "Audio output")
            _name_devices(data.get("inputs", []), "Audio input")
        "tray":
            for index in data.get("items", []).size():
                data.items[index].title = "Tray item %02d" % (index + 1)
    _deliver(data, job, action, reply, generation)


func _deliver(data: Dictionary, job: String, action: String, reply: Callable, generation: int) -> void:
    if generation == _generation and action in READS.get(job, []):
        _answers[job + "/" + action] = not data.has("error")
    if reply.is_valid(): reply.call(data)


func _name_devices(devices: Array, label: String) -> void:
    for index in devices.size():
        devices[index].name = "%s %02d" % [label, index + 1]
