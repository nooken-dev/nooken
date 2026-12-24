extends RefCounted

const U := preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const Directory := preload("res://ui/menu_directory.gd")
const Layout := preload("res://ui/menu_layout.gd")
const WARNING := &"settings.warning_text"

var _options
var _manager
var _directory: Directory
var _scroll: ScrollContainer
var _list: VBoxContainer
var _feedback: Label
var _plugin := ""
var _detail_snapshot: Array = []
var _removing := false
var sample_package_picker := Callable()


func setup(options) -> void:
    _options = options
    _options.app.pages["plugin_details"] = details


func draw(params: Dictionary) -> void:
    var box := _book(L10n.text("Plugins")).body
    _directory = Directory.new()
    _directory.setup(box, L10n.text("Find an installed plugin"), params)
    _scroll = _directory.scroll
    _scroll.name = "InstalledPlugins"
    _list = _directory.rows
    _add_feedback(box)
    var actions := Layout.flow(box, U.GAP)
    var install := U.button(actions, L10n.text("Install from ZIP"), _pick_package, U.ACTIVE, U.ACTIVE_INK, "plus")
    install.name = "InstallPlugin"
    _refresh()


func details(params: Dictionary) -> void:
    _plugin = params.get("plugin", "")
    var book := _book(params.get("title", L10n.text("Plugin settings")))
    var box := book.scroll_page()
    _scroll = book.scroll
    _list = U.col(box, U.LG)
    _add_feedback(box)
    _refresh()


func _book(title: String) -> Book:
    _manager = _options.app.plugins
    if not _manager.changed.is_connected(_refresh):
        _manager.changed.connect(_refresh, CONNECT_DEFERRED)
    return _options._book(title, "", "settings")


func _add_feedback(box: Control) -> void:
    _feedback = U.wrap(U.txt(box, "", U.SMALL, U.SOFT))
    _feedback.name = "PluginFeedback"
    _feedback.hide()


func leave() -> void:
    if is_instance_valid(_manager) and _manager.changed.is_connected(_refresh):
        _manager.changed.disconnect(_refresh)
    _manager = null
    _directory = null
    _scroll = null
    _list = null
    _feedback = null
    _plugin = ""
    _detail_snapshot.clear()
    _removing = false


func cancel_prompt() -> bool:
    if not _removing: return false
    _removing = false
    _refresh(&"RemovePlugin")
    return true


func _refresh(focus_action := &"") -> void:
    if not is_instance_valid(_list) or not _list.is_inside_tree(): return
    var entries: Array[Dictionary] = _manager.list_plugins()
    var detail: Dictionary
    if not _directory:
        for entry: Dictionary in entries:
            if entry.id == _plugin:
                detail = entry
                break
        if not detail.is_empty() and not detail.bundled:
            var snapshot := [detail, _manager.installed_package_digest(_plugin)]
            # Paint updates the existing controls when another package changes the theme.
            if focus_action == &"" and snapshot == _detail_snapshot: return
            _detail_snapshot = snapshot
        else:
            _detail_snapshot.clear()
    var focused := _list.get_viewport().gui_get_focus_owner()
    if focus_action == &"" and focused and _list.is_ancestor_of(focused):
        focus_action = focused.name
    var position := _scroll.scroll_vertical if _scroll else 0
    U.clear(_list)
    if _directory:
        for entry: Dictionary in entries: _entry(entry)
        _directory.finish()
    elif detail.is_empty():
        U.wrap(U.txt(_list, L10n.text("This plugin is no longer installed."), U.BODY, U.SOFT))
    else:
        _draw_details(detail)
    if _scroll: _scroll.set_deferred(&"scroll_vertical", position)
    if focus_action != &"":
        var selected := _list.find_child(focus_action, true, false) as Control
        if selected: _restore_focus.call_deferred(selected)


func _restore_focus(selected: Control) -> void:
    if is_instance_valid(selected) and selected.is_visible_in_tree():
        selected.grab_focus()


func _entry(entry: Dictionary) -> void:
    var id: String = entry.id
    var title: String = entry.name
    var open: Callable = _options.app.open.bind("plugin_details", {"plugin":id, "title":L10n.text("%s settings") % title})
    var tile := _directory.entry(title, entry.description, _options.ui.badge(entry.badge), open, id)
    tile.name = "Plugin_" + id.validate_node_name()
    var status := L10n.text("Enabled") if entry.active else (L10n.text("Inactive") if entry.enabled else L10n.text("Disabled"))
    if entry.blocked: status = L10n.text("Incompatible")
    tile.accessibility_description = status + ". " + entry.description
    var line: HBoxContainer = tile.get_node("Line")
    var tag := U.badge(line, status, U.MINT if entry.active else U.FOG, U.PINE if entry.active else U.INK, U.CAPTION)
    line.move_child(tag, line.get_child_count() - 2)


