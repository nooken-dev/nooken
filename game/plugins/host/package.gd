extends RefCounted
## A plugin ZIP is read as data. Its paths are never mounted into res://.
const Metrics := preload("res://ui/metrics.gd")
const Palette := preload("res://ui/palette.gd")
const InterfaceSpec := preload("res://ui/interface_spec.gd")
const LocationPackage := preload("res://plugins/host/location/package_location.gd")
const Release := preload("res://runtime/release_version.gd")
const SetupRequirements := preload("res://plugins/host/setup_requirements.gd")

const API := 1
const FIRST_PARTY_ZIPS := ["nooken.hermes", "nooken.office"]
const MAX_BYTES := 16 * 1024 * 1024
const GROUPS := ["commands", "models", "characters", "playable_characters", "wearables", "viewers", "places", "collections"]
# A plugin may take over up to this many older plugins by the same author.
const MAX_REPLACES := 4
const EVENTS := ["area_entered", "item_used", "interval", "walking_path_drawn"]
const SOCKETS := {"left_wrist": &"ForearmL", "right_wrist": &"ForearmR", "head": &"Head"}
const PERMISSIONS := {
    "system_metrics": "Read aggregate CPU, memory, and free disk space",
    "file_preview": "Read the first 8 KiB of an island file when you open its preview",
    "loopback_http": "Connect to a local HTTP service",
}


static func bytes_at(path: String) -> PackedByteArray:
    var file := FileAccess.open(path, FileAccess.READ)
    if not file or file.get_length() > MAX_BYTES:
        return PackedByteArray()
    return file.get_buffer(file.get_length())


static func read(data: PackedByteArray, reader: RefCounted, full: bool) -> Dictionary:
    if data.is_empty():
        return {"error": L10n.text("Choose a readable plugin ZIP of at most 16 MiB.")}
    if not reader:
        return {"error": L10n.text("This build is missing the plugin package reader.")}
    var result: Dictionary = reader.read_package(data, not full)
    if result.has("error"):
        return result
    var files: Dictionary = result.files
    var raw: Variant = JSON.parse_string(files["plugin.json"].get_string_from_utf8())
    if not raw is Dictionary:
        return {"error": L10n.text("plugin.json needs a JSON object.")}
    var manifest := _manifest(raw, files, full)
    if manifest.has("error"):
        return manifest
    if not full: return {"manifest": manifest}
    var fonts := InterfaceSpec.open_fonts(manifest.host_theme.get("interface", {}), files)
    if fonts.has("error"): return fonts
    return {"manifest": manifest, "files": files, "interface_fonts": fonts.faces}


static func localized(manifest: Dictionary, source: String, limit := 320) -> String:
    var translations: Dictionary = manifest.get("translations", {})
    var language: Dictionary = translations.get(TranslationServer.get_locale(), {})
    var value: Variant = language.get(source)
    if value is String and not value.strip_edges().is_empty():
        return value.left(limit)
    return L10n.text(source, StringName(manifest.id))


static func display_manifest(manifest: Dictionary) -> Dictionary:
    var display := manifest.duplicate()
    display.name = localized(manifest, manifest.name, 60)
    display.description = localized(manifest, manifest.description)
    for group: String in GROUPS:
        display[group] = manifest[group].map(func(item: Dictionary):
            var contribution := item.duplicate()
            contribution.name = localized(manifest, item.name, 60)
            return contribution)
    return display


