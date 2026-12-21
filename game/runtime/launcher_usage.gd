extends RefCounted
## The save contains only app IDs, a decayed count and the last use time.
const Apps = preload("res://desktop/linux_apps.gd")
const Config = preload("res://config/game_config.gd")
const GROUP := "launcher_usage"
const MAX_APPS := 256

var _db
var _entries := {}


func setup(db) -> void:
    _db = db
    var saved = db.settings.get(GROUP)
    if saved is Dictionary: _entries = saved


func use_app(kind: String) -> void:
    if Apps.available(kind):
        use("app:" + kind)


func use(id: String) -> void:
    if id.is_empty(): return
    var now := Time.get_unix_time_from_system()
    var previous := scores(now)
    _entries[id] = {"weight": float(previous.get(id, 0.)) + 1., "at": now}
    if _entries.size() > MAX_APPS:
        previous.erase(id)
        var keys := previous.keys()
        keys.sort_custom(func(a, b): return previous[a] > previous[b])
        var keep := keys.slice(0, MAX_APPS - 1)
        for key in _entries.keys():
            if key != id and key not in keep:
                _entries.erase(key)
    _db.settings[GROUP] = _entries
    _db.persist("settings", _db.settings, true)


func scores(now := -1.) -> Dictionary:
    if now < 0.: now = Time.get_unix_time_from_system()
    var half_life := Config.number("desktop.launcher", "usage_half_life_days", 14., 1., 90.) * 86400.
    var result := {}
    for id in _entries:
        var item = _entries[id]
        if item is not Dictionary: continue
        var weight := float(item.get("weight", 0.))
        var age := maxf(0., now - float(item.get("at", 0.)))
        var score := weight * pow(0.5, age / half_life)
        if is_finite(score) and score > 0.:
            result[id] = score
    return result
