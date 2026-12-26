extends RefCounted
## Profile-local Builder collections. The save keeps each placed object's dimensions
## so replacing or removing the source artwork cannot change island collisions.
const Assets := preload("res://plugins/host/assets.gd")
const Package := preload("res://plugins/host/package.gd")
const Platform := preload("res://desktop/platform.gd")
const PREFIX := "shared."
const MANIFEST := "collection.json"
const MAX_MANIFEST := 32 * 1024
const MAX_COLLECTION_BYTES := 24 * 1024 * 1024
const MAX_COLLECTIONS := 32
const MAX_OBJECTS := 20
const MIN_EDGE := .02
const MAX_SIZE := Vector3(6., 4., 6.)
const VEHICLE_KINDS := ["car", "bike", "quad", "helicopter", "plane"]

var directory := ""
var entries: Dictionary[String, Dictionary] = {}
var collections: Dictionary[String, Dictionary] = {}
# Collections a plugin carries, by collection ID, with the plugin that owns each.
# They live while the plugin is on. A folder of the same ID waits underneath.
var _plugin_collections: Dictionary[String, String] = {}


func setup(profile: String) -> void:
    directory = profile.path_join("Shared Objects")
    if not OS.has_feature("web"):
        DirAccess.make_dir_recursive_absolute(Platform.host_path(directory))


static func slug(value: Variant) -> bool:
    return value is String and Package._matches(value, "^[a-z][a-z0-9_-]{0,19}$")


func refresh(force := "") -> Array[String]:
    var changed: Array[String] = []
    var root := DirAccess.open(Platform.host_path(directory))
    if not root: return changed
    var seen := {}
    for id: String in root.get_directories():
        if not slug(id) or root.is_link(id) or seen.size() >= MAX_COLLECTIONS or _plugin_collections.has(id): continue
        var folder := DirAccess.open(root.get_current_dir().path_join(id))
        if not folder: continue
        seen[id] = true
        var record: Dictionary = collections.get(id, {"name": id, "kinds": [], "error": "", "stamp": []})
        var parsed := _manifest(folder, id)
        if parsed.has("error"):
            record.error = parsed.error
        else:
            var files := _file_stamps(folder, parsed.items)
            var stamp := [parsed.text, files]
            if record.stamp != stamp or force == id:
                var loaded := _load_collection(folder, parsed.items, files)
                record.stamp = stamp
                record.import_error = loaded.get("error", "")
                record.error = record.import_error
                if not record.error:
                    changed.append_array(_activate(record, parsed.name, loaded, parsed.place))
            else:
                # A malformed manifest may have been replaced by the exact last
                # good copy while its files stayed in place.
                record.error = record.get("import_error", "")
        collections[id] = record
    for id: String in collections.keys():
        if seen.has(id) or _plugin_collections.has(id): continue
        for kind: String in collections[id].kinds:
            entries.erase(kind)
            changed.append(kind)
        collections.erase(id)
    return changed


## Load a collection from a plugin package. `place` is the place key it belongs to,
## and `bytes_for` returns a package file's bytes. Returns the changed kinds or an error.
func add_plugin_collection(plugin_id: String, collection: Dictionary, place: String, bytes_for: Callable) -> Dictionary:
    var id: String = collection.get("id", "")
    if _plugin_collections.get(id, plugin_id) != plugin_id:
        return {"error": L10n.text("Another plugin already provides the %s collection.") % id}
    var document := {"api": 1, "id": id, "name": collection.get("name"), "objects": collection.get("objects")}
    if place: document.place = place
    var parsed := _normalize(document, id, true)
    if parsed.has("error"): return parsed
    var bytes_by_file := {}
    for item: Dictionary in parsed.items.values():
        for name: String in [item.asset, item.icon]:
            if name and not bytes_by_file.has(name): bytes_by_file[name] = bytes_for.call(name)
    var loaded := _load_bytes(parsed.items, bytes_by_file)
    if loaded.has("error"): return loaded
    var record: Dictionary = collections.get(id, {"kinds": []})
    record.merge({"error": "", "import_error": "", "stamp": [], "plugin": plugin_id}, true)
    var changed := _activate(record, parsed.name, loaded, parsed.place)
    collections[id] = record
    _plugin_collections[id] = plugin_id
    return {"changed": changed}


