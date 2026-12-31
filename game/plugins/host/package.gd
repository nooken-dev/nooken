extends RefCounted
## Community ZIPs are data. Only the bridge can authenticate a first-party resource pack.
const Metrics := preload("res://ui/metrics.gd")
const Palette := preload("res://ui/palette.gd")
const InterfaceSpec := preload("res://ui/interface_spec.gd")
const LocationPackage := preload("res://plugins/host/location/package_location.gd")
const Release := preload("res://runtime/release_version.gd")
const SetupRequirements := preload("res://plugins/host/setup_requirements.gd")
const LiveModel := preload("res://plugins/host/live_model.gd")

const API := 1
const BUILD_OBJECTS_MINIMUM := "0.2.1-beta"
const MODEL_VIEW_MINIMUM := "0.2.2-beta"
const COMPANION_MINIMUM := "0.2.4-beta"
const LIVE_MODEL_MINIMUM := "0.2.5-beta"
const BUILD_SECTIONS := ["Garden", "Studio", "Media", "Storage", "Homeware"]
const BUILD_PREFIX := "addon."
const FIRST_PARTY_ZIPS := ["nooken.hermes", "nooken.office"]
const MAX_BYTES := 16 * 1024 * 1024
const GROUPS := ["commands", "models", "characters", "playable_characters", "wearables", "viewers"]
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


static func read(data: PackedByteArray, reader: RefCounted, full: bool, reviewed := {}) -> Dictionary:
    if data.is_empty():
        return {"error": L10n.text("Choose a readable plugin ZIP of at most 16 MiB.")}
    if not reader:
        return {"error": L10n.text("This build is missing the plugin package reader.")}
    var result: Dictionary = reader.read_package(data, not full)
    if result.has("error"):
        return result
    var files: Dictionary = result.files
    var json := JSON.new()
    if json.parse(files["plugin.json"].get_string_from_utf8()) != OK or not json.data is Dictionary:
        return {"error": L10n.text("plugin.json needs a JSON object.")}
    if reviewed and json.data != reviewed:
        return {"error": L10n.text("The ZIP’s plugin.json differs from the GitHub manifest you reviewed.")}
    var native: bool = result.get("native", false)
    if native != json.data.has("native_api") or (native and json.data.native_api != 1):
        return {"error": L10n.text("This player does not trust this native plugin.")}
    var manifest := _manifest(json.data, files, full, native)
    if manifest.has("error"):
        return manifest
    if native:
        if full and (not files.has("native.zip") or not files.has("layout.json")):
            return {"error": L10n.text("The native plugin package is incomplete.")}
        manifest.native = true
        manifest.access = [L10n.text("Run verified first-party code with the same access as the game")]
    if not full: return {"manifest": manifest}
    var fonts := InterfaceSpec.open_fonts(manifest.host_theme.get("interface", {}), files)
    if fonts.has("error"): return fonts
    return {"manifest": manifest, "files": files, "interface_fonts": fonts.faces}


static func repository_manifest(data: Dictionary, repo: String) -> Dictionary:
    var manifest := _manifest(data, {}, false)
    if manifest.has("error"): return {"error": manifest.error}
    if manifest.id != repo.replace("/", ".") or manifest.id.begins_with("nooken."):
        return {"error": L10n.text("The plugin ID in plugin.json must match the GitHub owner and repository.")}
    return manifest


static func access(manifest: Dictionary, extra_permissions := {}) -> Array:
    var labels: Array[String] = []
    labels.assign(manifest.get("access", []))
    for permission: String in manifest.permissions:
        labels.append(extra_permissions.get(permission, PERMISSIONS.get(permission)))
    var service: Dictionary = manifest.get("local_service", {})
    if not service.is_empty():
        var paths: Array = [service.status_path, service.page_path]
        var ui: Dictionary = service.get("ui", {})
        if ui:
            for view: Dictionary in ui.views.values():
                paths.append(view.data)
                if view.has("model"): paths.append(view.model)
            for image: Dictionary in ui.images.values(): paths.append(image.path)
            if ui.action:
                labels.append(L10n.text("Change local settings at %s") % (service.origin + ui.action))
        for path: String in paths:
            if not path.is_empty(): labels.append(service.origin + path)
        for model: Dictionary in manifest.get("models", []):
            var path: String = model.get("live", {}).get("preview", {}).get("path", "")
            if path and not labels.has(service.origin + path): labels.append(service.origin + path)
    return labels.map(func(words): return L10n.text(words))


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


