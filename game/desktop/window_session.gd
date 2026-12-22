extends RefCounted
## Keep a desk's window list independent of transient compositor tokens.
const Apps = preload("res://desktop/linux_apps.gd")
const CLOSE_WAIT_MS := 5000

var space
var _seen := {}
var _closing := {}

func _key(item: Dictionary) -> String:
    return JSON.stringify([item.kind,int(item.get("instance",0))])

func saved_app(owner: String, kind: String, instance: int) -> bool:
    return space.sessions.saved_windows(owner).any(func(item):
        return item.kind == kind and int(item.instance) == instance)

func capture(write := true) -> void:
    var live := {}
    var front := {}
    for info: Dictionary in space.all_windows():
        var owner: String = info.get("computer", "")
        if not space.sessions.scoped(owner) or info.state != "live" or not Apps.valid(info): continue
        var id: int = space.slot_for(info.token)
        var item := {"kind":info.kind, "instance":int(info.instance),
            "workspace":space.pages.number(id), "minimized":info.get("suspended", false)}
        var windows: Dictionary = live.get_or_add(owner, {})
        var key := _key(item)
        if not windows.has(key) or not info.has("opener"): windows[key] = item
        if id >= 0 and id == space._front.get(owner, -1): front[owner] = key

    var changed := false
    var owners := _seen.duplicate()
    owners.merge(live)
    for owner: String in owners:
        if _closing.has(owner): continue
        var current: Dictionary = live.get(owner, {})
        var previous: Dictionary = _seen.get(owner, {})
        var saved: Array = space.sessions.saved_windows(owner)
        var pending := {}
        for item: Dictionary in saved:
            var key := _key(item)
            if not previous.has(key) or current.has(key): pending[key] = item
        pending.merge(current, true)
        var windows := pending.values()
        if front.has(owner) and pending.has(front[owner]):
            var focused: Dictionary = pending[front[owner]]
            windows.erase(focused)
            windows.push_front(focused)
        if saved != windows:
            space.sessions.records[owner].open_windows = windows
            changed = true
        if current: _seen[owner] = current
        else: _seen.erase(owner)
    if changed and write: space.desk.app.db.remember(true)

func resume(owner: String) -> void:
    if not space.select_computer(owner): return
    capture()
    var saved: Array = space.sessions.saved_windows(owner)
    var first := ""
    for item: Dictionary in saved:
        if not Apps.valid(item): continue
        var pending := item.duplicate()
        pending.background = true
        if not space.launch(item.kind,owner,false,-1,pending): continue
        if first: continue
        var key := _key(item)
        for info: Dictionary in space.windows_at(owner):
            if _key(info) == key:
                first = info.token
                break
    if not first or not space.attach(first): space.switch_to(owner)

func park(owners: Array) -> bool:
    capture()
    for owner: String in owners: _closing[owner] = true
    var asked: Dictionary = space.feeds.close_computers(owners)
    var until := Time.get_ticks_msec() + CLOSE_WAIT_MS
    while not asked.has("error") and Time.get_ticks_msec() < until:
        if owners.all(func(owner): return space.windows_at(owner).is_empty()): break
        await space.get_tree().create_timer(.08).timeout
    var stopped: bool = not asked.has("error") and owners.all(func(owner): return space.windows_at(owner).is_empty())
    for owner: String in owners:
        _closing.erase(owner)
        _seen.erase(owner)
    return stopped
