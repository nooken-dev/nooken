extends RefCounted

const U := preload("res://ui/paint.gd")
const WARNING := &"settings.warning_text"
const REMOVE_FILL := &"settings.destructive_fill"

var _options
var _manager
var _scroll: ScrollContainer
var _list: VBoxContainer
var _feedback: Label
var _install_button: Button
var _removing := ""


func setup(options) -> void:
    _options = options


func draw(_args: Dictionary) -> void:
    _manager = _options.app.plugins
    if not _manager.changed.is_connected(_refresh):
        _manager.changed.connect(_refresh, CONNECT_DEFERRED)
    var box: VBoxContainer = _options._page("Plugins", "Enable or disable plugins while you play.", "settings", 800, 528)
    _scroll = U.scroll(box, 332)
    _scroll.name = "InstalledPlugins"
    _list = U.stretch(U.col(_scroll, U.SM)) as VBoxContainer
    _feedback = U.wrap(U.txt(box, "", U.CAPTION, U.SOFT))
    _feedback.name = "PluginFeedback"
    _feedback.hide()
    var actions := U.row(box, U.GAP)
    _install_button = U.button(actions, "Install from ZIP…", _pick_package, U.MINT, U.PINE, "download", U.TOOL)
    _install_button.name = "InstallPlugin"
    U.gap(actions)
    U.button(actions, "Done", _options.app.back, U.PINE, U.WHITE, "check", U.TOOL).name = "DonePlugins"
    _refresh()


func leave() -> void:
    if is_instance_valid(_manager) and _manager.changed.is_connected(_refresh):
        _manager.changed.disconnect(_refresh)
    _manager = null
    _scroll = null
    _list = null
    _feedback = null
    _install_button = null
    _removing = ""


func cancel_prompt() -> bool:
    if _removing.is_empty(): return false
    var id := _removing
    _removing = ""
    _refresh(id, &"RemovePlugin")
    return true


func _refresh(focus_id := "", focus_action := &"") -> void:
    if not is_instance_valid(_list) or not _list.is_inside_tree(): return
    var focused := _list.get_viewport().gui_get_focus_owner()
    if focus_action == &"" and focused and _list.is_ancestor_of(focused):
        focus_id = focused.get_meta(&"plugin_id", "")
        focus_action = focused.name
    var position := _scroll.scroll_vertical
    U.clear(_list)
    var entries: Array[Dictionary] = _manager.list_plugins()
    if entries.is_empty():
        U.txt(U.sheet(_list, U.WHITE, U.R_CONTROL, U.LG, U.MD), "No plugins installed.", U.SMALL, U.SOFT)
    var selected: Control
    for entry in entries:
        var row := _entry(entry)
        if entry.id == focus_id:
            selected = row.find_child(focus_action, true, false) as Control
    _scroll.set_deferred(&"scroll_vertical", position)
    if focus_action != &"":
        if not selected: selected = _install_button
        selected.grab_focus.call_deferred()


func _entry(entry: Dictionary) -> Control:
    var id: String = entry.id
    var title: String = entry.name
    var panel := U.sheet(_list, U.WHITE, U.R_CONTROL, U.LG, U.MD)
    panel.name = "Plugin_" + id.validate_node_name()
    var content := U.col(panel, U.XS)
    var header := U.row(content)
    var names := U.stretch(U.col(header, U.HAIR))
    U.trim(U.txt(names, title, U.LEAD, U.INK, U.HEAVY))
    var origin := "Built in" if entry.bundled else "Installed"
    U.trim(U.txt(names, "%s · %s" % [origin, entry.version], U.CAPTION, U.SOFT, U.REGULAR))
    var status := "Enabled" if entry.active else ("Inactive" if entry.enabled else "Disabled")
    U.badge(header, status, U.MINT if entry.active else U.FOG, U.PINE if entry.active else U.INK, U.CAPTION)
    if id == _removing:
        _remove_prompt(content, id, title)
        return panel
    var change := "Disable" if entry.enabled else "Enable"
    var toggle := U.button(header, change, _toggle.bind(id, not entry.enabled),
        U.FOG if entry.enabled else U.PINE, U.INK if entry.enabled else U.WHITE, "", U.COMPACT)
    toggle.name = "TogglePlugin"
    toggle.accessibility_name = "%s %s" % [change, title]
    toggle.set_meta(&"plugin_id", id)
    if not entry.bundled:
        var remove := U.round_btn(header, "trash", "Remove " + title, _ask_remove.bind(id), U.TOOL, U.FOG, WARNING)
        remove.name = "RemovePlugin"
        remove.accessibility_name = "Remove " + title
        remove.set_meta(&"plugin_id", id)
    var description: String = entry.description
    if not description.is_empty(): U.wrap(U.txt(content, description, U.CAPTION, U.INK, U.REGULAR))
    var permissions := PackedStringArray(entry.permissions)
    if not permissions.is_empty():
        U.wrap(U.txt(content, "Access · " + ", ".join(permissions), U.CAPTION, U.SOFT, U.REGULAR))
    var error: String = entry.error
    if not error.is_empty(): U.wrap(U.txt(content, error, U.CAPTION, WARNING))
    return panel


func _pick_package() -> void:
    _options.app.file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Choose a Puffin Bay plugin package", _install,
        "", PackedStringArray(["*.zip ; Puffin Bay plugin package"]))


func _install(path: String) -> void:
    var error: String = _options.app.plugins.install_package(path)
    _show_result(error, "Plugin package installed.")


func _toggle(id: String, enabled: bool) -> void:
    _show_result(_manager.set_enabled(id, enabled))


func _ask_remove(id: String) -> void:
    _removing = id
    _refresh(id, &"CancelPluginRemoval")


func _remove_prompt(content: VBoxContainer, id: String, title: String) -> void:
    var row := U.row(content, U.SM)
    U.wrap(U.txt(row, "Remove %s?" % title, U.SMALL))
    var cancel := U.button(row, "Cancel", cancel_prompt, U.FOG, U.INK, "", U.COMPACT)
    cancel.name = "CancelPluginRemoval"
    cancel.set_meta(&"plugin_id", id)
    var remove := U.button(row, "Remove plugin", _remove.bind(id), REMOVE_FILL, U.WHITE, "trash", U.COMPACT)
    remove.name = "ConfirmPluginRemoval"
    remove.set_meta(&"plugin_id", id)


func _remove(id: String) -> void:
    if id != _removing: return
    var error: String = _manager.remove_plugin(id)
    if error.is_empty(): _removing = ""
    _show_result(error, "Plugin removed.")


func _show_result(error: String, success := "") -> void:
    if not is_instance_valid(_feedback) or not _feedback.is_inside_tree(): return
    U.font_color(_feedback, U.SOFT if error.is_empty() else WARNING)
    _feedback.text = success if error.is_empty() else error
    _feedback.visible = not _feedback.text.is_empty()
