extends Node
## Bridge the exact live scene to browser-side capture without supplying UI.

const Sample := preload("res://offline_sample.gd")
const Platform := preload("res://desktop/platform.gd")
const AssetSample := preload("res://ui/asset_capture_sample.gd")
const PipSample := preload("res://ui/pip_sample.gd")
const AddonSample := preload("res://offline_fixtures/sample_addons.gd")
const PrinterSample := preload("res://offline_fixtures/printer_capture_sample.gd")
const ConnectionsSample := preload("res://ui/settings/connections_sample.gd")
const HomeSample := preload("res://offline_fixtures/home_assistant_sample.gd")
const TailnetPreview := preload("res://offline_fixtures/tailscale_preview_service.gd")
const Paint := preload("res://ui/paint.gd")
const WindowPreview := preload("res://ui/settings/window_preview.gd")
const HudWidth := preload("res://offline_hud_width.gd")
const KeyBindings := preload("res://desktop/keybindings.gd")
const Tutorial := preload("res://ui/tutorial.gd")
const MATTE := Color("#35424a")

var _game: Node
var _addons: AddonSample
var _printer := PrinterSample.new()
var _table_clipboard := ""
var _trial_notice := ""
var _options: Dictionary
var _preferences: Dictionary
var _notices: Array[Dictionary]
var _unread_notices: int
var _last_action: Dictionary
var _action: JavaScriptObject
var _read: JavaScriptObject
var _fullscreen_change: JavaScriptObject
var _connections := ConnectionsSample.new()
var _hud_width := HudWidth.new()
var _pip := PipSample.new()
var _home := HomeSample.new()
var _tailnet := TailnetPreview.new()


func _ready() -> void:
    if not Sample.enabled(): return
    _options = Sample.browser_options()
    get_tree().root.child_entered_tree.connect(_entered)
    if _options.get("capture", false):
        _matte.call_deferred()
        _hide_outer_camera()
    if OS.has_feature("web"):
        _fullscreen_change = JavaScriptBridge.create_callback(_browser_fullscreen_changed)
        JavaScriptBridge.get_interface("document").addEventListener("fullscreenchange", _fullscreen_change)
    if OS.has_feature("web") and _options.get("capture", false):
        _action = JavaScriptBridge.create_callback(_browser_action)
        _read = JavaScriptBridge.create_callback(_browser_read)
        var window := JavaScriptBridge.get_interface("window")
        window.puffinGameAction = _action
        window.puffinReadState = _read
    _publish()
    for child in get_tree().root.get_children(): _entered(child)


func _exit_tree() -> void:
    if _fullscreen_change:
        JavaScriptBridge.get_interface("document").removeEventListener("fullscreenchange", _fullscreen_change)


func _browser_fullscreen_changed(_args: Array) -> void:
    # Let the engine receive the display mode before the switch reads it.
    await get_tree().process_frame
    if is_instance_valid(_game): _game.windows.fullscreen_settled.emit()


func _entered(child: Node) -> void:
    var script: Script = child.get_script()
    if not script: return
    if script.resource_path == "res://runtime/launch.gd":
        child.qa_path = "user://offline-preview"
    elif script.resource_path == "res://runtime/island.gd":
        child.started.connect(_started.bind(child), CONNECT_ONE_SHOT)


func _started(game: Node) -> void:
    _game = game
    game.modules.table.read_clipboard = _read_table_clipboard
    game.modules.table.write_clipboard = _write_table_clipboard
    if Platform.trial():
        game.screen_change.connect(_route_changed)
        game.ui.notice_posted.connect(_publish_trial_notice)
        _publish.call_deferred()
        return
    _pip.setup(game)
    game.modules.options.connections.request = _connections.request
    _home.setup(game)
    if not _options.get("capture", false): _home.reset(true)
    _tailnet.setup(game.plugins)
    if Sample.omarchy_enabled() and game.modules.has("app_library"):
        game.install("agent_access", "res://desktop/agent_access.gd")
    var demo := AddonSample.new()
    var addon_issue := demo.attach(game)
    if addon_issue: push_warning(addon_issue)
    else: _addons = demo
    _preferences = game.db.settings.duplicate(true)
    _notices = game.plugins.plugin("puffin.phone").handset._notices.duplicate(true)
    _unread_notices = game.plugins.plugin("puffin.phone").handset._unread
    game.force_input = _options.get("capture", false)
    if _options.get("capture", false):
        game.world_rendering.sample_fps = clampi(int(_options.get("sample_fps", 0)), 0, 240)
        game.stage.light.edge.get_parent().hide()
        _hide_outer_camera()
    game.screen_change.connect(_route_changed)
    _open.call_deferred(String(_options.get("route", "")), _options.get("entry_args", {}))
    _publish.call_deferred()
    print("OFFLINE LIVE GAME ", JSON.stringify({"route":game.mode, "revision":game.db.revision,
        "platform":_options.get("platform", "portable"),
        "registered_routes":game.pages.size(), "renderer":RenderingServer.get_current_rendering_method()}))


