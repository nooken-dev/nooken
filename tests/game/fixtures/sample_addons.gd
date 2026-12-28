extends RefCounted
## The guide and explicitly selected QA cases use the real add-on importer.

const U := preload("res://ui/paint.gd")
const Package := preload("res://plugins/host/package.gd")
const NEUTRAL_UI := "milewski.neutral-ui"
const ARCHIVES := {
    NEUTRAL_UI: {"path": "res://assets/art/samples/addons/neutral-theme.zip", "title": "Neutral UI", "button": "InstallNeutralUiZip",
        "digest": "2941220a0dba42f3639e4affe6df6ec9339056a729b278943f055f55d6acbb67"},
}
const PICKER := "addon_demo_packages"

var _game
var _manager
var _pick := Callable()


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
    for id in ["nooken.snapmaker", "nooken.tailscale"]:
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
    _game.pages[PICKER] = _draw_picker
    _game.modules.options.plugin_settings.sample_package_picker = _choose_zip
    _game.modules.options.plugin_settings.sample_catalog = preload("plugin_catalog.gd").get_page
    _game.screen_change.connect(_leave_picker)
    return ""


func detach() -> void:
    _game.pages.erase(PICKER)
    _game.modules.options.plugin_settings.sample_package_picker = Callable()
    _game.modules.options.plugin_settings.sample_catalog = Callable()
    _game.screen_change.disconnect(_leave_picker)
    _pick = Callable()


func reset() -> String:
    _pick = Callable()
    for id: String in ARCHIVES:
        if _manager.installed_package_digest(id) != ARCHIVES[id].digest: continue
        var issue: String = _manager.remove_plugin(id)
        if issue: return issue
    return ""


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
