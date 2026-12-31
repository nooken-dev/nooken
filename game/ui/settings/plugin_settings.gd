extends RefCounted

const U := preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const Directory := preload("res://ui/menu_directory.gd")
const Layout := preload("res://ui/menu_layout.gd")
const CatalogPage := preload("res://ui/settings/plugin_catalog.gd")
const Catalog := preload("res://plugins/host/catalog.gd")
const WARNING := &"settings.warning_text"

var _options
var _manager
var _directory: Directory
var _scroll: ScrollContainer
var _list: VBoxContainer
var _feedback: Label
var _plugin := ""
var _detail_snapshot: Array = []
var _editor: Book
var _prompt: VBoxContainer
var _prompt_return: Button
var _editor_scroll := 0
var _local_review := {}
var sample_package_picker := Callable()
var sample_catalog := Callable()


func setup(options) -> void:
    _options = options
    _options.app.pages["plugin_details"] = details
    _options.app.pages["plugin_catalog"] = catalog
    _options.app.pages["plugin_install"] = catalog


func catalog(params: Dictionary) -> void:
    var candidate := _local_review
    _local_review = {}
    CatalogPage.new().setup(_options, params, sample_catalog, candidate)


func submit_install(value: String) -> bool:
    var slug := Catalog.parse(value)
    var url := value.strip_edges()
    if not slug and not url.to_lower().begins_with("https://") and not url.to_lower().begins_with("http://"):
        return false
    _options.app.args.filter = ""
    _options.app.open("plugin_install", {"slug": slug} if slug else {"github": url})
    return true


func draw(params: Dictionary) -> void:
    var box := _book(L10n.text("Plugins")).body
    _directory = Directory.new()
    _directory.setup(box, L10n.text("Find an installed plugin or paste a GitHub URL"), params, submit_install)
    _scroll = _directory.scroll
    _scroll.name = "InstalledPlugins"
    _list = _directory.rows
    _add_feedback(box)
    var actions := Layout.flow(box, U.GAP)
    U.primary(actions, L10n.text("Browse plugins"), _options.app.open.bind("plugin_catalog"), "find").name = "BrowsePlugins"
    var install := U.secondary(actions, L10n.text("Install from ZIP"), _pick_package, "plus")
    install.name = "InstallPlugin"
    _refresh()


