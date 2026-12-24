extends RefCounted
## Transport for the guide and the trial's bundled island snapshot.

const DATA := "res://offline_sample.dat"
const OBJECTS := "res://offline_objects.pack"
const Platform := preload("res://desktop/platform.gd")
const Navigation := preload("res://world/trial_navigation.gd")
const AppCatalogSample := preload("res://desktop/app_catalog_sample.gd")
const AssetSample := preload("res://ui/asset_capture_sample.gd")
const _MAX_TABLE_BYTES := 8 * 1024 * 1024
const SystemSample := preload("res://offline_system_fixture.gd")
const _VIEWER_ROUTES := {"model":"model", "print_toolpath":"toolpath"}
const _MAX_VIEWER_BYTES := 64 * 1024
const SHORTCUT_PROGRAMS := ["/sample/Apps/FieldNotes.AppImage", "/sample/Apps/ColorPicker", "/sample/Apps/MapEditor.AppImage"]
static var _snapshot: Dictionary
static var _options: Dictionary

var _root: String
var _preferences: Dictionary
var _objects: Dictionary
var _events: Array[Dictionary]
var _jobs: Dictionary
var _next_job := 0
var _next_id := 0
var _system := SystemSample.new()
var _host_reads: Array[String] = []
var _shortcuts := {}
var _shortcut_revision := 1
var _navigation: Navigation


static func enabled() -> bool:
    return Platform.trial() or OS.has_feature("web") or OS.get_environment("PUFFIN_OFFLINE_WEB_FIXTURE") == "1"


static func browser_options() -> Dictionary:
    if not OS.has_feature("web") or Platform.trial(): return {}
    if _options.is_empty():
        var options: Variant = JSON.parse_string(JavaScriptBridge.eval("""
            (() => {
                const query = new URLSearchParams(location.search);
                const hash = new URLSearchParams(location.hash.slice(1));
                const supplied = window.puffinPreview || {};
                const platform = supplied.platform || query.get("platform") || hash.get("platform");
                return JSON.stringify({
                    appearance: supplied.appearance || hash.get("appearance") || "",
                    route: supplied.route || hash.get("route") || "",
                    entry_args: supplied.entry_args && typeof supplied.entry_args === "object" &&
                        !Array.isArray(supplied.entry_args) ? supplied.entry_args : {},
                    sample_fps: supplied.sample_fps || 0,
                    platform: platform === "omarchy" ? "omarchy" : "portable",
                    capture: supplied.capture === true || (query.has("capture") && query.get("capture") !== "0")
                });
            })()
            """))
        _options = options if options is Dictionary else {"platform":"portable"}
    return _options


static func omarchy_enabled() -> bool:
    return browser_options().get("platform", "portable") == "omarchy"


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
    if Platform.trial():
        _navigation = Navigation.new()
        _navigation.setup(_objects,seed.catalog)
    # Meeting sources use a named shelf for the starter spreadsheet.
    if omarchy_enabled():
        var shelf := AssetSample.named_table_shelf(_objects.objects)
        if not shelf.is_empty():
            _objects.objects[shelf.id] = shelf
    for entry: Dictionary in _preferences.projects.values():
        entry.path = folder.path_join(String(entry.path).get_file())
        DirAccess.make_dir_recursive_absolute(entry.path)
    if OS.has_feature("web"):
        var appearance: String = browser_options().get("appearance", "")
        if appearance in ["light", "dark"]: _preferences.settings.app_theme = appearance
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
        "model", "print_toolpath": reply = _viewer_job(job, params)
        "open_file": reply = {"error":"The offline guide uses sample files. Open a file on your island to use its default app."}
        "controls", "clock", "accounts", "tray":
            if not omarchy_enabled(): return _unavailable(job)
            reply = _system.respond(job, params)
        _:
            return _unavailable(job)
    _next_job += 1
    _jobs[job] = int(_jobs.get(job, 0)) + 1
    var event := {"id":_next_job, "phase":"complete", "data":reply}
    var action: String = params.get("action", "")
    if not reply.has("error") and action in SystemSample.READS.get(job, []):
        event.host_read = job + "/" + action
    _events.append(event)
    return JSON.stringify({"id":_next_job})


func sample_viewer_item(viewer: String) -> Dictionary:
    return _viewer_sample(viewer).get("item", {}).duplicate()


func _viewer_sample(viewer: String) -> Dictionary:
    return sample().get("asset_viewers", {}).get(viewer, {})