func _read_table_clipboard() -> String:
    return _table_clipboard


func _write_table_clipboard(text: String) -> void:
    _table_clipboard = text


func _publish_trial_notice(words: String, _icon: String) -> void:
    if words != Platform.TRIAL_LINUX_NOTICE: return
    _trial_notice = words
    _publish.call_deferred()


func _route_changed(_old: String, _current: String) -> void:
    if _options.get("capture", false): _hide_outer_camera()
    _publish.call_deferred()


func _matte() -> void:
    var backing := CanvasLayer.new()
    backing.layer = -1
    get_tree().root.add_child(backing)
    var fill := ColorRect.new()
    fill.color = MATTE
    fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
    backing.add_child(fill)
    fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _hide_outer_camera() -> void:
    RenderingServer.viewport_set_disable_3d(get_tree().root.get_viewport_rid(), true)


func _open(page: String, args := {}) -> void:
    if not is_instance_valid(_game) or not _game.initialized: return
    if args.has("sample_pip"):
        var action := {"action":"open", "status":"pending"}
        _last_action = action
        var opened := await _pip.open(page, args.sample_pip)
        if is_same(action, _last_action):
            action.status = "complete" if opened else "error"
            if not opened: action.reason = "Could not open the Pip sample."
        _publish.call_deferred()
        return
    if page == "web_photo":
        AssetSample.crop(_game)
        _publish.call_deferred()
        return
    if page == "import_issues" or args.get("sample_asset") == "skipped": AssetSample.skipped(_game)
    if args.get("sample_home", false): _home.reset(true)
    if _options.get("capture", false) and args.get("sample_printer", false):
        var printer_issue := _printer.prepare(_game)
        if printer_issue:
            _last_action.merge({"status": "error", "reason": printer_issue}, true)
            return
    if page == "home_link" and not args.has("entity"): args = args.merged({"entity":HomeSample.LINK_DEVICE})
    if _options.get("capture", false) and args.has("sample_addon"):
        var issue := "The sample add-ons are unavailable."
        if _addons and args.sample_addon is String: issue = _addons.prepare(args.sample_addon)
        if issue:
            _last_action.merge({"status": "error", "reason": issue}, true)
            return
    if page in ["", "phone", "build", "launcher"] or _game.pages.has(page):
        _game.open(page, args, false)
    _publish.call_deferred()


func _browser_action(args: Array) -> void:
    if not _options.get("capture", false) or not is_instance_valid(_game) or args.is_empty(): return
    _last_action = {"action":String(args[0]),"status":"complete"}
    match args[0]:
        "open":
            if args.size() > 1:
                var params: Variant = JSON.parse_string(String(args[2])) if args.size() > 2 else {}
                if params is Dictionary: _open(String(args[1]), params)
        "back": _game.back()
        "tutorial": _start_tutorial(String(args[1]) if args.size() > 1 else "")
        "hud_width":
            var sample_issue := _hud_width.arm(_game, args[1] if args.size() > 1 else null)
            if sample_issue: _last_action.merge({"status":"error", "reason":sample_issue}, true)
        "reset":
            _reset()
        "update":
            var state := String(args[1]) if args.size() > 1 else ""
            if not _game.modules.options.player_update.set_offline_state(state):
                _last_action.merge({"status":"error", "reason":"Unknown update state or missing offline fixture."}, true)
        "focus", "reveal":
            var name := String(args[1]) if args.size() > 1 else ""
            _last_action.target = name
            _last_action.status = "pending"
            _prepare.call_deferred(String(args[0]), name)
    _publish.call_deferred()