func details(params: Dictionary) -> void:
    _plugin = params.get("plugin", "")
    _editor = _book(params.get("title", L10n.text("Plugin settings")))
    var box := _editor.body
    _scroll = _editor.scroll
    _list = U.col(box, U.LG)
    _prompt = U.col(box, 0, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(_prompt, true)
    _prompt.hide()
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
    _editor = null
    _prompt = null
    _prompt_return = null


func cancel_prompt() -> bool:
    if not is_instance_valid(_prompt) or not _prompt.visible: return false
    _prompt.hide()
    _list.show()
    _editor.local_parent()
    _editor.turn_page()
    if is_instance_valid(_prompt_return): _prompt_return.grab_focus()
    _restore_prompt_scroll(_scroll, _editor_scroll)
    return true


func _restore_prompt_scroll(scroll: ScrollContainer, offset: int) -> void:
    # The restored cards need a layout pass before the scrollbar can hold the old offset.
    await scroll.get_tree().process_frame
    if is_instance_valid(scroll) and scroll == _scroll and is_instance_valid(_prompt) and not _prompt.visible:
        scroll.scroll_vertical = offset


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
        # An installation change invalidates the choice for the old package.
        cancel_prompt()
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
    var tile := _directory.entry(title, entry.description, _badge(entry), open, _manager.directory_keywords(id))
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
    U.texture(top, _badge(entry), U.BADGE).name = "PluginBadge"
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
        var requirement := L10n.text("Requires Nooken %s or later") % entry.min_game_version
        U.wrap(U.txt(intro, requirement, U.SMALL, U.SOFT)).name = "PluginMinimumVersion"
    if not entry.permissions.is_empty():
        U.wrap(U.txt(intro, L10n.text("Access · ") + ", ".join(entry.permissions), U.SMALL, U.SOFT))
    if not entry.error.is_empty(): U.wrap(U.txt(intro, entry.error, U.SMALL, WARNING))
    if not entry.setup.is_empty():
        if entry.setup.has("companion"):
            var status := U.wrap(U.txt(intro, "", U.SMALL, U.SOFT))
            status.name = "ManagedCompanionSummary"
            var manager = _manager
            var update := func():
                var companion: Dictionary = manager.companion_status(entry.id)
                status.text = L10n.text("Managed companion · ") + _companion_message(companion)
            update.call()
            manager.companion_status_changed.connect(update)
            status.tree_exited.connect(func():
                if is_instance_valid(manager): manager.companion_status_changed.disconnect(update), CONNECT_ONE_SHOT)
        var setup := U.secondary(Layout.flow(intro), L10n.text("Review dependency setup"), Callable(), "check")
        setup.name = "ReviewPluginSetup"
        setup.set_meta(&"agent_private", true)
        setup.pressed.connect(_review_setup.bind(entry, setup))
    if entry.has_interface:
        var status := U.wrap(U.txt(_list, "", U.SMALL, U.SOFT))
        U.bind_appearance(status, ^"text", _interface_status.bind(entry.id, entry.active))
    if entry.active:
        if entry.bundled:
            var provider: Node = _manager.plugin(entry.id)
            if provider and provider.has_method("draw_plugin_settings"):
                provider.draw_plugin_settings(self, _list)
        elif _manager.has_plugin_actions(entry.id):
            var actions := section(_list, L10n.text("Actions"))
            actions.name = "PluginActions"
            _manager.draw_plugin_actions(actions, entry.id)
    elif not entry.has_interface and not entry.blocked:
        U.wrap(U.txt(_list, L10n.text("Enable this plugin to use its controls. Your preferences will be kept."), U.SMALL, U.SOFT))
    if not entry.bundled:
        var remove := U.danger(Layout.flow(_list), L10n.text("Remove plugin"), Callable(), "trash")
        remove.name = "RemovePlugin"
        remove.pressed.connect(_ask_remove.bind(entry.name, remove))


func _badge(entry: Dictionary) -> Texture2D:
    var icon: Texture2D = _manager.package_icon(entry.id)
    return icon if icon else _options.ui.badge(entry.badge)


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
    return U.secondary(parent, label, _options.app.open.bind(route, params), icon)


func _pick_package() -> void:
    if sample_package_picker.is_valid():
        sample_package_picker.call(_install)
        return
    _options.app.file_dialog(FileDialog.FILE_MODE_OPEN_FILE, L10n.text("Choose a Nooken plugin package"), _install,
        "", PackedStringArray(["*.zip ; " + L10n.text("Nooken plugin package")]))


func _install(path: String) -> void:
    var candidate: Dictionary = _options.app.plugins.prepare_package(path)
    if candidate.has("companion"):
        _local_review = candidate
        _options.app.open("plugin_install", {"local_review": true})
        _local_review = {}
        return
    var error: String = _options.app.plugins.install_prepared(candidate)
    _show_result(error, L10n.text("Plugin package installed."))


func _toggle(id: String, enabled: bool) -> void:
    _show_result(_manager.set_enabled(id, enabled))


func _begin_prompt(return_to: Button) -> bool:
    if _prompt.visible: return false
    _prompt_return = return_to
    _editor_scroll = _scroll.scroll_vertical
    _list.hide()
    _feedback.hide()
    _editor.local_parent(L10n.text("Plugin settings"), cancel_prompt)
    U.clear(_prompt)
    return true


func _review_setup(entry: Dictionary, return_to: Button) -> void:
    if not _begin_prompt(return_to): return
    var requirements: Dictionary = entry.setup
    var card := section(_prompt, L10n.text("Dependencies for %s") % entry.name)
    var packages: Array = requirements.ubuntu_packages
    var publisher: Dictionary = requirements.publisher
    if requirements.has("companion"):
        _draw_companion_status(card, entry.id)
    if not packages.is_empty():
        U.wrap(U.txt(card, L10n.text("Ubuntu archive packages"), U.BODY, U.INK, U.HEAVY))
        U.wrap(U.txt(card, ", ".join(packages), U.SMALL, U.INK)).name = "UbuntuDependencyNames"
        U.wrap(U.txt(card, L10n.text("APT will review the packages and any additional dependencies in Terminal. Ubuntu may ask for administrator approval."), U.SMALL, U.SOFT))
        var install := U.primary(Layout.flow(card), L10n.text("Open Ubuntu installer"), _install_dependencies.bind(packages), "terminal")
        install.name = "InstallUbuntuDependencies"
        install.set_meta(&"agent_private", true)
        install.disabled = not _options.app.feeds.nested or OS.get_name() != "Linux"
    if not publisher.is_empty():
        U.wrap(U.txt(card, L10n.text("Publisher setup · %s") % publisher.name, U.BODY, U.INK, U.HEAVY))
        U.wrap(U.txt(card, publisher.url, U.SMALL, U.SOFT))
        var command: String = publisher.get("command", "")
        if not command.is_empty():
            U.wrap(U.txt(card, L10n.text("This command runs software from the publisher as your user. Review the source before running it."), U.SMALL, U.SOFT))
            U.wrap(U.txt(card, command, U.SMALL, U.INK)).name = "PublisherSetupCommand"
        var actions := Layout.flow(card)
        var source := U.secondary(actions, L10n.text("Open setup instructions"),
            _options.app.open.bind("browser", {"url": publisher.url}), "browser")
        source.set_meta(&"agent_private", true)
        if not command.is_empty():
            var copy := U.secondary(actions, L10n.text("Copy setup command"), _copy_setup.bind(command), "copy")
            copy.name = "CopyPublisherSetup"
            copy.set_meta(&"agent_private", true)
    var back := U.cancel(Layout.flow(card), L10n.text("Back"), cancel_prompt)
    back.name = "ClosePluginSetup"
    _show_prompt(back)


func _draw_companion_status(card: Control, id: String) -> void:
    var companion: Dictionary = _manager.companion_status(id)
    var state: String = companion.get("state", "unsupported")
    var title := L10n.text("Managed companion · %s") % companion.get("name", L10n.text("Local service"))
    U.wrap(U.txt(card, title, U.BODY, U.INK, U.HEAVY))
    var status := U.wrap(U.txt(card, _companion_message(companion), U.SMALL, U.SOFT))
    status.name = "ManagedCompanionStatus"
    if state in ["missing", "error"]:
        var install := U.primary(Layout.flow(card), L10n.text("Install companion"), Callable(), "download")
        install.name = "RepairManagedCompanion"
        install.set_meta(&"agent_private", true)
        install.pressed.connect(_repair_companion.bind(id, _manager.installed_package_digest(id), install, status))


func _companion_message(companion: Dictionary) -> String:
    var error: String = companion.get("error", "")
    if error: return error
    match companion.get("state"):
        "running": return L10n.text("Running under your account.")
        "installed":
            if companion.get("enabled", false): return L10n.text("Starting under your account…")
            return L10n.text("Installed. Nooken starts it when you enable the plugin.")
        "missing": return L10n.text("The managed companion needs to be installed.")
        _: return L10n.text("The managed companion is unavailable.")


func _repair_companion(id: String, digest: String, button: Button, status: Label) -> void:
    button.disabled = true
    status.text = L10n.text("Preparing the managed companion…")
    U.font_color(status, U.SOFT)
    _manager.repair_companion(id, digest, func(error: String):
        if not is_instance_valid(button) or not button.is_inside_tree() or not is_instance_valid(status): return
        if error:
            status.text = error
            U.font_color(status, WARNING)
            button.disabled = false
            button.text = L10n.text("Retry")
        else:
            status.text = L10n.text("Managed companion installed.")
            button.hide())


func _copy_setup(command: String) -> void:
    DisplayServer.clipboard_set(command)
    _options.app.toast(L10n.text("Setup command copied."), "terminal")


func _install_dependencies(packages: Array) -> void:
    var app = _options.app
    if app.service.qa or not app.feeds.nested or OS.get_name() != "Linux": return
    var workspace = app.monitors.workspace
    cancel_prompt()
    app.close_all()
    workspace.launch("terminal", workspace.computer, true, -1,
        {"authorization": {"section": "plugin_dependencies", "args": {"packages": packages}}})


func _ask_remove(plugin_name: String, return_to: Button) -> void:
    if not _begin_prompt(return_to): return
    var title := L10n.text("Remove %s?") % plugin_name
    var detail := L10n.text("This deletes the installed package. To use it again, reinstall it from a ZIP file.")
    var row := Layout.confirmation(_prompt, title, detail, "PluginRemoval")
    var cancel := U.cancel(row, L10n.text("Cancel"), cancel_prompt)
    cancel.name = "CancelPluginRemoval"
    cancel.accessibility_description = title + " " + detail
    var remove := U.danger(row, L10n.text("Remove plugin"), _remove, "trash")
    remove.name = "ConfirmPluginRemoval"
    remove.accessibility_description = detail
    _show_prompt(cancel)


func _show_prompt(focus: Control) -> void:
    _prompt.show()
    _editor.turn_page()
    focus.grab_focus()


func _remove() -> void:
    if not _prompt.visible: return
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
