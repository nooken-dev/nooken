extends RefCounted
## The guide and explicitly selected QA cases use the real add-on importer.

const U := preload("res://ui/paint.gd")
const Package := preload("res://plugins/host/package.gd")
const NOTES := "example.harbor-notes"
const COLORS := "example.harbor-colors"
const PAINT := "example.harbor-paint"
const NEUTRAL_UI := "milewski.neutral-ui"
const ROBOT := "example.harbor-robot"
const ARCHIVES := {
    NOTES: {"path": "res://assets/art/samples/addons/harbor-notes.zip", "title": "Harbor Notes", "button": "InstallHarborNotesZip",
        "digest": "04eabd6fdffb2d1d6baf9a1dcb97c24381b5bf615cab15d781ca48eb199b7d8f"},
    COLORS: {"path": "res://assets/art/samples/addons/harbor-colors.zip", "title": "Harbor Colors", "button": "InstallHarborColorsZip",
        "digest": "5c3ff11ade734649b21a775a4d8398013d7bdedad5f125b7cc48db964a8dd536"},
    PAINT: {"path": "res://assets/art/samples/addons/harbor-paint.zip", "title": "Harbor Paint", "button": "InstallHarborPaintZip",
        "digest": "991ae168ff4b4699c6dd0dbda3e50d6be754fccfbefe7e07f43d19de9a400aa3"},
    NEUTRAL_UI: {"path": "res://assets/art/samples/addons/neutral-theme.zip", "title": "Neutral UI", "button": "InstallNeutralUiZip",
        "digest": "2941220a0dba42f3639e4affe6df6ec9339056a729b278943f055f55d6acbb67"},
    ROBOT: {"path": "res://assets/art/samples/addons/harbor-robot.zip", "title": "Harbor Robot", "button": "InstallHarborRobotZip",
        "digest": "d52f42b87701861c1c4d53682a65f923e49b218487650492e8135cf6fa22f57b"},
}
const VIEWER := "sample-letter"
const PICKER := "addon_demo_packages"
const LETTER := "gift_letter"

var _game
var _manager
var _pick := Callable()
var _letter_asset := ""


class SampleArchive extends RefCounted:
    func read_package(bytes: PackedByteArray, manifest_only: bool) -> Dictionary:
        for entry: Dictionary in ARCHIVES.values():
            if bytes != Package.bytes_at(entry.path) or FileAccess.get_sha256(entry.path) != entry.digest:
                continue
            var archive := ZIPReader.new()
            if archive.open(entry.path) != OK: break
            var files := {}
            for path: String in archive.get_files():
                if not manifest_only or path == "plugin.json": files[path] = archive.read_file(path)
            archive.close()
            if files.has("plugin.json"): return {"files": files}
            break
        return {"error": "Choose one of the guide’s bundled sample ZIPs."}


# Use the same optional widget rows and ordering for both pixel capture hosts.
# Normal launches, including interactive Web previews, keep the user's choices.
static func enable_capture_widgets(manager: Node) -> String:
    for id in ["puffin.snapmaker", "puffin.tailscale"]:
        if manager.list_plugins().any(func(entry): return entry.id == id and not entry.enabled):
            var problem: String = manager.set_enabled(id,true)
            if problem: return problem
    return ""


func attach(game: Node) -> String:
    if game.qa_path.is_empty(): return "The bundled add-on chooser requires a sample profile."
    _game = game
    _manager = game.plugins
    if OS.has_feature("web") and not _manager.use_offline_sample_archive(SampleArchive.new()):
        return "The bundled ZIP reader is unavailable."
    _letter_asset = _game.db.objects.get(LETTER, {}).get("asset", "")
    _game.pages[PICKER] = _draw_picker
    _game.modules.options.plugin_settings.sample_package_picker = _choose_zip
    _game.modules.options.plugin_settings.sample_catalog = preload("res://qa/fixtures/plugin_catalog.gd").get_page
    _game.screen_change.connect(_leave_picker)
    _manager.changed.connect(_sync_viewer)
    _sync_viewer()
    return ""


func detach() -> void:
    _game.pages.erase(PICKER)
    _game.modules.options.plugin_settings.sample_package_picker = Callable()
    _game.modules.options.plugin_settings.sample_catalog = Callable()
    _game.screen_change.disconnect(_leave_picker)
    _manager.changed.disconnect(_sync_viewer)
    _pick = Callable()


func reset() -> String:
    _pick = Callable()
    for id: String in ARCHIVES:
        if _manager.installed_package_digest(id) != ARCHIVES[id].digest: continue
        var issue: String = _manager.remove_plugin(id)
        if issue: return issue
    return ""


func prepare(state: String) -> String:
    # Both capture drivers require an explicit case argument to seed approvals.
    if state == "clean": return ""
    if state == "character":
        var problem: String = _manager.install_package(ARCHIVES[ROBOT].path)
        return problem if problem else _manager.set_enabled(ROBOT, true)
    if state not in ["enabled", "theme"]: return "Unknown sample add-on state."
    var issue: String = _manager.install_package(ARCHIVES[NOTES].path)
    if issue: return issue
    issue = _manager.set_enabled(NOTES, true)
    if issue or state != "theme": return issue
    issue = _manager.install_package(ARCHIVES[COLORS].path)
    if issue: return issue
    return _manager.set_enabled(COLORS, true)


func _choose_zip(on_selected: Callable) -> void:
    _pick = on_selected
    _game.open(PICKER)


func _draw_picker(_args: Dictionary) -> void:
    if not _pick.is_valid():
        _game.back.call_deferred()
        return
    var box: VBoxContainer = _game.modules.options._page("Choose a sample ZIP", "", "settings",
        U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT), true)
    U.wrap(U.txt(box, "Install a bundled sample, then review it in Plugins and choose whether to enable it.", U.BODY, U.SOFT))
    for entry: Dictionary in ARCHIVES.values():
        U.button(box, entry.title + " ZIP", _select.bind(entry.path), U.FACE, U.INK, "folder").name = entry.button
    U.button(box, "Cancel", _game.back, U.FACE, U.INK, "close").name = "CancelSampleZip"


func _leave_picker(previous: String, _next: String) -> void:
    if previous == PICKER: _pick = Callable()


func _select(path: String) -> void:
    var on_selected := _pick
    _game.back()
    if on_selected.is_valid(): on_selected.call_deferred(path)


func _sync_viewer() -> void:
    if _letter_asset.is_empty() or _manager.installed_package_digest(NOTES) != ARCHIVES[NOTES].digest: return
    for entry: Dictionary in _manager.content_plugins():
        if entry.id == NOTES:
            _manager.file_viewers.register(NOTES, VIEWER, "Read sample letter", ["txt"], "plugin_file_viewer",
                "file", _read_letter, _letter_asset)
            return


func _read_letter(item: Dictionary, receive: Callable) -> void:
    if item.get("id") != LETTER or item.get("asset") != _letter_asset:
        receive.call({"error": "Choose the guide’s bundled Letter from Pip."})
        return
    _game.service.request("read", {"asset": item.asset}, func(reply: Dictionary):
        if reply.has("error"):
            receive.call(reply)
        else:
            receive.call({"title": "A note from Pip", "text": reply.get("text", "")}))