func _reset() -> void:
    _hud_width.reset()
    _clear_tutorial()
    var focus := get_tree().root.gui_get_focus_owner()
    if focus: focus.release_focus()
    var workspace = _game.monitors.workspace
    if workspace:
        workspace.palette.dismiss(false)
        workspace.dock.dismiss()
        _game.monitors.leave()
    _game.close_all()
    _pip.reset()
    _game.service.skipped_files.clear()
    var copies: Array = _game.db.native.reset_table()
    for id: String in copies: _game.db.objects.erase(id)
    if not copies.is_empty(): _game.db.changed.emit(copies, [])
    _table_clipboard = ""
    _game.modules.table.sessions.clear()
    _connections.reset()
    _home.reset()
    _tailnet.reset()
    _game.db.native.reset_system_fixture()
    _game.modules.options.player_update.set_offline_state("idle")
    _game.ui.dismiss_toast()
    _game.plugins.plugin("puffin.phone").handset._notices = _notices.duplicate(true)
    _game.plugins.plugin("puffin.phone").handset._unread = _unread_notices
    _game.plugins.plugin("puffin.phone").handset._update_badge()
    if _game.db.native.reset_shortcuts() and _game.modules.has("app_library"):
        _game.modules.app_library.refresh(true)
    if _game.modules.has("agent_access"):
        var access = _game.modules.agent_access
        access.enabled = false
        access.engine_logs = false
        access._salt = ""
        var meetings = _game.plugins.plugin("puffin.meetings")
        if meetings: meetings.source_access.revoke()
    var pockets: Dictionary = _game.db.native.reset_pockets()
    if not pockets.is_empty():
        _game.db.pocket_slots = int(pockets.pocket_slots)
        _game.db.revision = int(pockets.revision)
        _game.db.changed.emit([], [])
    var config := Paint.Config.active()
    if config and config.offline_stock_profile():
        config.apply_offline_stock(config.offline_stock_changes(), {})
        if _game.has_meta("stock_draft"): _game.remove_meta("stock_draft")
    _game.db.settings.clear()
    _game.db.settings.merge(_preferences.duplicate(true))
    _game.apply_settings()
    _game.set_vsync(_game.db.vsync_enabled())
    if workspace:
        if workspace.keys.bindings:
            var replacement := KeyBindings.new()
            replacement.work_corners_enabled = workspace.keys.bindings.work_corners_enabled
            replacement.setup(_game.db)
            workspace.keys.bindings = replacement
        workspace._read_layout()
        workspace._refresh_config()
        _game.ui.refresh_keys()
    _game.db.persist("settings", _game.db.settings)
    if _addons:
        var issue := _addons.reset()
        if issue:
            _last_action.merge({"status": "error", "reason": issue}, true)
    var printer_issue := _printer.reset()
    if printer_issue:
        _last_action.merge({"status": "error", "reason": printer_issue}, true)


func _prepare(action: String, target: String) -> void:
    var matches: Array[Control] = []
    var by_text := target.begins_with("text:")
    var label := target.trim_prefix("text:")
    for control: Control in _game.find_children("*", "Control", true, false):
        if not _part_of_root(control): continue
        if by_text:
            var text := _visible_text(control)
            if not label in [text, control.accessibility_name, _semantic_text(control, text)]: continue
        elif String(control.name) != target:
            continue
        matches.append(control)
    if by_text and matches.size() > 1:
        var actionable := matches.filter(func(node: Control): return node.focus_mode != Control.FOCUS_NONE)
        if not actionable.is_empty(): matches = actionable
    if matches.size() != 1:
        _last_action.merge({"status":"error","reason":"Expected one visible control matching %s, found %s." % [target, matches.size()]}, true)
        _publish()
        return
    var control := matches[0]
    var parent := control.get_parent()
    while parent != get_tree().root:
        if parent is ScrollContainer: parent.ensure_control_visible(control)
        parent = parent.get_parent()
    await get_tree().process_frame
    await get_tree().process_frame
    if is_instance_valid(control) and action == "focus":
        control.grab_focus()
        await get_tree().process_frame
    if not is_instance_valid(control) or (action == "focus" and not control.has_focus()):
        _last_action.merge({"status":"error","reason":"Could not %s %s." % [action, target]}, true)
    else:
        _last_action.status = "complete"
    _publish()


func _browser_read(_args: Array) -> void:
    _publish()


func _publish() -> void:
    if OS.has_feature("web"):
        JavaScriptBridge.eval("window.puffinGameState=" + JSON.stringify(_state()))


