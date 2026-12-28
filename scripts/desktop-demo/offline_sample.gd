extends RefCounted
## Transport for the desktop demo's bundled island snapshot.

const DATA := "res://offline_sample.dat"
const OBJECTS := "res://offline_objects.pack"
const Platform := preload("res://desktop/platform.gd")
const Navigation := preload("res://world/trial_navigation.gd")
const AppCatalogSample := preload("res://desktop/app_catalog_sample.gd")
const SystemSample := preload("res://offline_system_fixture.gd")
static var _snapshot: Dictionary

var _root: String
var _preferences: Dictionary
var _objects: Dictionary
var _events: Array[Dictionary]
var _next_job := 0
var _next_id := 0
var _system := SystemSample.new()
var _navigation: Navigation


static func enabled() -> bool:
    return Platform.trial()


static func sample() -> Dictionary:
    if _snapshot.is_empty():
        var reader := FileAccess.open(DATA, FileAccess.READ)
        if reader: _snapshot = reader.get_var()
    return _snapshot


func configure(folder: String) -> String:
    if not folder.begins_with("user://offline-preview"):
        return _unavailable("outside the isolated island profile")
    var seed := sample()
    if seed.is_empty(): return _unavailable("without the bundled native sample")
    _root = folder
    _preferences = seed.preferences.duplicate(true)
    _objects = seed.island.duplicate(true)
    _navigation = Navigation.new()
    _navigation.setup(_objects,seed.catalog)
    for entry: Dictionary in _preferences.projects.values():
        entry.path = folder.path_join(String(entry.path).get_file())
        DirAccess.make_dir_recursive_absolute(entry.path)
    DirAccess.make_dir_recursive_absolute(folder)
    var files := ZIPReader.new()
    if files.open(OBJECTS) != OK: return _unavailable("without the bundled starting objects")
    for path: String in files.get_files():
        if not path.begins_with("Objects/") or ".." in path.split("/"): continue
        var target := folder.path_join(path)
        DirAccess.make_dir_recursive_absolute(target.get_base_dir())
        var out := FileAccess.open(target, FileAccess.WRITE)
        if not out: return _unavailable("because the sample object folder could not be written")
        out.store_buffer(files.read_file(path))
        out.close()
    return JSON.stringify({"ready":true})


func catalog() -> String:
    return JSON.stringify(sample().catalog)


func setup_info() -> String:
    return JSON.stringify({"apps":{}, "studio":_root.path_join("Studio")})


func load_island() -> String:
    return JSON.stringify(_objects)


func prefs(group: String, contents: String) -> String:
    if contents:
        var parsed: Variant = JSON.parse_string(contents)
        if not parsed is Dictionary: return _unavailable("for an invalid settings document")
        _preferences[group] = parsed
    return JSON.stringify(_preferences.get(group, {}))


func uid() -> String:
    _next_id += 1
    return "offline-%06d" % _next_id


func start(job: String, arguments: String) -> String:
    var params: Variant = JSON.parse_string(arguments)
    if not params is Dictionary: return _unavailable("for an invalid job payload")
    var reply: Dictionary
    match job:
        "recover": reply = {"items":[]}
        "read", "info":
            reply = _file_job(job, params)
        "drawer":
            # Only the bundled, empty project and the island's own sample
            # objects participate. Never read a host path or accept transfers.
            var project: String = params.get("project", "")
            if not _preferences.projects.values().any(func(entry): return entry.path == project):
                return _unavailable("outside the bundled projects")
            match params.get("action", ""):
                "scan": reply = {"entries":[]}
                "filter":
                    var names := {}
                    for item: Dictionary in _objects.objects.values():
                        if item.get("asset", "") and item.get("filename", ""):
                            names[item.filename] = true
                    var eligible := []
                    var files: Array = params.get("files", [])
                    for i in files.size():
                        if names.has(files[i]): eligible.append(i)
                    reply = {"eligible":eligible}
                _: return _unavailable("for project transfers")
        "open_file": reply = {"error":"The desktop demo uses sample files. Open a file on your island to use its default app."}
        _:
            return _unavailable(job)
    _next_job += 1
    _events.append({"id":_next_job, "phase":"complete", "data":reply})
    return JSON.stringify({"id":_next_job})


func _file_job(job: String, params: Dictionary) -> Dictionary:
    var asset: String = params.get("asset", "")
    if not asset.is_valid_filename():
        return {"error":"Choose a valid sample file."}
    var base := _root.path_join("Objects").path_join(asset)
    var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("object.json")))
    if not meta is Dictionary: return {"error":"The file is outside the bundled sample."}
    var path := base.path_join("content").path_join(String(meta.name).get_file())
    if job == "info":
        meta.path = path
        meta.asset = asset
        return meta
    var file := FileAccess.open(path, FileAccess.READ)
    if not file or file.get_length() > 1024 * 1024:
        return {"error":"That sample cannot be opened as offline text."}
    var name := path.get_file()
    return {"text":file.get_as_text(), "bytes":file.get_length(), "name":name, "path":path, "asset":asset}