func _viewer_job(job: String, params: Dictionary) -> Dictionary:
    var viewer: String = _VIEWER_ROUTES[job]
    var fixture := _viewer_sample(viewer)
    var asset: String = fixture.get("item", {}).get("asset", "")
    if params.size() != 1 or params.get("asset") != asset or asset.length() != 32 or not asset.is_valid_hex_number():
        return {"error":"This preview opens only the original bundled model and toolpath samples."}
    var model := viewer == "model"
    var folder := _root.path_join("Preview/Models" if model else "Preview/Prints")
    var suffix := ".positions" if model else ".lines"
    var report: Dictionary = fixture.report
    var data: PackedByteArray = fixture.geometry
    var expected := int(report.triangles) * (72 if report.normals else 36) if model else int(report.shown) * 24
    if data.size() != expected or DirAccess.make_dir_recursive_absolute(folder) != OK \
            or not _write_viewer_data(folder.path_join(asset + suffix), data):
        return {"error":"Could not open the bundled geometry."}
    if model and report.get("miniature", false) \
            and not _write_viewer_data(folder.path_join(asset + ".mini"), fixture.miniature):
        return {"error":"Could not open the bundled miniature."}
    return report.duplicate(true)


func _write_viewer_data(path: String, data: PackedByteArray) -> bool:
    if data.is_empty() or data.size() > _MAX_VIEWER_BYTES: return false
    var file := FileAccess.open(path, FileAccess.WRITE)
    if not file: return false
    var written := file.store_buffer(data)
    file.close()
    return written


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
    for event in _events:
        var key: String = event.get("host_read", "")
        if key and key not in _host_reads: _host_reads.append(key)
    var payload := JSON.stringify(_events)
    _events.clear()
    return payload


func cancel(job: int) -> void:
    _events = _events.filter(func(item: Dictionary) -> bool: return item.id != job)


func host_reads() -> Array[String]:
    return _host_reads.duplicate()


func reset_system_fixture() -> void:
    _system.reset()
    _host_reads.clear()
    for event in _events: event.erase("host_read")


func system_datetime() -> Dictionary:
    return _system.local_datetime()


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


func reset_pockets() -> Dictionary:
    var initial: Dictionary = sample().island
    if _objects.pocket_slots == initial.pocket_slots and _objects.revision == initial.revision:
        return {}
    _objects.pocket_slots = initial.pocket_slots
    _objects.revision = initial.revision
    return {"pocket_slots":initial.pocket_slots, "revision":initial.revision}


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


func shortcut_entries() -> Dictionary:
    return _shortcuts.duplicate()


func add_shortcut(file: String, program: String) -> bool:
    if not omarchy_enabled() or program not in SHORTCUT_PROGRAMS or _shortcuts.has(file): return false
    if not file.ends_with(".app") or file.begins_with(".") or file != file.strip_escapes() or not file.is_valid_filename(): return false
    _shortcuts[file] = program
    _shortcut_revision += 1
    return true


func remove_shortcut(file: String) -> bool:
    if not _shortcuts.erase(file): return false
    _shortcut_revision += 1
    return true


func reset_shortcuts() -> bool:
    if _shortcuts.is_empty(): return false
    _shortcuts.clear()
    _shortcut_revision += 1
    return true


func _shortcut_catalog() -> Array:
    var apps := []
    for file: String in _shortcuts:
        apps.append({"kind":"xdg-" + file.sha256_text().left(32), "name":file.trim_suffix(".app")})
    return apps


func system_vitals() -> String:
    return _system.system_vitals()


func stop_system_vitals() -> void:
    _system.stop_system_vitals()


func desktop_clipboard_generation() -> int:
    return 0


func desktop_command(_host: int, action: String, slot: int, argument: String) -> String:
    match action:
        "list": return JSON.stringify({"windows":[]})
        "info": return JSON.stringify({"monitors":[], "detached_agents":[]})
        "launch":
            if Platform.trial(): return JSON.stringify({"error":Platform.TRIAL_LINUX_NOTICE})
            return JSON.stringify(AppCatalogSample.respond(action, slot, argument, _shortcut_catalog(), _shortcut_revision))
        "catalog", "catalog_poll":
            return JSON.stringify(AppCatalogSample.respond(action, slot, argument, _shortcut_catalog(), _shortcut_revision))
        "metrics": return JSON.stringify({})
        "pump": return JSON.stringify({"count":0})
        "end_metrics", "shutdown": return JSON.stringify({})
    return _unavailable("host application " + action)


func media(action: String, _value: String) -> String:
    return JSON.stringify({}) if action == "shutdown" else _unavailable("native media " + action)


func web(_slot: int, action: String, _value: String, _size: Rect2i) -> String:
    if action in ["shutdown","provider","zooms"]: return JSON.stringify({"events":[]})
    if Platform.trial(): return JSON.stringify({"error":Platform.TRIAL_LINUX_NOTICE})
    return _unavailable("host browser " + action)


func reader(_host: int, action: String, _value: String, _size: Rect2i) -> String:
    if action == "shutdown": return JSON.stringify({"events":[]})
    if Platform.trial(): return JSON.stringify({"error":Platform.TRIAL_LINUX_NOTICE})
    return _unavailable("host reader " + action)


func print_photo(_name: String, _size: Vector2i, _pixels: PackedByteArray) -> String:
    return JSON.stringify({"error":"Saving a crop to Pockets requires the native player."})


func _unavailable(feature: String) -> String:
    return JSON.stringify({"error":"The offline sample is unavailable for %s." % feature})
