extends Node
## Owns enablement, contributions, and the boundary between packages and the game.
signal changed
signal companion_status_changed

const U := preload("res://ui/paint.gd")
const Package := preload("res://plugins/host/package.gd")
const InstallRequests := preload("res://plugins/host/install_requests.gd")
const LocationPackage := preload("res://plugins/host/location/package_location.gd")
const LocationProvider := preload("res://plugins/host/location/provider.gd")
const Assets := preload("res://plugins/host/assets.gd")
const Content := preload("res://plugins/host/content.gd")
const LocalPanel := preload("res://plugins/host/local_panel.gd")
const LocalWidget := preload("res://plugins/host/local_widget.gd")
const FileViewers := preload("res://plugins/host/file_viewers.gd")
const PlayerCharacters := preload("res://plugins/host/player_characters.gd")
const NativePackage := preload("res://plugins/host/native_package.gd")
const Optional := preload("res://plugins/host/optional.gd")
const LocalService := preload("res://plugins/host/local_service.gd")
const LiveFeed := preload("res://plugins/host/live_feed.gd")
const Companions := preload("res://plugins/host/managed_companions.gd")
const Visitors := preload("res://plugins/host/visitors.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const Release := preload("res://runtime/release_version.gd")
const Platform := preload("res://desktop/platform.gd")
const CHRISTMAS := "nooken.christmas"
const WATCH := "nooken.watch"
const VISOR := "nooken.visor"
const BUNDLED_RELEASES := {
    "watch": {"version": "1.0.1", "min_game_version": "0.1.0-beta"},
    "visor": {"version": "1.0.1", "min_game_version": "0.1.0-beta"},
}
const RETIRED_PACKAGES := ["example.breakwater", "nooken.home_assistant", "nooken.star_chime"]
const FILE_PREFIX := "plugin-"
const MAX_QUEUED := 48
const MAX_IN_FLIGHT := 4
const STATUS_LIMIT := 4
const INTERVAL_SECONDS := 2.0

var _app
var install_requests: InstallRequests
var player_characters := PlayerCharacters.new()
var _archive: RefCounted
var _runner: RefCounted
var _content := Content.new()
var _local_service := LocalService.new()
var _live_feed := LiveFeed.new()
var _live_timer := Timer.new()
var _companions = Companions.new()
var _companion_pending: Dictionary[String, int] = {}
var _companion_ticket := 0
var _visitors := Visitors.new()
var file_viewers := FileViewers.new()
var _timer := Timer.new()
var _records: Dictionary[String, Dictionary] = {}
var _active: Dictionary[String, Dictionary] = {}
var _hooks: Dictionary[StringName, Array] = {}
var _item_views: Dictionary[String, Dictionary] = {}
var _metrics_users := {}
var _qa_metrics_source: RefCounted
var _jobs: Array[Dictionary] = []
var _requests: Dictionary[int, Dictionary] = {}
var _sequence := 0
var _running := false
var _stopping := false
var _status_stack: VBoxContainer
var _status_labels: Dictionary[String, Label] = {}


static func bundled_definitions() -> Dictionary[String, Dictionary]:
    var records: Dictionary[String, Dictionary] = {}
    records[WATCH] = {"manifest": BUNDLED_RELEASES.watch.merged({"id": WATCH, "name": "Nooken Watch",
        "description": L10n.text("Wear a watch that shows your CPU, memory, and free disk space."),
        "permissions": ["system_metrics"]}), "bundled": true,
        "script": preload("res://plugins/bundled/watch/watch.gd"), "badge": "watch",
        "default_enabled": U.Config.flag("plugins", "watch_enabled", true)}
    records[VISOR] = {"manifest": BUNDLED_RELEASES.visor.merged({"id": VISOR, "name": "VR Headset",
        "description": L10n.text("Wear the headset to see, use, and arrange live app screens on the island."),
        "permissions": []}), "bundled": true,
        "script": preload("res://plugins/bundled/visor/headset.gd"), "badge": "visor",
        "default_enabled": U.Config.flag("plugins", "visor_enabled", true)}
    for record: Dictionary in records.values():
        record.error = Release.minimum_error(record.manifest.min_game_version)
        record.blocked = not record.error.is_empty()
    for name: String in Optional.names():
        var record := Optional.definition(name)
        if record.is_empty(): continue
        records[record.manifest.id] = record
    return records


func setup(controller) -> void:
    _app = controller
    add_child(_companions)
    _companions.setup(_app)
    _companions.status_changed.connect(companion_status_changed.emit)
    if ClassDB.class_exists("NookenPluginArchive"):
        _archive = ClassDB.instantiate("NookenPluginArchive")
    _records = bundled_definitions()
    _discover_bundled_packages()
    for id: String in _records:
        if _records[id].get("blocked", false): continue
        for kind: String in _records[id].manifest.get("build_items", []):
            if _app.catalog.has(kind): _app.catalog[kind].plugin = id
    _apply_startup_choices()
    _discover()
    if _archive:
        DirAccess.make_dir_recursive_absolute(Platform.host_path(plugin_uploads_directory()))
    add_child(_content)
    _content.setup(_app, self)
    _app.pages["plugin_window"] = _draw_local_view
    _app.pages["plugin_window_detail"] = _draw_local_view
    _visitors.app = _app
    add_child(_local_service)
    _local_service.response.connect(_local_response)
    add_child(_live_feed)
    add_child(_live_timer)
    _live_timer.ignore_time_scale = true
    _live_timer.wait_time = .25
    _live_timer.timeout.connect(_poll_live_models)
    add_child(file_viewers)
    file_viewers.setup(_app, self)
    add_child(_timer)
    _timer.ignore_time_scale = true
    _timer.wait_time = INTERVAL_SECONDS
    _timer.timeout.connect(_on_interval)
    _app.started.connect(_on_started)
    _app.item_used.connect(_on_item_used)
    _app.stage.area_changed.connect(_on_area_changed)
    _app.stage.footpath.walking_path_drawn.connect(_on_walking_path_drawn)
    set_process(false)
    for id: String in _records:
        if _enabled(id):
            _records[id].error = _activate(id)
    player_characters.setup(_app)


func plugins_directory() -> String:
    return _app.db.root.path_join("Plugins")


func plugin_uploads_directory() -> String:
    return plugins_directory().path_join("Incoming")


func list_plugins() -> Array[Dictionary]:
    var entries: Array[Dictionary] = []
    for id: String in _records:
        var record := _records[id]
        var manifest: Dictionary = record.manifest
        # Bundled ZIPs use the manifest's translation context, just like installed copies.
        var source_extension: bool = record.bundled and not record.has("package_path") and not id.begins_with(Optional.LOCAL_PREFIX)
        var name := L10n.text(manifest.name) if source_extension else Package.localized(manifest, manifest.name, 60)
        var description := L10n.text(manifest.description) if source_extension else Package.localized(manifest, manifest.description)
        var has_interface: bool = not manifest.get("host_theme", {}).get("interface", {}).is_empty()
        entries.append({"id": id, "name": name, "version": manifest.version, "badge": record.get("badge", "group"),
            "min_game_version": manifest.get("min_game_version", ""), "blocked": record.get("blocked", false),
            "description": description, "bundled": record.bundled, "enabled": _enabled(id),
            "active": _active.has(id), "error": record.error, "permissions": Package.access(manifest, Optional.PERMISSIONS),
            "has_interface": has_interface, "setup": manifest.get("setup", {})})
    return entries


# Keep the name players saw on the package searchable after a language change.
func directory_keywords(id: String) -> String:
    return id + " " + _records[id].manifest.name


func package_icon(id: String) -> Texture2D:
    var record: Dictionary = _records.get(id, {})
    var path: String = record.get("manifest", {}).get("icon", "")
    if path.is_empty() or record.get("blocked", false): return null
    if not record.has("icon"):
        var icon := Assets.icon(asset_bytes(id, path))
        if not icon and _archive and not _active.has(id):
            var bytes := Package.bytes_at(record.get("package_path", _path(id)))
            if not bytes.is_empty() and _digest(bytes) == record.digest:
                var result: Dictionary = _archive.read_package(bytes, false)
                icon = Assets.icon(result.get("files", {}).get(path, PackedByteArray()))
        record.icon = icon
    return record.icon


func settings_sections(id := "") -> Array:
    if id:
        var record: Dictionary = _records.get(id, {})
        return [] if record.get("blocked", false) else record.get("manifest", {}).get("settings_sections", [])
    var sections := []
    for record: Dictionary in _records.values():
        if record.bundled and not record.get("blocked", false):
            sections.append_array(record.manifest.get("settings_sections", []))
    return sections


func content_plugins() -> Array[Dictionary]:
    var entries: Array[Dictionary] = []
    for id: String in _active:
        if not _records[id].bundled:
            entries.append(Package.display_manifest(_records[id].manifest))
    return entries


func draw_plugin_actions(parent: Control, id: String) -> void:
    if _active.has(id) and not _records[id].bundled:
        _content.draw_actions(parent, Package.display_manifest(_records[id].manifest))


func has_plugin_actions(id: String) -> bool:
    var manifest: Dictionary = _records[id].manifest
    return Content.GROUPS.keys().any(func(group: String): return not manifest[group].is_empty())


func asset_bytes(id: String, path: String) -> PackedByteArray:
    var files: Dictionary = _active.get(id, {}).get("files", {})
    return files.get(path, PackedByteArray())


func run_command(id: String, command: String) -> String:
    if not _active.has(id) or _records[id].bundled:
        return L10n.text("Enable this plugin before running its commands.")
    for entry: Dictionary in _records[id].manifest.commands:
        if entry.id == command:
            return "" if _enqueue(id, "command", {"command": command}) else L10n.text("The plugin is busy. Try again shortly.")
    return L10n.text("This plugin has no such command.")


func installed_package_digest(id: String) -> String:
    return _records.get(id, {}).get("digest", "")


## Only trusted build manifests can associate a repository with a built-in extension.
func catalog_plugin(item: Dictionary) -> Dictionary:
    var local := {}
    for entry: Dictionary in list_plugins():
        if not entry.bundled:
            if entry.id == item.manifest_id: local = entry
            continue
        if item.type == "zip" and _records[entry.id].has("package_path") and entry.id == item.manifest_id:
            return entry
        if item.type == "source" and entry.id == "nooken." + item.slug and entry.id == item.manifest_id \
                and item.source_url == "https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/" + item.slug:
            return entry
    return local


func install_download(bytes: PackedByteArray, item: Dictionary, previous: String, reviewed := {}) -> String:
    return install_prepared(prepare_download(bytes, item, previous, reviewed))


func prepare_download(bytes: PackedByteArray, item: Dictionary, previous: String, reviewed := {}) -> Dictionary:
    var data := _inspect_package(bytes, reviewed)
    if data.has("error"): return data
    var id: String = data.manifest.id
    if id != item.manifest_id or data.manifest.version != item.version:
        return {"error": L10n.text("The ZIP doesn’t match the plugin ID and version in the catalog.")}
    if _records.get(id, {}).get("bundled", false) or installed_package_digest(id) != previous:
        return {"error": L10n.text("The installed plugin changed. Review it again.")}
    return _prepare_install(data, previous)


func install_package(path: String) -> String:
    return install_prepared(prepare_package(path))


func prepare_package(path: String) -> Dictionary:
    var data := _read_package(path)
    if data.has("error"): return data
    return _prepare_install(data, installed_package_digest(data.manifest.id))


func _prepare_install(data: Dictionary, previous: String) -> Dictionary:
    if previous == data.digest: return {"error": L10n.text("This package is already installed.")}
    data.previous = previous
    if data.manifest.setup.has("companion"): data.companion = _describe_companion(data.manifest)
    return data


func install_prepared(data: Dictionary) -> String:
    if data.has("error"): return data.error
    if data.has("companion"): return L10n.text("Review the managed companion in Plugins to install this ZIP.")
    return _commit_install(data)


func _commit_install(data: Dictionary) -> String:
    if installed_package_digest(data.manifest.id) != data.previous:
        return L10n.text("The installed plugin changed. Review it again.")
    return _install_package(data)


func install_with_companion(data: Dictionary, completed: Callable) -> void:
    var id: String = data.manifest.id
    if installed_package_digest(id) != data.previous:
        completed.call(L10n.text("The installed plugin changed. Review it again."))
        return
    _provision_companion(data.manifest, data.digest,
        func(error: String):
            var problem := error if error else _commit_install(data)
            if completed.is_valid(): completed.call(problem))


func companion_status(id: String) -> Dictionary:
    var record: Dictionary = _records.get(id, {})
    var companion: String = record.get("manifest", {}).get("setup", {}).get("companion", "")
    if not companion: return {}
    var description := _describe_companion(record.manifest)
    if description.get("error", ""): return description.merged({"state": "unsupported"})
    return description.merged(_companions.status(id, companion, record.digest), true)


func repair_companion(id: String, previous: String, completed: Callable) -> void:
    var record: Dictionary = _records.get(id, {})
    if record.is_empty() or record.digest != previous:
        completed.call(L10n.text("The installed plugin changed. Review it again."))
        return
    _provision_companion(record.manifest, previous, func(error: String):
        if not error and installed_package_digest(id) != previous:
            error = L10n.text("The installed plugin changed. Review it again.")
        if not error and _enabled(id):
            error = _companions.start(id, record.manifest.setup.companion, previous) if _active.has(id) else set_enabled(id, true)
        if completed.is_valid(): completed.call(error))


func _describe_companion(manifest: Dictionary) -> Dictionary:
    var description: Dictionary = _companions.describe(manifest.id, manifest.setup.companion)
    if not description.get("error", "") and description.get("origin", "") != manifest.local_service.origin:
        return {"error": L10n.text("The plugin’s local endpoint does not match its managed companion.")}
    return description


func _provision_companion(manifest: Dictionary, digest: String, completed: Callable) -> void:
    var id: String = manifest.id
    if _companion_pending.has(id):
        completed.call(L10n.text("The managed companion is already being prepared."))
        return
    var problem: String = _describe_companion(manifest).get("error", "")
    if problem:
        completed.call(problem)
        return
    _companion_ticket += 1
    var ticket := _companion_ticket
    _companion_pending[id] = ticket
    _companions.provision(id, manifest.setup.companion, digest, func(error: String):
        if _companion_pending.get(id) != ticket: return
        _companion_pending.erase(id)
        completed.call(error))


func cancel_companion_install(id: String) -> void:
    if not _companion_pending.erase(id): return
    if _companions.has_method("cancel_provision"): _companions.cancel_provision(id)


func _read_package(path: String) -> Dictionary:
    return _inspect_package(Package.bytes_at(path))


func _inspect_package(bytes: PackedByteArray, reviewed := {}) -> Dictionary:
    var data := Package.read(bytes, _archive, true, reviewed)
    var manifest: Dictionary = data.get("manifest", {})
    if manifest.get("id") in RETIRED_PACKAGES:
        return {"error": L10n.text("This plugin has been retired.")}
    if data.has("error"): return data
    var location_error := LocationPackage.catalog_error(manifest.location, _app.catalog)
    if location_error: return {"error": location_error}
    var problem := U.Palette.host_theme_contrast_error(manifest.host_theme.get("colors", {}))
    if problem: return {"error": problem}
    problem = Assets.validate(manifest, data.files, true)
    if problem: return {"error": problem}
    var prepared := Content.prepare_build_objects(manifest, data.files)
    if prepared.has("error"): return prepared
    data.bytes = bytes
    data.digest = _digest(bytes)
    return data


func _install_package(data: Dictionary) -> String:
    var id: String = data.manifest.id
    if _records.get(id, {}).get("bundled", false):
        return L10n.text("This plugin is already included in this build.")
    if _location_busy(id): return _location_busy_message()
    if DirAccess.make_dir_recursive_absolute(plugins_directory()) != OK:
        return L10n.text("Could not open the profile’s Plugins folder.")
    var destination := _path(id)
    var temporary := destination + ".pending"
    var file := FileAccess.open(temporary, FileAccess.WRITE)
    if not file:
        return L10n.text("Could not write the plugin package.")
    var stored := file.store_buffer(data.bytes)
    file.close()
    if not stored:
        DirAccess.remove_absolute(temporary)
        return L10n.text("Could not write the plugin package.")
    var previous: Variant = _choices().get(id)
    if previous != null and not _save_choice(id, null):
        DirAccess.remove_absolute(temporary)
        return L10n.text("Could not clear the previous package’s approval.")
    if DirAccess.rename_absolute(temporary, destination) != OK:
        DirAccess.remove_absolute(temporary)
        if previous != null: _save_choice(id, previous)
        return L10n.text("Could not install the plugin package.")
    # Approval is tied to the package bytes. A replacement starts disabled.
    _deactivate(id)
    var icon := Assets.icon(data.files.get(data.manifest.icon, PackedByteArray()))
    _records[id] = {"manifest": data.manifest, "bundled": false, "digest": data.digest, "error": "", "icon": icon}
    changed.emit()
    return ""


func agent_packages() -> Array[Dictionary]:
    var entries := list_plugins()
    for entry: Dictionary in entries:
        var record := _records[entry.id]
        if entry.error: entry.runtime_error = entry.error
        entry.erase("error")
        if entry.bundled: continue
        entry.digest = record.get("digest", "")
        entry.commands = record.manifest.get("commands", []).map(
            func(command: Dictionary): return {"id": command.id, "name": command.name})
    return entries


func agent_install_package(filename: String, expected: String, replaces: String, enable: bool) -> Dictionary:
    var base := DirAccess.open(Platform.host_path(plugins_directory()))
    var staging := DirAccess.open(Platform.host_path(plugin_uploads_directory()))
    if not base or base.is_link("Incoming") or not staging or staging.is_link(filename):
        return {"error": L10n.text("Put a regular ZIP file in the profile’s Plugins/Incoming folder.")}
    var data := _read_package(staging.get_current_dir().path_join(filename))
    if data.has("error"): return data
    var manifest: Dictionary = data.manifest
    var id: String = manifest.id
    var previous: Dictionary = _records.get(id, {})
    var current: String = previous.get("digest", "")
    var companion: String = manifest.setup.get("companion", "")
    var review: bool = manifest.get("native", false) or not manifest.permissions.is_empty() or not companion.is_empty()
    var result := {"id": id, "name": manifest.name, "version": manifest.version, "digest": data.digest,
        "min_game_version": manifest.min_game_version,
        "permissions": manifest.permissions, "requires_review": review,
        "installed_version": previous.get("manifest", {}).get("version", ""), "installed_digest": current}
    if expected.is_empty(): return result
    if companion:
        return {"error": L10n.text("Review the managed companion in Plugins to install this ZIP.")}
    if expected != data.digest:
        return {"error": L10n.text("The ZIP changed. Inspect it again before installing.")}
    if previous and current != data.digest and (current.is_empty() or current != replaces):
        return {"error": L10n.text("The installed package changed. Inspect it and provide its installed_digest as replaces.")}
    if not previous and replaces:
        return {"error": L10n.text("The package being replaced is no longer installed.")}
    if previous and current != data.digest and manifest.version == previous.manifest.version:
        return {"error": L10n.text("Increase the version in plugin.json before replacing an installed package.")}
    if current != data.digest:
        var problem := _install_package(data)
        if problem: return {"error": problem}
    if enable and not review and not _enabled(id):
        var problem := set_enabled(id, true)
        if problem: result.enable_error = problem
    result.installed = true
    result.active = _active.has(id)
    result.requires_review = review and not result.active
    result.installed_version = manifest.version
    result.installed_digest = data.digest
    return result


func remove_plugin(id: String) -> String:
    if not _records.has(id) or _records[id].bundled:
        return L10n.text("Only installed add-ons can be removed.")
    if _location_busy(id): return _location_busy_message()
    if not _save_choice(id, null):
        return L10n.text("Could not update saved plugin settings.")
    if DirAccess.remove_absolute(_path(id)) != OK:
        _deactivate(id)
        changed.emit()
        return L10n.text("Could not remove the package from the Plugins folder.")
    _deactivate(id)
    _records.erase(id)
    changed.emit()
    return ""


func set_enabled(id: String, enabled: bool) -> String:
    if not _records.has(id):
        return L10n.text("This plugin is no longer installed.")
    if not enabled and _location_busy(id): return _location_busy_message()
    if enabled:
        var problem := _activate(id)
        _records[id].error = problem
        if not problem.is_empty():
            changed.emit()
            return problem
    var choice: Variant = enabled if _records[id].bundled else (_records[id].digest if enabled else null)
    if not _save_choice(id, choice):
        if enabled and not _enabled(id): _deactivate(id)
        changed.emit()
        return L10n.text("Could not save the plugin setting.")
    if not enabled:
        _deactivate(id)
        if not _records[id].get("blocked", false): _records[id].error = ""
    changed.emit()
    return ""


func _location_busy(id: String) -> bool:
    return _app.busy and _active.has(id) and (_active[id].has("location") or _records[id].manifest.get("native", false))


func _location_busy_message() -> String:
    return L10n.text("Wait for the current action to finish before changing this location plugin.")


func plugin(id: String) -> Node:
    var active: Dictionary = _active.get(id, {})
    return active.get("node", active.get("location"))


func add_hook(id: String, hook: StringName, callback: Callable) -> void:
    if not plugin(id): return
    if not _hooks.has(hook): _hooks[hook] = []
    _hooks[hook].append({"id": id, "callback": callback})


func call_hook(hook: StringName, args: Array = []) -> Array:
    if hook == &"warm_graphics":
        for active: Dictionary in _active.values():
            var location: Node = active.get("location")
            if location: location.warm_graphics(args[0])
    var replies := []
    for entry: Dictionary in _hooks.get(hook, []):
        if _active.has(entry.id) and entry.callback.is_valid():
            replies.append(entry.callback.callv(args))
    return replies


func register_page(id: String, page: String, draw: Callable) -> void:
    if not plugin(id) or _app.pages.has(page): return
    _active[id].pages[page] = draw
    _app.pages[page] = draw


func register_item_views(id: String, page: String, labels: Dictionary, icon: String) -> void:
    if not plugin(id) or not _active[id].pages.has(page): return
    for kind: String in labels:
        if not _item_views.has(kind):
            _item_views[kind] = {"plugin": id, "page": page, "label": labels[kind], "icon": icon}


func item_view(kind: String) -> Dictionary:
    return _item_views.get(kind, {})


func object_action(id: String) -> Dictionary:
    var item: Dictionary = _app.db.objects.get(id, {})
    var entry: Dictionary = _app.db.addon_objects.get(item.get("kind", ""), {})
    if entry.get("command", "") and not item.holder and not item.get("packed", false) and _active.has(entry.plugin):
        var manifest: Dictionary = _records[entry.plugin].manifest
        for command: Dictionary in manifest.commands:
            if command.id == entry.command:
                var label := Package.localized(manifest, command.name, 60)
                return {"label": label, "world_label": label, "icon": "play", "use": _use_build_object.bind(id)}
    var provider: Variant = _app.db.location_areas.get(item.get("area", ""), {}).get("provider")
    if provider is LocationProvider:
        var action: Dictionary = provider.object_action(id)
        if action: return action
    for action: Dictionary in call_hook(&"object_action", [id]):
        if action: return action
    return {}


func _use_build_object(id: String) -> void:
    var item: Dictionary = _app.db.objects.get(id, {})
    if item.is_empty() or item.holder or item.get("packed", false) or not _app.db.item_available(id): return
    var entry: Dictionary = _app.db.addon_objects.get(item.kind, {})
    if not entry.get("command", ""): return
    var problem := run_command(entry.plugin, entry.command)
    if problem: _app.toast(problem, "help")


func agent_plugins() -> Array:
    return _hooks.get(&"agent_tool", []).map(func(entry: Dictionary): return entry.id)


func register_file_viewer(id: String, viewer: String, label: String, extensions: Array, page: String) -> void:
    if not plugin(id) or not _active[id].pages.has(page): return
    file_viewers.register(id, viewer, label, extensions, page)


func request_file_preview(id: String, data: Dictionary, receive: Callable) -> bool:
    if not _active.has(id) or _records[id].bundled or "file_preview" not in _records[id].manifest.permissions:
        return false
    return _enqueue(id, "file_open", data, receive)


func own(id: String, node: Node) -> void:
    if not plugin(id): return
    var nodes: Array = _active[id].nodes
    if not nodes.has(node): nodes.append(node)


func set_qa_metrics_source(source: RefCounted) -> void:
    if _app.qa_path and _metrics_users.is_empty(): _qa_metrics_source = source


func uses_host_metrics() -> bool:
    return _qa_metrics_source == null


func _metrics_source() -> Object:
    return _app.db.native if uses_host_metrics() else _qa_metrics_source


func metrics_supported() -> bool:
    var source := _metrics_source()
    return source.has_method("system_vitals") and source.has_method("stop_system_vitals")


func system_metrics(id: String) -> Dictionary:
    if not _active.has(id): return {}
    if "system_metrics" not in _records[id].manifest.permissions: return {}
    return _sample_system_metrics(id)


func host_system_metrics(consumer: int) -> Dictionary:
    # Node instance IDs let host screens share the sampler with manifest IDs.
    return _sample_system_metrics(consumer)


func _sample_system_metrics(consumer: Variant) -> Dictionary:
    if _stopping or not metrics_supported(): return {}
    _metrics_users[consumer] = true
    var sample: Variant = JSON.parse_string(_metrics_source().call("system_vitals"))
    return sample if sample is Dictionary else {}


func release_system_metrics(consumer: Variant) -> void:
    if _metrics_users.erase(consumer) and _metrics_users.is_empty() and metrics_supported():
        _metrics_source().call("stop_system_vitals")


func shutdown() -> void:
    _stopping = true
    _timer.stop()
    _live_timer.stop()
    _local_service.shutdown()
    for id: String in _active.keys():
        _deactivate(id)
    if not _metrics_users.is_empty():
        _metrics_users.clear()
        _metrics_source().call("stop_system_vitals")
    if _runner: _runner.shutdown()
    _runner = null
    _jobs.clear()
    _requests.clear()
    set_process(false)


func _discover_bundled_packages() -> void:
    if not _archive: return
    for name: String in Optional.NAMES:
        var path := Optional.ROOT + name + "/package.zip"
        if not FileAccess.file_exists(path): continue
        var bytes := Package.bytes_at(path)
        var data := Package.read(bytes, _archive, false)
        var manifest: Dictionary = data.get("manifest", {})
        if not manifest.has("id") or _records.has(manifest.id): continue
        var error: String = data.get("error", "")
        _records[manifest.id] = {"manifest": manifest, "bundled": true, "package_path": path,
            "digest": _digest(bytes), "error": error, "blocked": not error.is_empty(),
            "badge": "work", "default_enabled": U.Config.flag("plugins", name + "_enabled", false)}


func _discover() -> void:
    if not _archive or not DirAccess.dir_exists_absolute(plugins_directory()): return
    for file: String in DirAccess.get_files_at(plugins_directory()):
        if not file.begins_with(FILE_PREFIX) or not file.ends_with(".zip"): continue
        var id := file.trim_prefix(FILE_PREFIX).trim_suffix(".zip")
        if id in RETIRED_PACKAGES or _records.has(id): continue
        var bytes := Package.bytes_at(plugins_directory().path_join(file))
        var data := Package.read(bytes, _archive, false)
        var manifest: Dictionary = data.get("manifest", {})
        var error: String = data.get("error", "")
        if manifest.get("id") != id:
            manifest = {"id": id, "name": id, "version": "Unknown", "description": "", "permissions": []}
            if error.is_empty(): error = L10n.text("The package ID changed.")
        _records[id] = {"manifest": manifest, "bundled": false, "digest": "" if bytes.is_empty() else _digest(bytes),
            "error": error, "blocked": not error.is_empty()}


func _path(id: String) -> String:
    return plugins_directory().path_join(FILE_PREFIX + id + ".zip")


func _choices() -> Dictionary:
    var saved: Variant = _app.db.settings.get("plugins")
    return saved if saved is Dictionary else {}


func _enabled(id: String) -> bool:
    if _records[id].get("blocked", false): return false
    var choice: Variant = _choices().get(id)
    if _records[id].bundled:
        return choice if choice is bool else _records[id].default_enabled
    var digest: String = _records[id].digest
    return not digest.is_empty() and choice == digest


func _apply_startup_choices() -> void:
    var file := StartupChoices.path(_app.db.root)
    if not FileAccess.file_exists(file): return
    var initial := StartupChoices.read(_app.db.root)
    var next := _choices().duplicate()
    for id in initial:
        if _records.has(id) and initial[id] is bool and not next.has(id):
            next[id] = initial[id]
    if next == _choices() or _save_choices(next):
        DirAccess.remove_absolute(file)


func _save_choice(id: String, choice: Variant) -> bool:
    var next := _choices().duplicate()
    if choice == null: next.erase(id)
    else: next[id] = choice
    return _save_choices(next)


func _save_choices(next: Dictionary) -> bool:
    var before: Variant = _app.db.settings.get("plugins")
    if next == before: return true
    _app.db.settings.plugins = next
    if _app.db.persist("settings", _app.db.settings): return true
    if before == null: _app.db.settings.erase("plugins")
    else: _app.db.settings.plugins = before
    return false


static func _digest(bytes: PackedByteArray) -> String:
    var hash := HashingContext.new()
    hash.start(HashingContext.HASH_SHA256)
    hash.update(bytes)
    return hash.finish().hex_encode()


func _activate_script(id: String, script: GDScript) -> String:
    var instance: Node = script.new()
    _active[id] = {"node": instance, "pages": {}, "nodes": []}
    _app.db.active_plugins[id] = true
    if _records[id].manifest.get("native", false):
        _active[id].translations = L10n.add_messages(_records[id].manifest.translations)
    add_child(instance)
    var problem: Variant = instance.activate(_app, self)
    if problem is String and not problem.is_empty():
        _deactivate(id)
        return problem
    return ""


func _activate(id: String) -> String:
    if _records[id].get("blocked", false): return _records[id].error
    if _active.has(id): return ""
    if _records[id].has("script"):
        return _activate_script(id, _records[id].script)
    var bytes := Package.bytes_at(_records[id].get("package_path", _path(id)))
    var data := Package.read(bytes, _archive, true)
    if data.has("error"): return data.error
    if data.manifest.id != id or _digest(bytes) != _records[id].digest:
        return L10n.text("The package changed on disk. Reinstall it to review the new version.")
    if data.manifest.get("native", false):
        var installed: Dictionary = JSON.parse_string(_app.db.native.install_location_layout(
            data.files["layout.json"].get_string_from_utf8()))
        if installed.has("error"): return installed.error
        var entry := NativePackage.entry(id, _records[id].digest, data.files["native.zip"])
        if entry.has("error"): return entry.error
        _app.catalog.merge(installed)
        U.set_plugin_appearance(id, data.manifest.colors, data.manifest.color_overrides)
        return _activate_script(id, entry.script)
    # Packages installed before animated clips were required can still use the host rig.
    var problem := Assets.validate(data.manifest, data.files)
    if not problem.is_empty(): return problem
    problem = LocationPackage.catalog_error(data.manifest.location, _app.catalog)
    if not problem.is_empty(): return problem
    if data.manifest.wasm and not _open_runner():
        return L10n.text("WebAssembly plugins are unavailable in this build.")
    var build_objects := Content.prepare_build_objects(data.manifest, data.files)
    if build_objects.has("error"): return build_objects.error
    var visitor: Dictionary = data.manifest.visitor
    if not visitor.is_empty():
        problem = _visitors.prepare(id, data.files[visitor.asset])
        if not problem.is_empty(): return problem
    _sequence += 1
    _active[id] = {"files": data.files, "generation": _sequence}
    var manifest: Dictionary = data.manifest
    if manifest.location:
        var provider := LocationProvider.new()
        add_child(provider)
        problem = provider.activate(_app, manifest)
        if problem:
            _active.erase(id)
            provider.queue_free()
            return problem
        _active[id].location = provider
    var companion: String = manifest.setup.get("companion", "")
    if companion:
        problem = _describe_companion(manifest).get("error", "")
        if not problem: problem = _companions.start(id, companion, _records[id].digest)
        if problem:
            _deactivate(id)
            return problem
    _records[id].manifest = manifest
    if manifest.models.any(func(model): return model.has("live")): _active[id].live_models = true
    if build_objects.entries:
        _active[id].build_objects = build_objects.entries.keys()
        _app.object_art_changed(_app.db.publish_addon_objects(build_objects.entries, []))
    for viewer: Dictionary in manifest.viewers:
        var icon := Assets.icon(asset_bytes(id, viewer.icon)) if viewer.icon else null
        file_viewers.register(id, viewer.id, Package.localized(manifest, viewer.name, 60), viewer.extensions, FileViewers.PAGE,
            icon if icon else "eye")
    if manifest.colors or manifest.color_overrides or manifest.host_theme:
        U.set_plugin_appearance(id, manifest.colors, manifest.color_overrides, manifest.host_theme, data.interface_fonts)
    if _running: _start_external(id)
    return ""


func _deactivate(id: String) -> void:
    if not _active.has(id): return
    if _records[id].manifest.get("setup", {}).has("companion"): _companions.stop(id)
    var active := _active[id]
    var location: Node = active.get("location")
    if location:
        location.deactivate()
        location.queue_free()
    file_viewers.forget(id, _stopping)
    var instance: Node = active.get("node")
    if instance:
        _app.db.active_plugins.erase(id)
        instance.deactivate()
        if active.has("translations"):
            L10n.remove_messages(active.translations)
            U.set_plugin_appearance(id, {}, {})
        for hook: StringName in _hooks.keys():
            var remaining: Array = _hooks[hook].filter(func(entry: Dictionary): return entry.id != id)
            if remaining.is_empty(): _hooks.erase(hook)
            else: _hooks[hook] = remaining
        var pages: Dictionary = active.pages
        for kind: String in _item_views.keys():
            if _item_views[kind].plugin == id: _item_views.erase(kind)
        for page: String in pages:
            if _app.pages.get(page) == pages[page]: _app.pages.erase(page)
        for index in range(_app.trail.size() - 1, -1, -1):
            if pages.has(_app.trail[index][0]): _app.trail.remove_at(index)
        if not _stopping and pages.has(_app.mode): _app.back()
        for child: Node in active.nodes:
            if not is_instance_valid(child): continue
            if child.get_parent(): child.get_parent().remove_child(child)
            child.queue_free()
        instance.queue_free()
    else:
        if active.get("live_models", false): _live_feed.reset(id)
        _local_service.forget(id)
        if is_instance_valid(active.get("widget")): active.widget.unmount()
        if active.has("build_objects") and not _stopping:
            _app.object_art_changed(_app.db.publish_addon_objects({}, active.build_objects))
        if _records[id].manifest.get("visitor", {}): _visitors.forget(id)
        _content.forget(id)
        player_characters.forget(id)
        _jobs = _jobs.filter(func(job: Dictionary): return job.plugin != id)
        _clear_status(id)
        var manifest: Dictionary = _records[id].manifest
        if manifest.colors or manifest.color_overrides or manifest.host_theme:
            U.set_plugin_appearance(id, {}, {})
    _active.erase(id)
    if not _stopping and _app.mode in ["plugin_window", "plugin_window_detail"] and _app.args.get("plugin") == id:
        for index in range(_app.trail.size() - 1, -1, -1):
            var entry: Array = _app.trail[index]
            if entry[0] in ["plugin_window", "plugin_window_detail"] and entry[1].get("plugin") == id:
                _app.trail.remove_at(index)
        _app.back()
    release_system_metrics(id)
    _sync_timer()


func _open_runner() -> bool:
    if not _runner and ClassDB.class_exists("NookenPluginRuntime"):
        _runner = ClassDB.instantiate("NookenPluginRuntime")
    return _runner != null


func _on_started() -> void:
    _running = true
    if _app.qa_path.is_empty():
        install_requests = InstallRequests.new()
        add_child(install_requests)
        install_requests.start_listening(_app)
    for id: String in _active:
        if not _records[id].bundled: _start_external(id)


func _start_external(id: String) -> void:
    var manifest: Dictionary = _records[id].manifest
    var ui: Dictionary = manifest.local_service.get("ui", {})
    if ui.has("widget"):
        var widget := LocalWidget.new()
        var title := Package.localized(manifest, ui.widget.title, 60)
        var shortcut: String = ui.widget.shortcut
        var link := _open_local_view.bind(id, shortcut) if shortcut else Callable()
        var label := Package.localized(manifest, ui.views[shortcut].title, 60) if shortcut else ""
        widget.mount(_app.ui.widgets, id, title, package_icon(id), _open_local_view.bind(id, ui.entry),
            link, label, ui.widget.icon, manifest.local_service, _local_ready.bind(id))
        _active[id].widget = widget
    if manifest.wasm: _enqueue(id, "enabled", {})
    if manifest.local_service: _poll_local(id, manifest.local_service)
    _sync_timer()


func _on_item_used(kind: String) -> void:
    _notify_event("item_used", {"kind": kind})


func _on_walking_path_drawn(points: PackedVector2Array) -> void:
    if not _running or _stopping: return
    var samples: Array[Array] = []
    for point: Vector2 in points:
        samples.append([int(point.x), int(point.y)])
    _notify_event("walking_path_drawn", {"points": samples})
    call_hook(&"walking_path_drawn", [points])


func _on_area_changed(previous: String, current: String) -> void:
    _content.area_changed(previous, current)
    # Room IDs can contain player data. Plugins receive the location type.
    _notify_event("area_entered", {"indoors": not _app.db.outdoors(current)})


func _notify_event(event: String, data: Dictionary) -> void:
    if not _running or _stopping: return
    for id: String in _active:
        if not _records[id].bundled and event in _records[id].manifest.events:
            _enqueue(id, event, data)


func _sync_timer() -> void:
    var recurring := false
    var live := false
    for id: String in _active:
        if _records[id].bundled: continue
        var manifest: Dictionary = _records[id].manifest
        if "interval" in manifest.events or manifest.local_service.get("status_path", ""):
            recurring = true
        live = live or _active[id].get("live_models", false)
    if recurring and _running and not _stopping:
        if _timer.is_stopped(): _timer.start()
    else: _timer.stop()
    if live and _running and not _stopping:
        if _live_timer.is_stopped(): _live_timer.start()
    else: _live_timer.stop()


func _on_interval() -> void:
    _notify_event("interval", {})
    if _stopping: return
    for id: String in _active:
        if _records[id].bundled: continue
        var service: Dictionary = _records[id].manifest.local_service
        if service and (not _active[id].get("live_models", false) or not _live_feed.fast(id)):
            _poll_local(id, service)


func _poll_live_models() -> void:
    if _stopping: return
    _live_feed.expire()
    for id: String in _active:
        if _active[id].get("live_models", false) and _live_feed.fast(id):
            _poll_local(id, _records[id].manifest.local_service)


func _local_ready(id: String) -> bool:
    if not _active.has(id) or _stopping: return false
    var record: Dictionary = _records[id]
    var companion: String = record.manifest.get("setup", {}).get("companion", "")
    return not companion or _companions.status(id, companion, record.digest).get("state") == "running"


func _poll_local(id: String, service: Dictionary) -> void:
    if not _local_ready(id):
        var previously_available := _local_service.available(id)
        _local_service.forget(id)
        if _active[id].get("live_models", false): _live_feed.reset(id)
        var widget: LocalWidget = _active[id].get("widget")
        if is_instance_valid(widget): widget.update(null)
        if previously_available: companion_status_changed.emit()
        return
    var maximum := LiveFeed.STATUS_LIMIT if _active[id].get("live_models", false) else LocalService.MAX_BODY
    _local_service.poll_service(id, service, _local_ready.bind(id), maximum)


func _local_response(id: String, body: Variant) -> void:
    if not _running or not _local_ready(id): return
    if _active[id].get("live_models", false):
        body = _live_feed.accept(id, _records[id].manifest, body, _local_ready.bind(id))
        var now := Time.get_ticks_msec()
        if body != null and now - int(_active[id].get("local_delivery", -2000)) < 2000: return
        _active[id].local_delivery = now
    var widget: LocalWidget = _active[id].get("widget")
    if is_instance_valid(widget): widget.update(body)
    _enqueue(id, "local_response", {"body": body})


func _visitor_command(id: String, command: String) -> void:
    var problem := run_command(id, command)
    if not problem.is_empty(): _app.toast(problem, "help")


func _open_local_page(id: String, service: Dictionary) -> void:
    if service.has("ui"):
        _open_local_view(id, service.ui.entry)
        return
    if not _local_window_ready(id): return
    var manifest: Dictionary = _records[id].manifest
    if not manifest.get("setup", {}).is_empty() and not service.status_path.is_empty() and not _local_service.available(id):
        var title := L10n.text("%s settings") % Package.localized(manifest, manifest.name, 60)
        _app.open("plugin_details", {"plugin": id, "title": title})
        _app.toast(L10n.text("Start the plugin’s local companion before opening its dashboard."), "help")
        return
    var workspace = _app.monitors.workspace
    if _app.feeds.nested and is_instance_valid(workspace) and DisplayServer.get_name() != "headless":
        workspace.open_web(workspace.launch_owner(), PackedStringArray([service.origin + service.page_path]), false)
    elif not _app.feeds.nested:
        _app.open("browser", {"url": service.origin + service.page_path})


func _open_local_view(id: String, view: String) -> void:
    if not _active.has(id) or not _local_window_ready(id): return
    var service: Dictionary = _records[id].manifest.local_service
    if not service.get("ui", {}).get("views", {}).has(view): return
    var page := "plugin_window" if view == service.ui.entry else "plugin_window_detail"
    var params := {"plugin": id, "view": view}
    if _app.trail and _app.trail.back()[0] == page and _app.trail.back()[1] == params:
        _app.back()
    else: _app.open(page, params)


func _local_window_ready(id: String) -> bool:
    if _local_ready(id): return true
    var manifest: Dictionary = _records[id].manifest
    var title := L10n.text("%s settings") % Package.localized(manifest, manifest.name, 60)
    _app.open("plugin_details", {"plugin": id, "title": title})
    _app.toast(L10n.text("Check dependency setup for the managed companion."), "help")
    return false


func _draw_local_view(args: Dictionary) -> void:
    var id: String = args.get("plugin", "")
    if not _active.has(id):
        _app.back.call_deferred()
        return
    var manifest: Dictionary = _records[id].manifest
    var service: Dictionary = manifest.local_service
    var view: Dictionary = service.get("ui", {}).get("views", {}).get(args.get("view", ""), {})
    if view.is_empty():
        _app.back.call_deferred()
        return
    var title := Package.localized(manifest, view.title, 60)
    var body: Control = _app.ui.window(title, roundi(U.px(U.BOOK_WIDTH)), 0)
    var panel := LocalPanel.new()
    var generation: int = _active[id].generation
    var approved := func() -> bool:
        return _active.get(id, {}).get("generation") == generation and _app.ui.overlay.is_ancestor_of(panel) and _local_ready(id)
    panel.setup(body, service, view, package_icon(id), func(next: String): _open_local_view(id, next), approved)


func _enqueue(id: String, event: String, data: Dictionary, receive := Callable()) -> bool:
    if event != "walking_path_drawn" and not receive.is_valid():
        for job: Dictionary in _jobs:
            if job.plugin == id and job.event == event and job.data == data:
                return event != "command"
    if _jobs.size() >= MAX_QUEUED and event != "enabled": return false
    _jobs.append({"plugin": id, "event": event, "data": data, "generation": _active[id].generation, "receive": receive})
    set_process(true)
    return true


func _process(_delta: float) -> void:
    # Both admission and game-thread effects are capped per frame.
    for index in 2:
        var reply: String = _runner.poll()
        if reply.is_empty(): break
        _receive(reply)
    for index in mini(2, _jobs.size()):
        if _requests.size() >= MAX_IN_FLIGHT: break
        var job := _jobs.front() as Dictionary
        var id: String = job.plugin
        var manifest: Dictionary = _records[id].manifest
        var event := {"event": job.event, "data": job.data, "api": Package.API}
        if not manifest.translations.is_empty(): event.locale = TranslationServer.get_locale()
        if "system_metrics" in manifest.permissions:
            var readings := system_metrics(id)
            var metrics := {}
            for key: String in ["cpu_percent", "memory_total_bytes", "memory_available_bytes", "disk_total_bytes", "disk_available_bytes"]:
                metrics[key] = readings.get(key)
            event.metrics = metrics
        _sequence += 1
        if not _runner.submit(_sequence, asset_bytes(id, manifest.wasm), JSON.stringify(event)):
            _fault(id, L10n.text("The plugin worker could not accept the event."))
            break
        _requests[_sequence] = job
        _jobs.pop_front()
    if _jobs.is_empty() and _requests.is_empty(): set_process(false)


func _receive(reply: String) -> void:
    var data: Variant = JSON.parse_string(reply)
    if not data is Dictionary or not data.has("id"): return
    var number := int(data.id)
    var job := _requests.get(number, {}) as Dictionary
    _requests.erase(number)
    if job.is_empty(): return
    var id: String = job.plugin
    if _active.get(id, {}).get("generation") != job.generation: return
    if data.has("error"):
        _fault(id, data.error)
        return
    if data.output.is_empty():
        if job.receive.is_valid(): job.receive.call({})
        return
    var output: Variant = JSON.parse_string(data.output)
    if not output is Dictionary:
        _fault(id, L10n.text("The plugin returned an invalid response."))
        return
    if job.receive.is_valid():
        var view: Variant = output.get("preview", {})
        job.receive.call(view if view is Dictionary else {"error": L10n.text("The plugin returned an invalid preview.")})
    var manifest: Dictionary = _records[id].manifest
    var service: Dictionary = manifest.local_service
    if output.get("open_local_page") == true and (service.get("page_path", "") or service.has("ui")) \
            and job.event == "command" and job.data.command == service.command:
        _open_local_page(id, service)
    var visitor: Dictionary = manifest.visitor
    if not visitor.is_empty() and output.has("visitors"):
        var display := visitor.duplicate()
        display.name = Package.localized(manifest, visitor.name, 60)
        for command: Dictionary in manifest.commands:
            if command.id == visitor.command: display.label = Package.localized(manifest, command.name, 60)
        _visitors.update(id, display, output.visitors, _visitor_command.bind(id, visitor.command))
    if output.get("notice") is String:
        var notice := Package.localized(manifest, output.notice, 140).left(140).replace("\n", " ").replace("\r", " ")
        if not notice.is_empty() and (job.event != "local_response" or notice != _active[id].get("local_notice", "")):
            _app.toast(notice, "help")
        if job.event == "local_response": _active[id].local_notice = notice
    elif job.event == "local_response":
        _active[id].erase("local_notice")
    if output.get("status") is String:
        _set_status(id, Package.localized(manifest, output.status, 80).left(80).replace("\n", " ").replace("\r", " "))
    if output.get("sound") is String and output.sound == "star_chime":
        _app.sound.cue("star_chime")


func _fault(id: String, error: String) -> void:
    _deactivate(id)
    _save_choice(id, null)
    _records[id].error = error
    changed.emit()


func _set_status(id: String, text: String) -> void:
    if text.is_empty():
        _clear_status(id)
        return
    if not _status_labels.has(id):
        if _status_labels.size() >= STATUS_LIMIT: return
        if not _status_stack:
            _status_stack = U.col(_app.ui.play_top, U.XS)
            _status_stack.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
            _app.ui.pockets_moved.connect(_place_status)
        var group := "plugins." + id + "."
        var panel := U.sheet(_status_stack, group + "paper", U.R_SMALL, U.GAP, U.XS)
        _status_labels[id] = U.txt(panel, "", U.CAPTION, group + "ink")
    _status_labels[id].text = text
    _place_status()


# Status lines share the top centre with pockets placed at the top and start below them.
func _place_status() -> void:
    U.anchor(_status_stack, Control.PRESET_CENTER_TOP, Vector2.ZERO, Vector2(0, _app.ui.below_top_pockets(74)))


func _clear_status(id: String) -> void:
    if not _status_labels.has(id): return
    var child := _status_labels[id].get_parent()
    _status_stack.remove_child(child)
    child.queue_free()
    _status_labels.erase(id)