## Take a plugin's collections away. A Shared Objects folder of the same ID comes back.
func remove_plugin_collections(plugin_id: String) -> Array[String]:
    var changed: Array[String] = []
    for id: String in _plugin_collections.keys():
        if _plugin_collections[id] != plugin_id: continue
        for kind: String in collections.get(id, {}).get("kinds", []):
            entries.erase(kind)
            changed.append(kind)
        collections.erase(id)
        _plugin_collections.erase(id)
    if changed: changed.append_array(refresh())
    return changed


func plugin_of(id: String) -> String:
    return _plugin_collections.get(id, "")


func publish(id: String, ticket: String) -> Dictionary:
    if _plugin_collections.has(id):
        return {"error": L10n.text("The %s collection comes with a plugin. Choose another collection ID.") % id}
    var root := DirAccess.open(Platform.host_path(directory))
    if not root or root.is_link(ticket) or root.is_link(id):
        return {"error": L10n.text("Couldn’t open the collection’s staging folder.")}
    var staged := DirAccess.open(root.get_current_dir().path_join(ticket))
    if not staged: return {"error": L10n.text("The model upload expired. Import it again.")}
    var incoming := _manifest(staged, id)
    if incoming.has("error"): return incoming
    var documents := _file_stamps(staged, incoming.items)
    for name: String in documents:
        if not name.begins_with(ticket.trim_prefix(".") + "-") or documents[name][0] <= 0:
            return {"error": L10n.text("The upload references a file outside its staged models.")}

    var target := root.get_current_dir().path_join(id)
    var new_folder := not root.dir_exists(id)
    if new_folder and (collections.size() >= MAX_COLLECTIONS or root.make_dir(id) != OK):
        return {"error": L10n.text("Couldn’t create the collection. A profile supports up to 32 collections.")}
    var folder := DirAccess.open(target)
    if not folder: return {"error": L10n.text("Couldn’t open the collection folder.")}
    var previous := {"items": {}}
    if not new_folder:
        previous = _manifest(folder, id)
        if previous.has("error"): return previous
    var combined: Dictionary = previous.items.merged(incoming.items, true)
    if combined.size() > MAX_OBJECTS:
        return {"error": L10n.text("This collection would have more than 20 objects.")}

    var moved: Array[String] = []
    var problem := ""
    for name: String in documents:
        if (folder.file_exists(name) or folder.is_link(name)
                or DirAccess.rename_absolute(staged.get_current_dir().path_join(name), target.path_join(name)) != OK):
            problem = L10n.text("Couldn’t store %s. Import the collection again.") % name
            break
        moved.append(name)

    var files := _file_stamps(folder, combined)
    var loaded := _load_collection(folder, combined, files) if problem.is_empty() else {}
    if problem.is_empty(): problem = loaded.get("error", "")
    var manifest := ""
    if problem.is_empty():
        var objects := []
        for key: String in combined:
            var item: Dictionary = combined[key].duplicate()
            for field: String in ["section", "place", "part"]: item.erase(field)
            item.id = key.get_slice(".", 2)
            objects.append(item)
        var document := {"api": 1, "id": id, "name": incoming.name, "objects": objects}
        if incoming.place: document.place = incoming.place
        manifest = JSON.stringify(document)
        problem = _publish_manifest(staged, folder, manifest, previous.get("text", ""))
    if problem:
        for name: String in moved: folder.remove(name)
        if new_folder: root.remove(id)
        return {"error": problem}

    var record: Dictionary = collections.get(id, {"kinds": []})
    record.stamp = [manifest, files]
    record.error = ""
    record.import_error = ""
    var changed := _activate(record, incoming.name, loaded, incoming.place)
    collections[id] = record
    for name: String in _file_stamps(folder, previous.items):
        if not files.has(name) and Package._matches(name, "^mcp-[a-z0-9_]{8}-[0-9]{1,2}\\.(glb|png)$"):
            folder.remove(name)
    return {"changed": changed, "collection": status(id)}