func _state() -> Dictionary:
    if not is_instance_valid(_game) or not _game.initialized: return {"ready":false}
    var window := get_tree().root
    var result := {"ready":true, "scene":"res://world.tscn", "game_script":_game.get_script().resource_path,
        "renderer":RenderingServer.get_current_rendering_method(), "viewport":[window.size.x,window.size.y],
        "appearance":Paint.theme_mode(_game.db.settings), "route":_game.mode, "mode":_game.mode,
        "platform":_options.get("platform", "portable")}
    if Platform.trial():
        result.trial_notice = _trial_notice
        return result
    if not _options.get("capture", false): return result
    result.sample_fps = _game.world_rendering.sample_fps
    var routes: Array = _game.pages.keys()
    routes.append_array(["phone", "build", "launcher"])
    routes.sort()
    var controls: Array[Dictionary] = []
    for control: Control in _game.find_children("*", "Control", true, false):
        if not _part_of_root(control) or control.size.x <= 1. or control.size.y <= 1.: continue
        if String(control.name).begins_with("@") and not (control is BaseButton or control is LineEdit
            or control is Label or control is RichTextLabel or control is TextEdit or control is Range
            or control is ScrollContainer):
            continue
        controls.append(_control_state(control))
    var workspace = _game.monitors.workspace
    result.merge({"matte":MATTE.to_html(), "args":_game.args.duplicate(true), "last_action":_last_action.duplicate(),
        "work_focus":_game.work_focus.active,
        "nested_desktop":_game.feeds.nested,
        "host_reads":_game.db.native.host_reads(),
        "key_editor":workspace != null and workspace.palette.editor != null,
        "registered_routes":routes, "revision":_game.db.revision, "controls":controls,
        "settings":{"quality":_game.db.graphics_quality(), "theme":_game.db.settings.get("app_theme", "")}})
    var frame := _hud_width.frame()
    if frame.is_empty(): frame = _layout_frame()
    if not frame.is_empty(): result.frame = frame
    var tutorial: Tutorial = _game.ui.tutorial
    if is_instance_valid(tutorial):
        result.tutorial = {"active":tutorial.active(),
            "lesson":String(Tutorial.Step.find_key(tutorial.step)).to_lower()}
    return result


func _start_tutorial(lesson: String) -> void:
    var key := lesson.to_upper()
    if key == "DONE" or not Tutorial.Step.has(key):
        _last_action.merge({"status":"error", "reason":"Unrecognized tutorial lesson."}, true)
        return
    _clear_tutorial()
    _game.db.settings.tutorial_step = Tutorial.Step[key]
    _game.ui.start_tutorial()
    if not _game.ui.teaching():
        _last_action.merge({"status":"error", "reason":"The tutorial lesson is unavailable."}, true)


func _clear_tutorial() -> void:
    var tutorial: Tutorial = _game.ui.tutorial
    if not is_instance_valid(tutorial): return
    if tutorial.active(): tutorial._finish()
    tutorial.get_parent().remove_child(tutorial)
    tutorial.queue_free()
    _game.ui.tutorial = null


func _layout_frame() -> Dictionary:
    var preview := get_tree().root.find_child("WindowPreview", true, false) as WindowPreview
    if not is_instance_valid(preview) or not _part_of_root(preview) or not WindowPreview.SCENES.has(preview.mode):
        return {}
    var stable := not preview.is_processing()
    var final_frame: Array = WindowPreview.SCENES[preview.mode].back()
    return {"mode":"settled" if stable else "playing", "layout":preview.mode,
        "active_animations":0 if stable else 1, "stable":stable, "windows_in_final_layout":final_frame.size()}


func _part_of_root(control: Control) -> bool:
    var root := get_tree().root
    if not control.is_visible_in_tree() or control.get_viewport() != root or is_zero_approx(control.self_modulate.a):
        return false
    var parent: Node = control
    while parent != root:
        if parent.is_queued_for_deletion() or (parent is CanvasLayer and not parent.visible): return false
        if parent is CanvasItem and is_zero_approx(parent.modulate.a): return false
        parent = parent.get_parent()
    return true


func _pixel_rect(control: Control) -> Rect2:
    var transform := control.get_viewport().get_final_transform() * control.get_global_transform_with_canvas()
    return transform * Rect2(Vector2.ZERO, control.size)


func _rect_data(rect: Rect2) -> Array:
    return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]