func _draw_details(entry: Dictionary) -> void:
    var intro := section(_list)
    intro.name = "PluginControls"
    var top := U.row(intro, U.MD)
    U.texture(top, _options.ui.badge(entry.badge), U.BADGE)
    var text := U.stretch(U.col(top, U.XS))
    U.txt(text, L10n.text("Enable plugin"), U.LEAD, U.INK, U.HEAVY)
    U.wrap(U.txt(text, entry.description, U.SMALL, U.SOFT))
    var toggle := U.toggle(top, L10n.text("Enable %s") % entry.name, entry.enabled, _toggle.bind(entry.id, not entry.enabled))
    toggle.name = "TogglePlugin"
    if entry.blocked:
        toggle.disabled = true
        toggle.accessibility_description = entry.error
    var origin := L10n.text("Built in") if entry.bundled else L10n.text("Installed")
    U.wrap(U.txt(intro, "%s · %s" % [origin, entry.version], U.CAPTION, U.SOFT))
    if not entry.min_game_version.is_empty():
        var requirement := L10n.text("Requires Puffin Bay %s or later") % entry.min_game_version
        U.wrap(U.txt(intro, requirement, U.SMALL, U.SOFT)).name = "PluginMinimumVersion"
    if not entry.permissions.is_empty():
        U.wrap(U.txt(intro, L10n.text("Access · ") + ", ".join(entry.permissions), U.SMALL, U.SOFT))
    if not entry.error.is_empty(): U.wrap(U.txt(intro, entry.error, U.SMALL, WARNING))
    if entry.has_interface:
        var status := U.wrap(U.txt(_list, "", U.SMALL, U.SOFT))
        U.bind_appearance(status, ^"text", _interface_status.bind(entry.id, entry.active))
    if entry.active:
        if entry.bundled:
            var provider: Node = _manager.plugin(entry.id)
            if provider and provider.has_method("draw_plugin_settings"):
                provider.draw_plugin_settings(self, _list)
        else:
            _manager.draw_plugin_actions(intro, entry.id)
    elif not entry.has_interface and not entry.blocked:
        U.wrap(U.txt(_list, L10n.text("Enable this plugin to use its controls. Your preferences will be kept."), U.SMALL, U.SOFT))
    if not entry.bundled:
        if _removing:
            _remove_prompt(entry.name)
        else:
            U.button(_list, L10n.text("Remove plugin"), _ask_remove, U.DANGER_FILL, U.ACTIVE_INK, "trash").name = "RemovePlugin"


static func _interface_status(id: String, enabled: bool) -> String:
    if not enabled: return L10n.text("Enable this plugin to use its interface.")
    if not U.Interface.packages_allowed(): return L10n.text("Theme packages are turned off in the game configuration.")
    if U.Interface.active_id() == id: return L10n.text("This interface is in use.")
    return L10n.text("Another enabled interface is in use.")


func section(parent: Control, title := "") -> VBoxContainer:
    var content := U.col(U.sheet(parent, U.WHITE, U.R_CARD, U.LG, U.LG), U.MD)
    if title: U.wrap(U.txt(content, title, U.LEAD, U.PINE, U.HEAVY))
    return content


func preference(parent: Control, title: String, note: String, on: bool, apply: Callable, managed := false) -> Button:
    var row := U.row(parent, U.MD)
    var text := U.stretch(U.col(row, U.XS))
    U.wrap(U.txt(text, title, U.BODY, U.INK, U.HEAVY))
    var summary := note + (L10n.text(" Managed by your configuration file.") if managed else "")
    U.wrap(U.txt(text, summary, U.SMALL, U.SOFT))
    var toggle := U.toggle(row, title, on, Callable())
    # Read back the applied value without discarding edits in adjacent fields.
    toggle.pressed.connect(func(): U.set_toggle(toggle, apply.call()))
    toggle.accessibility_description = summary
    toggle.disabled = managed
    return toggle


func link(parent: Control, label: String, icon: String, route: String, params := {}) -> Button:
    return U.button(parent, label, _options.app.open.bind(route, params), U.FACE, U.INK, icon)


func _pick_package() -> void:
    if sample_package_picker.is_valid():
        sample_package_picker.call(_install)
        return
    _options.app.file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Choose a Puffin Bay plugin package", _install,
        "", PackedStringArray(["*.zip ; Puffin Bay plugin package"]))


func _install(path: String) -> void:
    var error: String = _options.app.plugins.install_package(path)
    _show_result(error, "Plugin package installed.")


func _toggle(id: String, enabled: bool) -> void:
    _show_result(_manager.set_enabled(id, enabled))


func _ask_remove() -> void:
    _removing = true
    _refresh(&"CancelPluginRemoval")


func _remove_prompt(title: String) -> void:
    var content := section(_list, L10n.text("Remove %s?") % title)
    var row := Layout.flow(content)
    U.button(row, L10n.text("Cancel"), cancel_prompt, U.CANCEL_FILL, U.ACTIVE_INK).name = "CancelPluginRemoval"
    U.button(row, L10n.text("Remove plugin"), _remove, U.DANGER_FILL, U.ACTIVE_INK, "trash").name = "ConfirmPluginRemoval"


func _remove() -> void:
    if not _removing: return
    var error: String = _manager.remove_plugin(_plugin)
    if error.is_empty():
        _options.app.back()
        _options.app.toast(L10n.text("Plugin removed."), "group")
    else:
        _show_result(error)


func _show_result(error: String, success := "") -> void:
    if not is_instance_valid(_feedback) or not _feedback.is_inside_tree(): return
    U.font_color(_feedback, U.SOFT if error.is_empty() else WARNING)
    _feedback.text = success if error.is_empty() else error
    _feedback.visible = not _feedback.text.is_empty()