static func _manifest(data: Dictionary, files: Dictionary, full: bool, native := false) -> Dictionary:
    var id: Variant = data.get("id")
    if not id is String or id.length() > 80 or not _matches(id, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+$") \
            or (id.begins_with("nooken.") and id not in FIRST_PARTY_ZIPS and not native) \
            or (native and (not id.begins_with("nooken.") or not id.trim_prefix("nooken.").is_valid_ascii_identifier())):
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
    var translations: Variant = data.get("translations", {})
    if not translations is Dictionary or translations.values().any(func(entry): return not entry is Dictionary):
        return {"error": L10n.text("Group plugin translations by language in plugin.json.")}
    manifest.merge({"icon": icon, "wasm": wasm, "events": events, "permissions": permissions,
        "translations": translations}, true)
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
            elif group != "commands":
                var asset: Variant = entry.get("asset")
                if not _reference(asset, ".glb", files, full):
                    return {"error": L10n.text("A plugin contribution is missing its GLB model.")}
                item.asset = asset
            if group == "models" and entry.has("build"):
                var build: Variant = entry.build
                if (not build is Dictionary or build.get("section") not in BUILD_SECTIONS
                        or build.keys().any(func(key): return key not in ["section", "command"])):
                    return {"error": L10n.text("A Builder model needs a valid catalog section.")}
                var command: Variant = build.get("command", "")
                if not command is String or (command and not _has_command(manifest, command)):
                    return {"error": L10n.text("A Builder model must use a command declared by its plugin.")}
                if Release.minimum_error(BUILD_OBJECTS_MINIMUM, manifest.min_game_version):
                    return {"error": L10n.text("Builder models require min_game_version %s or later.") % BUILD_OBJECTS_MINIMUM}
                item.build = {"section": build.section, "command": command}
            if group == "models" and entry.has("live"):
                var live := _live_model(entry.live)
                if live.is_empty():
                    return {"error": L10n.text("A live model needs unique direct GLB part names and a fixed preview path.")}
                item.live = live
            if group == "wearables":
                var socket: Variant = entry.get("socket")
                if not socket is String or not SOCKETS.has(socket):
                    return {"error": L10n.text("Choose left_wrist, right_wrist, or head for a wearable socket.")}
                item.socket = socket
            normalized.append(item)
            seen[entry_id] = true
        manifest[group] = normalized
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
        var opens_view: bool = page != "" or service.has("ui")
        if not (port is int or port is float) or not is_finite(port) or port != floorf(port) or port < 1024 or port > 65535 \
                or not _local_path(path) or not _local_path(page) or (path.is_empty() and not opens_view) \
                or (not opens_view and command != "") or (opens_view and not _has_command(manifest, command)):
            return {"error": L10n.text("Use a loopback port from 1024 to 65535, fixed paths, and a declared page command.")}
        manifest.local_service = {"origin": "http://127.0.0.1:%d" % int(port), "status_path": path,
            "page_path": page, "command": command}
        if service.has("ui"):
            var ui := _local_ui(service.ui, not path.is_empty())
            if ui.is_empty():
                return {"error": L10n.text("A local plugin window needs declared views and fixed loopback paths.")}
            var has_model: bool = ui.views.values().any(func(view): return view.has("model"))
            var required := MODEL_VIEW_MINIMUM if has_model else BUILD_OBJECTS_MINIMUM
            if Release.minimum_error(required, manifest.min_game_version):
                return {"error": L10n.text("Local plugin windows require min_game_version %s or later.") % required}
            manifest.local_service.ui = ui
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
    if setup.has("companion"):
        if Release.minimum_error(COMPANION_MINIMUM, manifest.min_game_version):
            return {"error": L10n.text("Managed companions require min_game_version %s or later.") % COMPANION_MINIMUM}
        if manifest.local_service.get("status_path", "").is_empty():
            return {"error": L10n.text("A managed companion needs a local service status endpoint.")}
    manifest.setup = setup
    var live_models: Array = manifest.models.filter(func(item): return item.has("live"))
    if not live_models.is_empty():
        if live_models.size() > LiveModel.MAX_MODELS or not setup.has("companion"):
            return {"error": L10n.text("Declare up to four live models with a managed companion.")}
        if Release.minimum_error(LIVE_MODEL_MINIMUM, manifest.min_game_version):
            return {"error": L10n.text("Live models require min_game_version %s or later.") % LIVE_MODEL_MINIMUM}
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


static func _live_model(value: Variant) -> Dictionary:
    if not value is Dictionary or value.keys().any(func(key): return key not in ["parts", "preview"]):
        return {}
    var parts: Variant = value.get("parts")
    if not parts is Array or parts.is_empty() or parts.size() > LiveModel.MAX_PARTS: return {}
    var unique := {}
    for name: Variant in parts:
        if not name is String or not _matches(name, "^[A-Za-z][A-Za-z0-9_]{0,47}$") or unique.has(name): return {}
        unique[name] = true
    if not value.has("preview"): return {"parts": parts}
    var preview: Variant = value.preview
    if not preview is Dictionary or preview.size() != 2 or not unique.has(preview.get("parent")) \
            or not _local_path(preview.get("path")) or preview.path.is_empty(): return {}
    return {"parts": parts, "preview": preview}


static func _compatibility_error(api: Variant, minimum: Variant) -> String:
    if not (api is int or api is float) or api != API:
        return L10n.text("This plugin requires a different Nooken plugin API.")
    return Release.minimum_error(minimum)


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


static func _local_ui(raw: Variant, has_status: bool) -> Dictionary:
    if not raw is Dictionary or raw.keys().any(func(key): return key not in ["entry", "views", "images", "action", "widget"]):
        return {}
    var views: Variant = raw.get("views")
    var images: Variant = raw.get("images", {})
    var entry: Variant = raw.get("entry")
    var action: Variant = raw.get("action", "")
    if not views is Dictionary or views.is_empty() or views.size() > 8 or not images is Dictionary \
            or images.size() > 8 or not entry is String or not views.has(entry) or not _local_path(action):
        return {}
    var clean_images := {}
    for id: String in images:
        var image: Variant = images[id]
        if not _local_ui_id(id) or not image is Dictionary or not _local_path(image.get("path")) or not image.path:
            return {}
        var caption: Variant = image.get("alt", "")
        if not caption is String or caption.length() > 80: return {}
        clean_images[id] = {"path": image.path, "alt": caption}
    var clean_views := {}
    for id: String in views:
        var view: Variant = views[id]
        if not _local_ui_id(id) or not view is Dictionary: return {}
        var title: Variant = view.get("title")
        var data: Variant = view.get("data", "")
        var image: Variant = view.get("image", "")
        var refresh: Variant = view.get("refresh", 0)
        if not title is String or title.is_empty() or title.length() > 60 or not _local_path(data) \
                or not image is String or (image and not images.has(image)) or (not data and not image) \
                or not (refresh is int or refresh is float) or not is_finite(refresh) \
                or (refresh != 0 and (refresh < .2 or refresh > 60.)):
            return {}
        clean_views[id] = {"title": title, "data": data, "image": image, "refresh": float(refresh)}
        if view.has("model"):
            if not _local_path(view.model) or not view.model or not image or data or refresh != 0: return {}
            clean_views[id].model = view.model
    var result := {"views": clean_views, "entry": entry, "images": clean_images, "action": action}
    if raw.has("widget"):
        var widget: Variant = raw.widget
        if not has_status or not widget is Dictionary: return {}
        var title: Variant = widget.get("title")
        var shortcut: Variant = widget.get("shortcut", "")
        var icon: Variant = widget.get("icon", "eye")
        var image: Variant = widget.get("image", "")
        if not image is String or (image and not clean_images.has(image)): return {}
        if not title is String or title.is_empty() or title.length() > 60 or not shortcut is String \
                or (shortcut and not views.has(shortcut)) or not icon is String or not _local_ui_id(icon):
            return {}
        result.widget = {"title": title, "shortcut": shortcut, "icon": icon, "image": image}
    return result


static func _local_ui_id(id: String) -> bool:
    return _matches(id, "^[a-z][a-z0-9_-]{0,31}\\z")


static func _reference(value: Variant, extension: String, files: Dictionary, full: bool, optional := false) -> bool:
    return value is String and ((optional and value.is_empty()) or (value.length() <= 180 and value.ends_with(extension) and (not full or files.has(value))))


static func _matches(value: String, pattern: String) -> bool:
    var regex := RegEx.create_from_string(pattern)
    return regex.search(value) != null
