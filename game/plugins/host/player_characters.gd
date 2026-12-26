extends RefCounted
## Stable character IDs belong to the island profile. Only enabled packages
## can supply the currently drawn model.

const Assets := preload("res://plugins/host/assets.gd")
const Visual := preload("res://world/people/playable_model.gd")
const PREFERENCE := "player_character"

var current := ""
var _app
var _active_key := ""
var _cached_key := ""
var _cached_model: PackedScene


func setup(app) -> void:
    _app = app
    _app.plugins.changed.connect(sync)
    sync()


func available() -> Array[Dictionary]:
    var entries: Array[Dictionary] = []
    for package: Dictionary in _app.plugins.content_plugins():
        for item: Dictionary in package.playable_characters:
            entries.append({"id": package.id + ":" + item.id, "name": item.name,
                "plugin": package.id, "package": package.name, "asset": item.asset})
    entries.sort_custom(func(a: Dictionary, b: Dictionary):
        var order: int = a.name.naturalnocasecmp_to(b.name)
        return a.id < b.id if order == 0 else order < 0)
    return entries


func resolve(id: String) -> Dictionary:
    if id.is_empty():
        return {"id": "", "name": "Kitt", "model": null}
    for entry: Dictionary in available():
        if entry.id != id: continue
        var key: String = id + ":" + _app.plugins.installed_package_digest(entry.plugin)
        if _active_key == key:
            return {"id": id, "name": entry.name, "model": _app.stage.player.playable_scene, "key": key}
        if _cached_key != key:
            var decoded := Assets.model(_app.plugins.asset_bytes(entry.plugin, entry.asset), Assets.ANIMATED)
            if decoded.has("error"): return decoded
            _cached_model = Visual.pack(decoded.scene, decoded.bounds)
            _cached_key = key
        if not _cached_model:
            return {"error": L10n.text("Couldn’t prepare this playable character.")}
        return {"id": id, "name": entry.name, "model": _cached_model, "key": key}
    return {"error": L10n.text("Enable this character’s plugin to play as them.")}


func sync() -> void:
    var saved: Variant = _app.db.settings.get(PREFERENCE, "")
    var choice := resolve(saved if saved is String else "")
    if choice.has("error"): choice = resolve("")
    current = choice.id
    # Only Kitt's body can wear the model, so another character leaves it to be read again.
    _active_key = choice.get("key", "") if _app.stage.player.kind == "player" else ""
    _app.stage.player.set_playable_model(choice.model)


## Kitt's body is new after walking as someone else. Put the chosen model back on it.
func body_changed() -> void:
    if not _app: return
    _active_key = ""
    sync()


func forget(plugin: String) -> void:
    if _cached_key.begins_with(plugin + ":"):
        _cached_key = ""
        _cached_model = null