static func _publish_manifest(staged: DirAccess, folder: DirAccess, manifest: String, previous: String) -> String:
    var path := staged.get_current_dir().path_join(".publish")
    var file := FileAccess.open(path, FileAccess.WRITE)
    if not file: return L10n.text("Couldn’t write the collection manifest.")
    var written := file.store_string(manifest)
    file.close()
    if not written: return L10n.text("Couldn’t write the collection manifest.")
    if _read(folder, MANIFEST, MAX_MANIFEST).get_string_from_utf8() != previous:
        return L10n.text("The collection changed during import. Try again.")
    if DirAccess.rename_absolute(path, folder.get_current_dir().path_join(MANIFEST)) != OK:
        return L10n.text("Couldn’t publish the collection manifest.")
    return ""


func _activate(record: Dictionary, name: String, loaded: Dictionary, place := "") -> Array[String]:
    var changed: Array[String] = []
    changed.assign(record.kinds)
    for old_kind: String in record.kinds: entries.erase(old_kind)
    entries.merge(loaded, true)
    record.kinds = loaded.keys()
    record.name = name
    record.place = place
    changed.append_array(record.kinds)
    return changed


func status(id: String) -> Dictionary:
    var record: Dictionary = collections.get(id, {})
    var objects: Array[Dictionary] = []
    for kind: String in record.get("kinds", []):
        var spec: Dictionary = entries[kind].spec
        objects.append({"kind": kind, "name": spec.name, "size": spec.size, "type": spec.type})
    var place: String = record.get("place", "")
    var result := {"id": id, "name": record.get("name", id), "section": PREFIX + (place if place else id),
        "loaded": not objects.is_empty(), "objects": objects}
    var problem: String = record.get("error", L10n.text("Import models with nooken_import_collection first."))
    if problem: result.error = problem
    if place: result.place = place
    return result


func portrait(kind: String) -> Texture2D:
    return entries.get(kind, {}).get("icon")


func model(kind: String, size: Array) -> Node3D:
    var entry: Dictionary = entries.get(kind, {})
    if not entry: return null
    var scene: Node3D = entry.scene.instantiate()
    var bounds: AABB = entry.bounds
    var extent := bounds.size.max(Vector3.ONE * MIN_EDGE)
    var scale := Vector3(size[0], size[2], size[1]) / extent
    var factor := minf(scale.x, minf(scale.y, scale.z))
    var foot := bounds.get_center()
    foot.y = bounds.position.y
    var root := Node3D.new()
    scene.transform = Transform3D(Basis.from_scale(Vector3.ONE * factor), -foot * factor) * scene.transform
    root.add_child(scene)
    return root


static func _read(folder: DirAccess, name: String, limit: int) -> PackedByteArray:
    if folder.is_link(name): return PackedByteArray()
    var file := FileAccess.open(folder.get_current_dir().path_join(name), FileAccess.READ)
    if not file: return PackedByteArray()
    var size := file.get_length()
    return file.get_buffer(size) if size <= limit else PackedByteArray()


static func _filename(value: Variant, extension: String) -> bool:
    return value is String and value.ends_with(extension) and Package._matches(value, "^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$")


static func _manifest(folder: DirAccess, id: String) -> Dictionary:
    var bytes := _read(folder, MANIFEST, MAX_MANIFEST)
    if bytes.is_empty() or not Assets._limited_nesting(bytes):
        return {"error": L10n.text("Supply a readable collection.json of at most 32 KiB.")}
    var raw := bytes.get_string_from_utf8()
    var result := _normalize(JSON.parse_string(raw), id)
    if not result.has("error"): result.text = raw
    return result


