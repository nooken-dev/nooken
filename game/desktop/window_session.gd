extends RefCounted
## Session policy runs in Rust. The scene owns the application registry, host calls and database.
const Apps = preload("res://desktop/linux_apps.gd")

var space
var _session = ClassDB.instantiate(&"LandsideWindowSession")


func resolve_launch(kind: String, owner: String, requested: int, extra: bool, args: Dictionary) -> Dictionary:
    return _session.resolve_launch(kind, requested, extra, args, space.windows_at(owner),
        space.sessions.recent(space.sessions.app_owner(kind, owner)))


func saved_app(owner: String, kind: String, instance: int) -> bool:
    return _session.saved_app(space.sessions.records, owner, kind, instance)


func capture(write := true) -> void:
    var windows: Array = space.all_windows()
    # The bridge also returns an empty list when the host could not be queried.
    if space.feeds.get("last_problem"): return
    var slots := {}
    for id: int in space.feeds.clients:
        slots[space.feeds.info(id).get("token", "")] = id
    var observations: Array[Dictionary] = []
    for info: Dictionary in windows:
        var owner: String = info.get("computer", "")
        var id: int = slots.get(info.token, -1)
        observations.append({
            "window": info,
            "scoped": space.sessions.scoped(owner),
            "installed": Apps.available(info.get("kind", "")),
            "workspace": space.pages.number(id),
            "focused": id >= 0 and id == space._front.get(owner, -1),
        })
    var changes: Dictionary = _session.capture(observations, space.sessions.records)
    for owner: String in changes:
        space.sessions.records[owner].open_windows = changes[owner]
    if write and changes: space.desk.app.db.remember(true)


func resume(owner: String) -> void:
    if not space.select_computer(owner): return
    capture()
    var plan = _session.resume(space.sessions.records, owner)
    var pending: Dictionary = plan.next_launch()
    while pending:
        if Apps.available(pending.kind) and space.launch(pending.kind, owner, false, -1, pending):
            plan.launched()
        pending = plan.next_launch()
    var first: String = plan.focus_target(space.windows_at(owner))
    if first.is_empty() or not space.attach(first): space.switch_to(owner)


func _close_status(ticket: int, accepted: bool) -> Dictionary:
    var windows: Array = space.all_windows() if accepted else []
    var reliable: bool = not space.feeds.get("last_problem")
    return _session.poll_close(ticket, Time.get_ticks_msec(), accepted, reliable, windows)


func park(owners: Array) -> bool:
    # A save-and-close must persist the full list before any client can disappear.
    capture(false)
    if space.feeds.get("last_problem") or not space.desk.app.db.remember(): return false
    var ticket: int = _session.begin_close(owners, Time.get_ticks_msec())
    if not ticket: return false
    var asked: Dictionary = space.feeds.close_computers(owners)
    var status := _close_status(ticket, not asked.has("error"))
    while status.has("wait"):
        await space.get_tree().create_timer(status.wait).timeout
        status = _close_status(ticket, true)
    return status.stopped
