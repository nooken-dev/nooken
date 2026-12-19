extends Node
## Records transitions for the log and MCP. Only game-defined labels and
## locations are rendered. Avoid window titles, file names and chat contents.

const Activity = preload("res://core/worker_activity.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const Logs = preload("res://debug_console/logs.gd")

var app
var db
var _logs: Logs
var _last := {}
var _items := {}
var _windows := {}
var _workers := {}


func setup(controller, logs: Logs) -> void:
    app = controller
    db = app.db
    _logs = logs
    for item in db.objects.values(): _items[item.id] = item.kind
    db.changed.connect(_edit)
    db.corner_changed.connect(_corner)
    app.item_used.connect(_use)
    app.service.agent_changed.connect(_agents)
    app.applied_settings.connect(_settings)
    var path = app.stage.footpath
    path.route_started.connect(_route)
    path.route_ended.connect(_stop)
    path.blocked.connect(_blocked)
    _logs.event("Island loaded  ·  Save revision %d" % db.revision)
    _settings()
    _agents("")


func _corner(_old: String, _new: String) -> void:
    _logs.event("Work corner switched")


func _use(kind: String) -> void:
    _logs.event("Use  ·  " + kind.capitalize())


func _point(at: Vector2) -> String:
    return "(%.1f, %.1f)" % [at.x, at.y]


func _route(at: Vector2) -> void:
    _logs.event("Route started  ·  %s → %s" % [_point(db.player), _point(at)])


func _stop(arrived: bool) -> void:
    _logs.event(("Arrived" if arrived else "Route cancelled") + "  ·  " + _point(db.player))


func _blocked(reason: String) -> void:
    _logs.event("Route blocked  ·  " + reason)


func _edit(ids: Array, tiles: Array) -> void:
    var changes := {}
    for id in ids:
        var item: Dictionary = db.objects.get(id, {})
        var label := "Area"
        if item:
            var action := "Updated" if _items.has(id) else "Added"
            _items[id] = item.kind
            label = action + " " + item.kind.capitalize()
            if ids.size() == 1:
                if item.holder in ["bag", db.LOCKER]: label += " → " + db.title(item.holder)
                elif not item.holder and not item.on: label += " " + _point(Vector2(item.x, item.z))
        elif _items.has(id):
            label = "Removed " + str(_items[id]).capitalize()
            _items.erase(id)
        changes[label] = changes.get(label, 0) + 1
    var summary := PackedStringArray()
    for label in changes:
        if summary.size() == 3:
            summary.append("+%d more groups" % (changes.size() - 3))
            break
        summary.append(label + (" ×%d" % changes[label] if changes[label] > 1 else ""))
    if tiles: summary.append("%d tiles" % tiles.size())
    if not summary: summary.append("Inventory changed")
    _logs.event("Save revision %d  ·  %s" % [db.revision, ", ".join(summary)])


func _state(key: String, value: String) -> void:
    if _last.get(key) == value: return
    _last[key] = value
    _logs.event(key + "  ·  " + value)


func _settings() -> void:
    var settings: Dictionary = db.settings
    _state("Settings", "%s, %s, quality %d" % [settings.get("weather", "Clear"),
        settings.get("lighting", "Day"), settings.get("quality", 2)])


func _agents(_project: String) -> void:
    var jobs = app.service
    _state("Agents", "%d active, %d waiting, %d new" % [
        jobs.turns.size(), jobs.question_count(), jobs.update_count()])


func _diff(previous: Dictionary, current: Dictionary, end: String) -> void:
    for key in previous:
        if not current.has(key): _logs.event(previous[key][0] + "  ·  " + end)
    for key in current:
        if previous.get(key) != current[key]: _logs.event("  ·  ".join(current[key]))


func _apps() -> void:
    var windows := {}
    for slot in app.feeds.clients:
        var info: Dictionary = app.feeds.clients[slot]
        var state: String = info.get("state", "")
        if state == "closed": continue
        var kind: String = info.get("kind", "")
        var label := Apps.name_of(info).left(80).strip_escapes() if kind in Apps.TERMS or Apps.desktop_id(kind) else "App"
        var status := "Open" if state == "live" else state.capitalize()
        if info.get("minimized", false): status = "Minimized"
        elif slot == app.feeds.active: status = "Focused"
        if int(info.get("frames", 0)) > 0:
            status += "  ·  %d × %d" % [info.width, info.height]
        windows[info.get("token", slot)] = ["%s #%d" % [label, slot + 1], status]
    _diff(_windows, windows, "Closed")
    _windows = windows


func _crew() -> void:
    if not app.modules.has("crew"): return
    var workers := {}
    for work in app.modules.crew.workers.values():
        if not work.name or work.dismissed: continue
        var label := ("Helper" if work.is_helper() else "Agent") + " " + str(work.name).capitalize()
        var status := Activity.label(work.live) if work.live else "Ready"
        if work.confirmation: status = "Awaiting approval"
        workers[work.name] = [label, status]
    _diff(_workers, workers, "Left")
    _workers = workers


func sample() -> void:
    _state("Location", db.title(db.area))
    var motion := "Walking" if app.stage.velocity.length_squared() > .01 else "Standing"
    if app.stage.sit: motion = "Seated"
    if _last.get("motion") != motion:
        _last.motion = motion
        _logs.event(motion + "  ·  " + _point(db.player))
    _state("Player", db.objects[db.hand].kind.capitalize() if db.hand else "Hands free")
    _state("Desktop", "Focus" if app.work_focus.active else "VR" if app.stage.player.visor_equipped else "Island")
    _apps()
    _crew()