## Check a collection document. A plugin's collection names files by their path in the package.
static func _normalize(data: Variant, id: String, in_package := false) -> Dictionary:
    if (not data is Dictionary or data.get("api") != 1 or data.get("id") != id
            or not Package._text(data.get("name"), 48)):
        return {"error": L10n.text("Use collection API 1, a display name, and an ID matching the folder.")}
    var items: Variant = data.get("objects")
    if not items is Array or items.is_empty() or items.size() > MAX_OBJECTS:
        return {"error": L10n.text("List 1 to 20 objects in the collection.")}
    # A collection tied to a plugin place shows in Builder only there. Every
    # collection of one place shares a single Builder tab, one section each.
    var place: Variant = data.get("place", "")
    if place != "" and not (place is String and place.length() <= 120
            and Package._matches(place, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+:[a-z][a-z0-9_-]{0,39}$")):
        return {"error": L10n.text("Give place as a plugin place ID, such as example.plugin:yard.")}
    var section: String = PREFIX + (place if place else id)
    var normalized := {}
    for item: Variant in items:
        var named := func(value: Variant, extension: String) -> bool:
            return Package._reference(value, extension, {}, false) if in_package else _filename(value, extension)
        if (not item is Dictionary or not slug(item.get("id")) or not Package._text(item.get("name"), 60)
                or not named.call(item.get("asset"), ".glb")):
            return {"error": L10n.text("Each object needs an ID, name, and a GLB filename in this folder.")}
        var kind: String = PREFIX + id + "." + item.id
        if normalized.has(kind): return {"error": L10n.text("Use unique object IDs within the collection.")}
        var type: Variant = item.get("type", "model")
        var icon: Variant = item.get("icon", "")
        if type not in ["model", "character", "vehicle"] or (icon != "" and not named.call(icon, ".png")):
            return {"error": L10n.text("Use type model, character or vehicle and an optional PNG filename.")}
        var acts_as: Variant = item.get("acts_as", "")
        if not acts_as is String or (acts_as and not Package._matches(acts_as, "^[a-z][a-z0-9_]{0,39}$")) or (acts_as and type != "model"):
            return {"error": L10n.text("Give acts_as as the ID of a Nooken piece, such as table, on a model.")}
        normalized[kind] = {"name": item.name, "asset": item.asset, "icon": icon,
            "type": type, "section": section}
        if acts_as: normalized[kind].acts_as = acts_as
        # A tabletop below the model's top (a centrepiece, a monitor): its height in metres.
        var top: Variant = item.get("top", null)
        if top != null:
            if not (top is float or top is int) or top < .05 or top > 4. or not acts_as:
                return {"error": L10n.text("Give top as the tabletop's height, 0.05 to 4 metres, on a piece with acts_as.")}
            normalized[kind].top = float(top)
        if place: normalized[kind].merge({"place": place, "part": data.name})
        if type == "vehicle" or item.has("vehicle"):
            var vehicle := _vehicle(item.get("vehicle")) if type == "vehicle" else {}
            if vehicle.is_empty():
                return {"error": L10n.text("A vehicle needs type vehicle and {\"kind\": car, bike, quad, helicopter or plane, \"speed\": 1-60 m/s, \"seats\": 1-8}.")}
            normalized[kind].vehicle = vehicle
    return {"name": data.name, "items": normalized, "place": place}


## The driving profile of a vehicle object. Empty when anything is missing,
## out of range or unknown, so a bad entry rejects the whole collection.
static func _vehicle(value: Variant) -> Dictionary:
    if not value is Dictionary or value.size() != 3: return {}
    var kind: Variant = value.get("kind")
    var speed: Variant = value.get("speed")
    var seats: Variant = value.get("seats")
    if kind not in VEHICLE_KINDS or not (speed is float or speed is int) or not (seats is float or seats is int):
        return {}
    if not is_finite(speed) or speed < 1. or speed > 60. or seats != floorf(seats) or seats < 1 or seats > 8:
        return {}
    return {"kind": kind, "speed": float(speed), "seats": int(seats)}


static func _file_stamps(folder: DirAccess, items: Dictionary) -> Dictionary:
    var files := {}
    for item: Dictionary in items.values():
        for name: String in [item.asset, item.icon]:
            if not name or files.has(name): continue
            var path := folder.get_current_dir().path_join(name)
            files[name] = [-1, 0] if folder.is_link(name) else [
                FileAccess.get_size(path), FileAccess.get_modified_time(path)]
    return files


static func _load_collection(folder: DirAccess, items: Dictionary, files: Dictionary) -> Dictionary:
    var bytes_by_file := {}
    for name: String in files:
        var size: int = files[name][0]
        var bytes := _read(folder, name, size) if size > 0 and size <= Assets.MAX_GLB else PackedByteArray()
        if size > 0 and size <= Assets.MAX_GLB and bytes.size() != size: return {"error": L10n.text("%s changed during import. Try again.") % name}
        bytes_by_file[name] = bytes
    return _load_bytes(items, bytes_by_file)


static func _load_bytes(items: Dictionary, bytes_by_file: Dictionary) -> Dictionary:
    var total := 0
    for name: String in bytes_by_file:
        var limit := Assets.MAX_GLB if name.ends_with(".glb") else 1024 * 1024
        var size: int = bytes_by_file[name].size()
        if size <= 0 or size > limit or total + size > MAX_COLLECTION_BYTES:
            return {"error": L10n.text("%s is missing, unreadable or exceeds the collection size limit.") % name}
        total += size
    var loaded := {}
    var models := {}
    var icons := {}
    for kind: String in items:
        var item: Dictionary = items[kind]
        if not models.has(item.asset):
            var result := _pack_model(bytes_by_file[item.asset])
            if result.has("error"): return {"error": "%s · %s" % [item.asset, result.error]}
            models[item.asset] = result
        if item.icon and not icons.has(item.icon):
            var texture := Assets.icon(bytes_by_file[item.icon])
            if not texture: return {"error": L10n.text("%s needs a PNG icon up to 256 × 256 pixels.") % item.icon}
            icons[item.icon] = texture
        var model_data: Dictionary = models[item.asset]
        var size: Vector3 = model_data.bounds.size
        loaded[kind] = {"scene": model_data.scene, "bounds": model_data.bounds, "icon": icons.get(item.icon),
            "spec": {"name": item.name, "section": item.section, "type": item.type,
                "size": [maxf(size.x, MIN_EDGE), maxf(size.z, MIN_EDGE), maxf(size.y, MIN_EDGE)]}}
        if item.has("place"): loaded[kind].spec.merge({"place": item.place, "part": item.part})
        if item.has("vehicle"): loaded[kind].spec.vehicle = item.vehicle.duplicate()
        if item.has("acts_as"): loaded[kind].spec.acts_as = item.acts_as
        if item.has("top"): loaded[kind].spec.tabletop = clampf(item.top / maxf(size.y, MIN_EDGE), .05, 1.)
    return loaded


static func _pack_model(bytes: PackedByteArray) -> Dictionary:
    var result := Assets.model(bytes)
    if result.has("error"): return result
    var model_root: Node3D = result.scene
    var bounds: AABB = result.bounds
    var scene := PackedScene.new()
    var problem := ""
    if bounds.size.x > MAX_SIZE.x or bounds.size.y > MAX_SIZE.y or bounds.size.z > MAX_SIZE.z:
        problem = L10n.text("Use metres and keep the model within 6 × 4 × 6 m (X, Y, Z).")
    else:
        for child: Node in model_root.find_children("*", "Node3D", true, false):
            child.owner = model_root
        if scene.pack(model_root) != OK: problem = L10n.text("Couldn’t prepare this model for placement.")
    model_root.free()
    return {"error": problem} if problem else {"scene": scene, "bounds": bounds}