func poll() -> String:
    var payload := JSON.stringify(_events)
    _events.clear()
    return payload


func cancel(job: int) -> void:
    _events = _events.filter(func(item: Dictionary) -> bool: return item.id != job)


func change(patch: String, commit: bool) -> String:
    var resize: Variant = JSON.parse_string(patch)
    # GameState supplies the resize plan and the revision of its source snapshot.
    if not resize is Dictionary or resize.size() != 3 or not resize.has_all(["pocket_slots", "put", "revision"]):
        return _unavailable("for island construction and object transfers")
    if not resize.put is Array or not resize.put.is_empty():
        return _unavailable("for pocket changes that move items")
    if _objects.is_empty(): return _unavailable("without the bundled native sample")
    var revision: Variant = resize.revision
    if not (revision is int or revision is float) or revision != _objects.revision:
        return JSON.stringify({"error":"The island changed. Please retry."})
    var count: Variant = resize.pocket_slots
    if not (count is int or count is float) or not is_finite(count) or count != floorf(count) or count < 1 or count > 10:
        return JSON.stringify({"error":"Choose between 1 and 10 pocket slots."})
    for item: Dictionary in _objects.objects.values():
        if item.holder == "bag" and item.slot >= count:
            return _unavailable("for pocket changes that move items")
    if commit:
        _objects.pocket_slots = int(count)
        _objects.revision = int(_objects.revision) + 1
    return JSON.stringify({"revision":_objects.revision})


func can_stand(area: String, position: Vector2, radius: float) -> bool:
    return not _navigation or _navigation.can_stand(area,position,radius)


func walk(area: String, original: Vector2, delta: Vector2, radius: float) -> Vector2:
    return _navigation.walk(area,original,delta,radius) if _navigation else original


func in_reach(_area: String, from: Vector2, id: String, point: Vector2) -> bool:
    return _navigation and _navigation.in_reach(from,id,point)


func request_path(area: String, from: Vector2, to: Vector2, radius: float, coast: PackedVector2Array) -> void:
    if _navigation: _navigation.request_path(area,from,to,radius,coast)


func request_approach(area: String, from: Vector2, id: String, point: Vector2, radius: float, coast: PackedVector2Array) -> void:
    if _navigation: _navigation.request_approach(area,from,id,point,radius,coast)


func cancel_path() -> void:
    if _navigation: _navigation.cancel_path()


func poll_path() -> Variant:
    return _navigation.poll_path() if _navigation else PackedVector2Array()


func poll_worker_path(_id: String) -> Variant:
    return null


func worker_path(_id: String, _area: String, _from: Vector2, _to: Vector2, _radius: float, _coast: PackedVector2Array) -> void:
    pass


func system_vitals() -> String:
    return _system.system_vitals()


func stop_system_vitals() -> void:
    _system.stop_system_vitals()


func desktop_clipboard_generation() -> int:
    return 0


func desktop_command(_host: int, action: String, slot: int, argument: String) -> String:
    match action:
        "list": return JSON.stringify({"windows":[]})
        "info": return JSON.stringify({"monitors":[], "active":-1, "detached_agents":[]})
        "launch":
            return JSON.stringify({"error":Platform.trial_notice()})
        "catalog", "catalog_poll":
            return JSON.stringify(AppCatalogSample.respond(action, slot, argument))
        "metrics": return JSON.stringify({})
        "pump": return JSON.stringify({"count":0})
        "end_metrics", "shutdown": return JSON.stringify({})
    return _unavailable("host application " + action)


func media(action: String, _value: String) -> String:
    return JSON.stringify({}) if action == "shutdown" else _unavailable("native media " + action)


func web(_slot: int, action: String, _value: String, _size: Rect2i) -> String:
    if action in ["shutdown","provider","zooms"]: return JSON.stringify({"events":[]})
    return JSON.stringify({"error":Platform.trial_notice()})


func reader(_host: int, action: String, _value: String, _size: Rect2i) -> String:
    if action == "shutdown": return JSON.stringify({"events":[]})
    return JSON.stringify({"error":Platform.trial_notice()})


func print_photo(_name: String, _size: Vector2i, _pixels: PackedByteArray) -> String:
    return JSON.stringify({"error":"Saving a crop to Pockets requires the native player."})


func _unavailable(feature: String) -> String:
    return JSON.stringify({"error":"The offline sample is unavailable for %s." % feature})