func _control_state(control: Control) -> Dictionary:
    var root := get_tree().root
    var rect := _pixel_rect(control)
    var clip := rect.intersection(Rect2(Vector2.ZERO, Vector2(root.size)))
    var parent := control.get_parent()
    while parent != root and clip.has_area():
        if parent is Control and (parent.clip_contents or parent is ScrollContainer):
            clip = clip.intersection(_pixel_rect(parent))
        parent = parent.get_parent()
    var secret: bool = control is LineEdit and control.secret
    var text := _visible_text(control)
    var key := &"default_color" if control is RichTextLabel else &"font_color"
    var focusable := control.focus_mode != Control.FOCUS_NONE
    if control is BaseButton and control.disabled: focusable = false
    var state := {"name":str(control.name), "text":text, "accessible_name":control.accessibility_name,
        "kind":control.get_class(), "type":control.get_class(), "semantic_text":_semantic_text(control, text),
        "tooltip":control.tooltip_text, "visible":clip.has_area(),
        "fully_visible":clip.has_area() and clip.is_equal_approx(rect),
        "rect":_rect_data(rect), "pixel_rect":_rect_data(rect),
        "clipped_pixel_rect":_rect_data(clip) if clip.has_area() else [],
        "focusable":focusable, "focused":control.has_focus(), "focus_visible":control.has_focus(true)}
    if control is BaseButton:
        var mode: int = control.get_draw_mode()
        var marker := control.get_node_or_null("ChoiceMark") as Control
        state.merge({"disabled":control.disabled, "hovered":control.is_hovered(), "draw_mode":mode,
            "pressed":mode in [BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED],
            "checked":control.text == "On" if control.has_meta(&"setting_title") else control.button_pressed,
            "selected":control.button_pressed or control.accessibility_name.ends_with(" selected")
            or (marker != null and marker.visible)})
        match mode:
            BaseButton.DRAW_PRESSED: key = &"font_pressed_color"
            BaseButton.DRAW_HOVER: key = &"font_hover_color"
            BaseButton.DRAW_HOVER_PRESSED: key = &"font_hover_pressed_color"
            BaseButton.DRAW_DISABLED: key = &"font_disabled_color"
            _:
                if control.has_focus(true): key = &"font_focus_color"
    if control is OptionButton:
        var popup: PopupMenu = control.get_popup()
        state.merge({"popup_visible":popup.visible, "selected_index":control.selected,
            "popup_focused_item":popup.get_focused_item()})
    if control is LineEdit or control is TextEdit:
        state.placeholder = control.placeholder_text
        state.editable = control.editable
        state.disabled = not control.editable
        if text.is_empty() and control.placeholder_text:
            key = &"font_placeholder_color"
        elif not control.editable:
            key = &"font_uneditable_color" if control is LineEdit else &"font_readonly_color"
    if secret: state.text_redacted = true
    if control is Range:
        state.merge({"value":control.value, "minimum":control.min_value, "maximum":control.max_value})
        if control is Slider:
            state.editable = control.editable
            state.disabled = not control.editable
    if control is ScrollContainer:
        state.merge({"scroll_x":control.scroll_horizontal, "scroll_y":control.scroll_vertical})
    if control is RichTextLabel:
        state.rendered_text = control.get_parsed_text()
        state.uniform_font = not control.bbcode_enabled
    if text or control is BaseButton or control is LineEdit or control is TextEdit:
        var font_type := &"normal_font" if control is RichTextLabel else &"font"
        var size_type := &"normal_font_size" if control is RichTextLabel else &"font_size"
        var font := control.get_theme_font(font_type)
        var size := control.get_theme_font_size(size_type)
        var color := control.get_theme_color(key if control.has_theme_color(key) else &"font_color")
        if control is Label and control.label_settings:
            var settings: LabelSettings = control.label_settings
            if settings.font: font = settings.font
            size = control.get_rendered_font_size()
            color = settings.font_color
        var weight := font.get_font_weight()
        if font is FontVariation:
            var axis := TextServerManager.get_primary_interface().name_to_tag("wght")
            weight = int(font.variation_opentype.get(axis, weight))
        state.merge({"font_family":font.get_font_name(), "font_size":size, "font_weight":weight,
            "painted_font_size":size * rect.size.y / control.size.y, "text_color":"#" + color.to_html()})
    return state


func _visible_text(control: Control) -> String:
    if control is Button or control is Label or control is RichTextLabel or control is TextEdit:
        return control.text
    if control is LineEdit and not control.secret: return control.text
    return ""


func _semantic_text(control: Control, text: String) -> String:
    if control is LineEdit and control.placeholder_text: return control.placeholder_text
    if control.accessibility_name: return control.accessibility_name
    if text: return text
    if control is BaseButton:
        var hotkey := control.get_node_or_null("Hotkey")
        for label: Label in control.find_children("*", "Label", true, false):
            if hotkey and (hotkey == label or hotkey.is_ancestor_of(label)): continue
            if label.is_visible_in_tree() and label.text: return label.text.strip_edges()
    return ""