static func _manifest(data: Dictionary, files: Dictionary, full: bool) -> Dictionary:
    var id: Variant = data.get("id")
    if not id is String or id.length() > 80 or not _matches(id, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+$") \
            or (id.begins_with("nooken.") and id not in FIRST_PARTY_ZIPS):
        return {"error": L10n.text("Use a plugin ID such as author.plugin-name. The nooken namespace is reserved.")}
    var display_name: Variant = data.get("name")
    var version: Variant = data.get("version")
    var description: Variant = data.get("description", "")
    if not _text(display_name, 60) or not _text(description, 320, true):
        return {"error": L10n.text("Use a name of up to 60 characters and a description of up to 320.")}
    if not version is String or version.length() > 32 or not _matches(version, "^[0-9]+\\.[0-9]+\\.[0-9]+([-+][a-zA-Z0-9.+-]+)?$"):
        return {"error": L10n.text("Use a version such as 1.0.0.")}
    var minimum: Variant = data.get("min_game_version")
    var manifest := {"id": id, "name": display_name, "version": version, "description": description,
        "min_game_version": minimum if not Release.components(minimum).is_empty() else "", "permissions": []}
    var location := LocationPackage.read(data.get("locations", []), files, full)
    if location.has("error"): return location
    manifest.location = location.get("location", {})
    var compatibility := _compatibility_error(data.get("api"), minimum)
    if not compatibility.is_empty():
        return {"error": compatibility, "manifest": manifest}
    var icon: Variant = data.get("icon", "")
    var wasm: Variant = data.get("wasm", "")
    if not _reference(icon, ".png", files, full, true) or not _reference(wasm, ".wasm", files, full, true):
        return {"error": L10n.text("The manifest references a missing or invalid icon or Wasm file.")}
    var events: Variant = data.get("events", [])
    var permissions: Variant = data.get("permissions", [])
    if not _choices(events, EVENTS) or not _choices(permissions, PERMISSIONS.keys()):
        return {"error": L10n.text("The manifest lists an unsupported event or permission.")}
    if "walking_path_drawn" in events and "walking_path" not in permissions:
        return {"error": L10n.text("Walking path events require the walking_path permission.")}
    var replaces: Variant = data.get("replaces", [])
    if not replaces is Array or replaces.size() > MAX_REPLACES or not replaces.all(func(old: Variant): return _replaceable(id, old)) \
            or _distinct(replaces).size() != replaces.size():
        return {"error": L10n.text("List in replaces up to 4 other plugin IDs by the same author, such as author.old-plugin.")}
    var translations: Variant = data.get("translations", {})
    if not translations is Dictionary or translations.values().any(func(entry): return not entry is Dictionary):
        return {"error": L10n.text("Group plugin translations by language in plugin.json.")}
    manifest.merge({"icon": icon, "wasm": wasm, "events": events, "permissions": permissions,
        "translations": translations, "replaces": replaces}, true)
    var seen := {}
    for group: String in GROUPS:
        var entries: Variant = data.get(group, [])
        if not entries is Array or entries.size() + seen.size() > 20:
            return {"error": L10n.text("List up to 20 contributions per plugin.")}
        var normalized: Array[Dictionary] = []
        for entry: Variant in entries:
            if not entry is Dictionary:
                return {"error": L10n.text("Each plugin contribution needs an ID and a name.")}
            var entry_id: Variant = entry.get("id")
            var entry_name: Variant = entry.get("name")
            var entry_icon: Variant = entry.get("icon", "")
            if not entry_id is String or not _matches(entry_id, "^[a-z][a-z0-9_-]{0,39}$") or seen.has(entry_id):
                return {"error": L10n.text("Use unique contribution IDs of up to 40 lowercase characters.")}
            if not _text(entry_name, 60) or not _reference(entry_icon, ".png", files, full, true):
                return {"error": L10n.text("A plugin contribution has an invalid name or icon.")}
            var item := {"id": entry_id, "name": entry_name, "icon": entry_icon}
            if group == "viewers":
                var extensions: Variant = entry.get("extensions")
                if not extensions is Array or extensions.is_empty() or extensions.size() > 16:
                    return {"error": L10n.text("A file viewer needs 1 to 16 lowercase extensions.")}
                var formats := {}
                for extension: Variant in extensions:
                    if not extension is String or not _matches(extension, "^[a-z0-9][a-z0-9_-]{0,15}$") or formats.has(extension):
                        return {"error": L10n.text("Use unique lowercase file extensions without a leading dot.")}
                    formats[extension] = true
                item.extensions = extensions
            elif group == "collections":
                var collection := _collection(entry, files, full)
                if collection.has("error"): return collection
                item.merge(collection)
            elif group != "commands":
                var asset: Variant = entry.get("asset")
                if not _reference(asset, ".glb", files, full):
                    return {"error": L10n.text("A plugin contribution is missing its GLB model.")}
                item.asset = asset
            if group == "characters":
                var playable: Variant = entry.get("playable", false)
                if not playable is bool:
                    return {"error": L10n.text("Set playable to true or false for a character.")}
                item.playable = playable
                var scale: Variant = entry.get("scale", 1.)
                if not (scale is float or scale is int) or scale < .4 or scale > 3.:
                    return {"error": L10n.text("Set a character scale from 0.4 to 3.")}
                item.scale = float(scale)
                var child: Variant = entry.get("child", false)
                if not child is bool or (child and not playable):
                    return {"error": L10n.text("Set child to true or false, and only on a playable character.")}
                item.child = child
                var outfit: Variant = entry.get("outfit", "")
                var outfit_of: Variant = entry.get("outfit_of", "")
                if not _text(outfit, 30, true) or not outfit_of is String or (not outfit_of.is_empty() and not playable):
                    return {"error": L10n.text("Give a character outfit a short name, and use outfit_of only on playable characters.")}
                if not outfit.is_empty(): item.outfit = outfit
                if not outfit_of.is_empty(): item.outfit_of = outfit_of
            if group == "places":
                var size: Variant = entry.get("size")
                if not size is Array or size.size() != 2 or not size.all(func(n): return (n is float or n is int) and n >= 4 and n <= 512):
                    return {"error": L10n.text("Set a place size from 4 to 512 metres for its width and depth.")}
                item.size = [float(size[0]), float(size[1])]
                var spawn: Variant = entry.get("spawn", [0., size[1] / 2. - 1.5])
                if not spawn is Array or spawn.size() != 2 or not spawn.all(func(n): return n is float or n is int) \
                        or absf(spawn[0]) > size[0] / 2. or absf(spawn[1]) > size[1] / 2.:
                    return {"error": L10n.text("Put a place's spawn point inside its size.")}
                item.spawn = [float(spawn[0]), float(spawn[1])]
                var buildable: Variant = entry.get("buildable", false)
                if not buildable is bool:
                    return {"error": L10n.text("Set buildable to true or false.")}
                if buildable: item.buildable = true
                # A place that takes over one from a replaced plugin keeps its ID and area,
                # so saved pieces, travel and returns stay where they were.
                if entry.has("replaces"):
                    var old: Variant = entry.replaces
                    if not old is String or old.get_slice(":", 0) not in replaces or old.get_slice_count(":") != 2 \
                            or not _matches(old.get_slice(":", 1), "^[a-z][a-z0-9_-]{0,39}$"):
                        return {"error": L10n.text("A place can only replace a place of a plugin listed in replaces, such as author.old-plugin:place.")}
                    item.key = old
                if entry.has("layout"):
                    var layout := _place_layout(entry.layout, item.size)
                    if not buildable or layout.is_empty():
                        return {"error": L10n.text("Give a buildable place a layout of 1 to 64 pieces, each with a unique id, a Builder kind, x and z inside its size, y from 0 to 4.5, a yaw, and an optional scale from 0.25 to 4.")}
                    item.layout = layout
                if entry.has("drive_map"):
                    if not _reference(entry.drive_map, ".png", files, full):
                        return {"error": L10n.text("Give a place drive_map as a PNG file in the package.")}
                    item.drive_map = entry.drive_map
                if entry.has("panorama"):
                    var panorama := _place_panorama(entry.panorama, files, full)
                    if panorama.is_empty():
                        return {"error": L10n.text("Give a place panorama a PNG image in the package, a radius from 20 to 160 metres, a height from 10 to 160, a lift from -20 to 40, a whole repeat from 1 to 8, an offset from 0 to 1 and a #rrggbb sea colour.")}
                    item.panorama = panorama
                if entry.has("walk_map"):
                    if not _reference(entry.walk_map, ".png", files, full):
                        return {"error": L10n.text("Give a place walk_map as a PNG file in the package.")}
                    item.walk_map = entry.walk_map
                if entry.has("environment"):
                    var environment := _place_environment(entry.environment)
                    if environment.is_empty():
                        return {"error": L10n.text("Give a place environment only daylight (true or false), fog [near, far] from 0 to 170 metres, #rrggbb fog_color, ambient_color, sun_color and night_color, sun and ambient from 0 to 5, and exposure from 0.05 to 3.")}
                    item.environment = environment
            if group == "wearables":
                var socket: Variant = entry.get("socket")
                if not socket is String or not SOCKETS.has(socket):
                    return {"error": L10n.text("Choose left_wrist, right_wrist, or head for a wearable socket.")}
                item.socket = socket
            normalized.append(item)
            seen[entry_id] = true
        manifest[group] = normalized
        if group == "characters":
            var bases := {}
            for item: Dictionary in normalized:
                if item.playable and not item.has("outfit_of"): bases[item.id] = true
            for item: Dictionary in normalized:
                if item.has("outfit_of") and not bases.has(item.outfit_of):
                    return {"error": L10n.text("Point outfit_of at another playable character in this plugin.")}
    var place_ids: Array = manifest.places.map(func(place: Dictionary): return place.id)
    for collection: Dictionary in manifest.collections:
        if collection.place and collection.place not in place_ids:
            return {"error": L10n.text("Tie a collection to one of this plugin’s own places by its place ID.")}
    if not manifest.viewers.is_empty() and "file_preview" not in permissions:
        return {"error": L10n.text("File viewers require the file_preview permission.")}
    var service: Variant = data.get("local_service", {})
    if not service is Dictionary or ((not service.is_empty()) != ("loopback_http" in permissions)):
        return {"error": L10n.text("Declare local_service with the loopback_http permission.")}
    manifest.local_service = {}
    if not service.is_empty():
        var port: Variant = service.get("port")
        var path: Variant = service.get("status_path", "")
        var page: Variant = service.get("page_path", "")
        var command: Variant = service.get("command", "")
        if not (port is int or port is float) or not is_finite(port) or port != floorf(port) or port < 1024 or port > 65535 \
                or not _local_path(path) or not _local_path(page) or (path.is_empty() and page.is_empty()) \
                or (page.is_empty() and command != "") or (not page.is_empty() and not _has_command(manifest, command)):
            return {"error": L10n.text("Use a loopback port from 1024 to 65535, fixed paths, and a declared page command.")}
        manifest.local_service = {"origin": "http://127.0.0.1:%d" % int(port), "status_path": path,
            "page_path": page, "command": command}
    var visitor: Variant = data.get("visitor", {})
    if not visitor is Dictionary:
        return {"error": L10n.text("Declare one visitor character in a JSON object.")}
    manifest.visitor = {}
    if not visitor.is_empty():
        var label: Variant = visitor.get("name")
        var asset: Variant = visitor.get("asset")
        var command: Variant = visitor.get("command")
        if not _text(label, 60) or not _reference(asset, ".glb", files, full) or not _has_command(manifest, command):
            return {"error": L10n.text("A visitor needs a name, a GLB model, and a declared command.")}
        manifest.visitor = {"name": label, "asset": asset, "command": command}
    var setup := SetupRequirements.read(data.get("setup", {}))
    if setup.has("error"): return setup
    manifest.setup = setup
    if wasm.is_empty() and (not manifest.commands.is_empty() or not manifest.viewers.is_empty() or
            not events.is_empty() or not permissions.is_empty()):
        return {"error": L10n.text("Commands, events, and permissions require a Wasm file.")}
    var colors: Variant = data.get("colors", {})
    var overrides: Variant = data.get("color_overrides", {})
    if not _palette(colors) or not overrides is Dictionary or overrides.size() > 8:
        return {"error": L10n.text("Use shared, light, or dark color tables with hex colors or $variable references.")}
    for target: String in overrides:
        if target == id or target.length() > 80 or not _matches(target, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+$") or not _palette(overrides[target]):
            return {"error": L10n.text("A color override needs another plugin’s ID and valid color tables.")}
    manifest.colors = colors
    manifest.color_overrides = overrides
    manifest.host_theme = {}
    if data.has("host_theme"):
        if wasm or not seen.is_empty() or not events.is_empty() or permissions or colors or overrides or setup or manifest.location:
            return {"error": L10n.text("A host theme package may only supply shared Paint colors and metrics.")}
        var theme := _host_theme(data.get("host_theme"), files, full, icon)
        if theme.has("error"): return theme
        manifest.host_theme = theme
    return manifest


static func _compatibility_error(api: Variant, minimum: Variant) -> String:
    if not (api is int or api is float) or api != API:
        return L10n.text("This plugin requires a different Nooken plugin API.")
    return Release.minimum_error(minimum)


static func _distinct(values: Array) -> Dictionary:
    var result := {}
    for value: Variant in values: result[value] = true
    return result


## Another plugin by the same author: the part of the ID before the first dot matches.
static func _replaceable(id: String, old: Variant) -> bool:
    return old is String and old != id and old.length() <= 80 and old.get_slice(".", 0) == id.get_slice(".", 0) \
        and not old.begins_with("puffin.") and _matches(old, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+$")


## A Builder collection carried by the plugin, as a Shared Objects collection.json would list it.
## The game checks each object's type and vehicle when the plugin turns on.
static func _collection(entry: Dictionary, files: Dictionary, full: bool) -> Dictionary:
    var id: String = entry.id
    var place: Variant = entry.get("place", "")
    var objects: Variant = entry.get("objects")
    if id.length() > 20 or not _text(entry.name, 48) or not place is String:
        return {"error": L10n.text("Give a collection an ID of up to 20 characters, a name of up to 48 and an optional place ID.")}
    if not objects is Array or objects.is_empty() or objects.size() > 20:
        return {"error": L10n.text("List 1 to 20 objects in each collection.")}
    var ids := {}
    var normalized := []
    for object: Variant in objects:
        if not object is Dictionary or object.keys().any(func(key): return key not in ["id", "name", "asset", "icon", "type", "vehicle", "acts_as", "top"]):
            return {"error": L10n.text("A collection object has id, name, asset and optionally icon, type, vehicle, acts_as and top.")}
        var object_id: Variant = object.get("id")
        if not object_id is String or not _matches(object_id, "^[a-z][a-z0-9_-]{0,19}$") or ids.has(object_id) \
                or not _text(object.get("name"), 60) or not _reference(object.get("asset"), ".glb", files, full) \
                or not _reference(object.get("icon", ""), ".png", files, full, true):
            return {"error": L10n.text("Each collection object needs a unique ID, a name and a GLB model in the package.")}
        ids[object_id] = true
        normalized.append(object.duplicate(true))
    return {"place": place, "objects": normalized}


static func _host_theme(value: Variant, files: Dictionary, full: bool, icon: String) -> Dictionary:
    if not value is Dictionary or value.keys().any(func(key: String): return key not in ["colors", "metrics", "interface"]):
        return {"error": L10n.text("List a host theme’s colors, metrics, and interface in host_theme.")}
    var interface := {}
    if value.has("interface"):
        interface = InterfaceSpec.read(value.interface, files, full)
        if interface.has("error"): return interface
        var allowed := ["plugin.json", "LICENSE", "LICENSE.txt", "README.txt", icon]
        allowed.append_array(interface.fonts.values())
        if full and files.keys().any(func(path: String): return path not in allowed):
            return {"error": L10n.text("An interface ZIP may only contain its declared UI assets and documentation.")}
    var colors: Variant = value.get("colors", {})
    if not colors is Dictionary:
        return {"error": L10n.text("Use shared, light, or dark tables for host colors.")}
    var color_count := 0
    for mode: String in colors:
        var entries: Variant = colors[mode]
        if mode not in ["shared", "light", "dark"] or not entries is Dictionary:
            return {"error": L10n.text("Use shared, light, or dark tables for host colors.")}
        for role: String in entries:
            var hex: Variant = entries[role]
            if not Palette.is_host_theme_role(role, not interface.is_empty()) or not hex is String \
                    or (hex.length() != 7 and (interface.is_empty() or hex.length() != 9)) \
                    or not hex.begins_with("#") or not Color.html_is_valid(hex):
                return {"error": L10n.text("Use a host Paint role with a hex color value.")}
            color_count += 1
    var entries: Variant = value.get("metrics", {})
    if not entries is Dictionary: return {"error": L10n.text("List host metrics as named whole numbers.")}
    var metrics := {}
    for key: String in entries:
        var token := StringName(key)
        var number: Variant = entries[key]
        if not Metrics.RULES.has(token):
            # A newer recipe may name an optional metric that this host does
            # not use yet. Apply the rest of the recipe on this version.
            if interface and _matches(key, "^[a-z][a-z0-9_]{0,63}$") and InterfaceSpec.valid_future_metric(number):
                continue
            return {"error": L10n.text("Unsupported host theme metric: %s.") % key}
        var bounds: Array = Metrics.RULES[token]
        if not (number is int or number is float) or not is_finite(float(number)) \
                or number != floorf(number) or number < bounds[1] or number > bounds[2]:
            return {"error": L10n.text("Use a whole number from %d to %d for %s.") % [bounds[1], bounds[2], key]}
        metrics[token] = int(number)
    if color_count == 0 and metrics.is_empty() and interface.is_empty():
        return {"error": L10n.text("The host theme needs a shared color or metric.")}
    return {"colors": colors, "metrics": metrics, "interface": interface}


static func _palette(value: Variant) -> bool:
    if not value is Dictionary or value.size() > 3: return false
    for mode: String in value:
        var roles: Variant = value[mode]
        if mode not in ["shared", "light", "dark"] or not roles is Dictionary or roles.size() > 64: return false
        for role: String in roles:
            var color: Variant = roles[role]
            if not _matches(role, "^[a-z][a-z0-9_]{0,63}$") or not color is String or color.length() > 65:
                return false
            if not Color.html_is_valid(color) and not _matches(color, "^\\$[a-z][a-z0-9_]{0,63}$"):
                return false
    return true


static func _text(value: Variant, maximum: int, optional := false) -> bool:
    return value is String and value.length() <= maximum and (optional or not value.strip_edges().is_empty()) and not value.contains("\n") and not value.contains("\r")


static func _choices(values: Variant, allowed: Array) -> bool:
    if not values is Array or values.size() > allowed.size():
        return false
    var seen := {}
    for value: Variant in values:
        if not value is String or value not in allowed or seen.has(value):
            return false
        seen[value] = true
    return true


static func _has_command(manifest: Dictionary, id: Variant) -> bool:
    return id is String and manifest.commands.any(func(command): return command.id == id)


static func _local_path(path: Variant) -> bool:
    return path is String and (path.is_empty() or (path.length() <= 96 and _matches(path, "^/([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+\\z")))


static func _reference(value: Variant, extension: String, files: Dictionary, full: bool, optional := false) -> bool:
    return value is String and ((optional and value.is_empty()) or (value.length() <= 180 and value.ends_with(extension) and (not full or files.has(value))))


static func _matches(value: String, pattern: String) -> bool:
    var regex := RegEx.create_from_string(pattern)
    return regex.search(value) != null


# A buildable place may lay out starting Builder pieces. Returns [] when the value is not allowed.
static func _place_layout(value: Variant, size: Array) -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    if not value is Array or value.is_empty() or value.size() > 64: return result
    var ids := {}
    var number := func(n: Variant, low: float, high: float) -> bool: return (n is float or n is int) and is_finite(n) and n >= low and n <= high
    for piece: Variant in value:
        if not piece is Dictionary or piece.keys().any(func(key): return key not in ["id", "kind", "x", "z", "y", "yaw", "scale"]):
            return []
        var piece_id: Variant = piece.get("id")
        var kind: Variant = piece.get("kind")
        if (not piece_id is String or not _matches(piece_id, "^[a-z0-9][a-z0-9_-]{0,39}$") or ids.has(piece_id)
                or not kind is String or kind.length() > 80 or not _matches(kind, "^[a-z0-9_][a-z0-9_.-]*$")
                or not number.call(piece.get("x"), -size[0] / 2., size[0] / 2.)
                or not number.call(piece.get("z"), -size[1] / 2., size[1] / 2.)
                or not number.call(piece.get("y", 0.), 0., 4.5) or not number.call(piece.get("yaw", 0.), -TAU, TAU)
                or not number.call(piece.get("scale", 1.), .25, 4.)):
            return []
        ids[piece_id] = true
        result.append({"id": piece_id, "kind": kind, "x": float(piece.x), "z": float(piece.z), "y": float(piece.get("y", 0.)),
            "yaw": float(piece.get("yaw", 0.)), "scale": float(piece.get("scale", 1.))})
    return result


# A place may wrap itself in a painted panorama with open sea below. Returns {} when the value is not allowed.
static func _place_panorama(value: Variant, files: Dictionary, full: bool) -> Dictionary:
    if not value is Dictionary or not _reference(value.get("image"), ".png", files, full): return {}
    var result := {"image": value.image, "radius": 63., "height": 66., "lift": 6.8, "repeat": 2, "offset": 0., "sea": "#117fc1"}
    var ranges := {"radius": [20., 160.], "height": [10., 160.], "lift": [-20., 40.], "offset": [0., 1.]}
    for key: String in value:
        var field: Variant = value[key]
        match key:
            "image": pass
            "radius", "height", "lift", "offset":
                if not (field is float or field is int) or field < ranges[key][0] or field > ranges[key][1]: return {}
                result[key] = float(field)
            "repeat":
                # Whole copies only: the game cross-fades each copy's end into the next one's start.
                if not (field is float or field is int) or int(field) != field or field < 1 or field > 8: return {}
                result.repeat = int(field)
            "sea":
                if not field is String or not field.length() == 7 or not field.begins_with("#") or not field.substr(1).is_valid_hex_number(): return {}
                result.sea = field
            _:
                return {}
    return result


# A place may hold daylight and set its own fog and light strength. Returns {} when the value is not allowed.
static func _place_environment(value: Variant) -> Dictionary:
    if not value is Dictionary: return {}
    var result := {}
    for key: String in value:
        var field: Variant = value[key]
        match key:
            "daylight":
                if not field is bool: return {}
                result.daylight = field
            "fog":
                if not field is Array or field.size() != 2 or not field.all(func(n): return (n is float or n is int) and n >= 0 and n <= 170) or field[0] >= field[1]: return {}
                result.fog = [float(field[0]), float(field[1])]
            "fog_color", "ambient_color", "sun_color", "night_color":
                if not field is String or not field.length() == 7 or not field.begins_with("#") or not field.substr(1).is_valid_hex_number(): return {}
                result[key] = field
            "sun", "ambient":
                if not (field is float or field is int) or field < 0 or field > 5: return {}
                result[key] = float(field)
            "exposure":
                if not (field is float or field is int) or field < .05 or field > 3: return {}
                result.exposure = float(field)
            _:
                return {}
    return result
