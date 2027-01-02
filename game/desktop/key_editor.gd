extends RefCounted
## A page of the desktop palette, so the same Wayland focus token is kept
## while searching, capturing a shortcut or resolving a conflict.
const U = preload("res://ui/paint.gd")
const Layout = preload("res://ui/menu_layout.gd")
const Motion = preload("res://ui/hud_motion.gd")
const Bindings = preload("res://desktop/keybindings.gd")
const PAGE := 8
const ICONS := {"launcher":"find", "keys":"keyboard", "all_apps":"laptop", "quick_find":"find",
    "focus":"moon", "screens":"split", "stats":"sliders", "fullscreen":"full", "back":"back",
    "terminal":"terminal", "files":"folder", "browser":"browser", "browser_enter":"browser",
    "editor":"edit", "agent":"agent", "copy":"copy", "close":"close", "close_q":"close",
    "minimize":"minus", "fill":"full", "next":"right", "prev":"left", "split":"dwindle",
    "power":"power", "wifi":"wifi", "bluetooth":"bluetooth", "sound":"volume", "clock":"clock",
    "lock":"lock", "screenshot":"camera", "visor":"visor", "bag":"bag", "build":"build",
    "watch":"clock", "help":"help", "settings":"settings", "home":"home"}
var model: Bindings
var _root: Control
var _dismiss: Callable
var _altgr: Callable
var _popup: Callable
var _notify: Callable
var _app_keys
var _saved_motion: Variant
var _ids: Array[String]
var _panel: Control
var _wide_prefix: HBoxContainer
var _filters: GridContainer
var _group_picker: OptionButton
var _prefix_picker: OptionButton
var _groups := {"All shortcuts":"list"}
var _compact := false
var _stacked := false
var _page_size := PAGE
var _query: LineEdit
var _nav: VBoxContainer
var _options: HBoxContainer
var _list: VBoxContainer
var _footer: HBoxContainer
var _bottom: HBoxContainer
var _hint: Label
var _modal: Control
var _group := "All shortcuts"
var _matches: Array[String] = []
var _selected := 0
var _capture := ""
var _pending := -1
var _message: Label
var _current_value: Label
var _default_button: Button
var _binding_actions: HFlowContainer
var _conflict_actions: HFlowContainer


func draw(host, panel: Control) -> void:
    draw_for(panel, host._root, host.space.keys.bindings, host.dismiss, host.space.keys.altgr, {
        "popup":host.game.ui.open_popup, "notify":_notify_main.bind(host),
        "app_keys":host.space.app_keys, "motion":host.game.db.settings.get("hud_animation"),
    })


func draw_for(panel: Control, root: Control, bindings: Bindings, dismiss: Callable,
        altgr: Callable, options := {}, ids: Array[String] = []) -> void:
    model = bindings
    _root = root
    _dismiss = dismiss
    _altgr = altgr
    _popup = options.get("popup", Callable())
    _notify = options.get("notify", Callable())
    _app_keys = options.get("app_keys")
    _saved_motion = options.get("motion")
    _panel = panel
    _ids = ids
    if _ids.is_empty():
        _groups.merge(Bindings.GROUPS)
    else:
        var supported_groups := {}
        for id in _ids: supported_groups[model.rows[id].group] = true
        for group: String in Bindings.GROUPS:
            if supported_groups.has(group) or group == "Customized": _groups[group] = Bindings.GROUPS[group]
    var body := U.col(panel,U.MD)
    var header := U.row(body,U.GAP)
    U.glyph(header,"keyboard",U.ICON_LG,U.PINE)
    U.wrap(U.txt(header,L10n.text("Keyboard shortcuts"),U.HEADING,U.INK,U.HEAVY))
    _wide_prefix = U.row(header,U.GAP)
    U.txt(_wide_prefix,L10n.text("Super key"),U.SMALL,U.SOFT)
    _options = U.row(U.sheet(_wide_prefix,U.FOG,U.R_CONTROL,U.XS,U.XS),U.XXS)
    U.round_btn(header,"close",L10n.text("Close shortcuts    Esc"),_dismiss,U.TOOL,U.FOG,U.PINE).name = "DismissPalette"
    _filters = U.grid(body,2,U.MD)
    _group_picker = _picker("ShortcutGroup",L10n.text("Shortcut group"))
    for group: String in _groups: _group_picker.add_item(L10n.text(group))
    _group_picker.item_selected.connect(func(index: int): _select_group(_groups.keys()[index]))
    _prefix_picker = _picker("ShortcutPrefix",L10n.text("Super key"))
    for prefix: String in Bindings.PREFIXES.values(): _prefix_picker.add_item(prefix)
    _prefix_picker.item_selected.connect(func(index: int): _set_prefix(Bindings.PREFIXES.keys()[index]))
    var columns := U.row(body)
    _nav = U.col(columns,U.XS)
    U.min_width(_nav,U.BOOK_NAV_WIDTH)
    var right := U.col(columns,U.SM)
    U.stretch(right)
    _query = U.input(right,L10n.text("Search actions or keys"),"",U.ACTION)
    _query.name = "ShortcutSearch"
    _query.accessibility_name = L10n.text("Search actions or keys")
    _query.text_changed.connect(_search)
    _list = U.col(right,U.XS)
    _footer = U.row(right,U.SM)
    _bottom = U.row(body)
    U.glyph(_bottom,"edit",U.ICON_MD,U.PINE)
    _hint = U.trim(U.txt(_bottom,"",U.SMALL,U.SOFT,U.REGULAR))
    U.secondary(_bottom,L10n.text("Restore defaults"),_reset_all,"reload",U.COMPACT).name = "ResetKeybindings"
    _root.resized.connect(_fit)
    panel.tree_exiting.connect(func(): _root.resized.disconnect(_fit),CONNECT_ONE_SHOT)
    U.watch_palette(panel,_fit)
    _fit()
    _prefixes()
    _filter()
    _query.grab_focus()


func _picker(id: String, title: String) -> OptionButton:
    var field := U.col(_filters,U.XS)
    U.stretch(field)
    U.txt(field,title,U.SMALL,U.SOFT)
    var button := U.dropdown(field,title)
    button.name = id
    U.min_width(button,U.SHORT)
    U.stretch(button)
    return button


func _fit() -> void:
    var old_compact := _compact
    var old_stacked := _stacked
    var old_size := _page_size
    var room: Vector2 = _root.size
    var gap := U.px(U.XS)
    var tool := U.px(U.TOOL)
    var wide := U.px(U.BOOK_WIDE_WIDTH)
    var margin := 2 * U.px(U.MD)
    # Reserve the outer gutter, sheet padding and the two body gaps. The
    # result count should never move the search field or pagination.
    var frame := margin + 2 * U.px(U.XL) + 2 * U.px(U.MD)
    var controls := U.px(U.ACTION) + U.px(U.DENSE) + 2 * U.px(U.SM)
    var columns := maxi(_groups.size() * (tool + gap),PAGE * (U.px(U.ACTION) + gap) + controls) - gap
    _compact = room.x < wide or room.y < frame + tool + columns + U.px(U.COMPACT)
    _panel.custom_minimum_size.x = minf(wide,room.x - margin) if _compact else wide
    _stacked = _panel.custom_minimum_size.x - 2 * U.px(U.XL) < 2 * U.px(U.WIDE)
    _filters.columns = 1 if _stacked else 2
    _wide_prefix.visible = not _compact
    _filters.visible = _compact
    _nav.visible = not _compact
    _bottom.visible = not _compact
    _query.placeholder_text = L10n.text("Search actions or keys") if _compact else L10n.text("Search actions or keys, like browser or Win + Shift")
    var row := U.px(U.ROW_MD if _stacked else U.ACTION) + gap
    var title := 2 * tool if _stacked else tool
    var available := room.y - frame - title - _filters.get_combined_minimum_size().y - controls
    _page_size = clampi(floori((available + gap) / row),1,PAGE) if _compact else PAGE
    _list.custom_minimum_size.y = _page_size * row - gap
    if _footer.get_child_count() and (old_size != _page_size or old_compact != _compact or old_stacked != _stacked):
        _render()
        if not recording() and not _panel.get_viewport().gui_get_focus_owner(): _query.grab_focus()


func _prefixes() -> void:
    U.clear(_options)
    _prefix_picker.select(Bindings.PREFIXES.keys().find(model.prefix))
    for flag: int in Bindings.PREFIXES:
        var selected := model.prefix == flag
        var button := U.button(_options,Bindings.PREFIXES[flag],_set_prefix.bind(flag),
            U.PINE if selected else U.CLEAR,U.WHITE if selected else U.INK,"",U.DENSE)
        button.name = "Super" + str(flag)
        button.tooltip_text = L10n.text("Use the Windows logo key for Super") if flag == Bindings.WIN else L10n.text("Swap Windows and %s across shortcuts") % Bindings.PREFIXES[flag]


func _set_prefix(flag: int) -> void:
    if model.prefix == flag: return
    model.prefix = flag
    model.save()
    _prefixes()
    _changed(L10n.text("Super now uses %s. The key labels show your new combinations.") % Bindings.PREFIXES[flag])
    _query.grab_focus()


func _sidebar() -> void:
    U.clear(_nav)
    _group_picker.select(_groups.keys().find(_group))
    for group: String in _groups:
        var selected := _group == group
        var label := L10n.text("All shortcuts") if group == "All shortcuts" else L10n.text(group)
        var b := U.category(_nav,label,_groups[group],_select_group.bind(group))
        U.min_height(b,U.TOOL)
        U.set_category(b,selected)
        b.name = "Group" + group.replace(" ","")


func _select_group(group: String) -> void:
    _query.text = ""
    _group = group
    _filter()
    _query.grab_focus()


func _search(_text: String) -> void:
    _group = "All shortcuts"
    _filter()


func _filter(keep := false) -> void:
    _sidebar()
    _matches.clear()
    var terms := _query.text.strip_edges().to_lower().replace("windows key","win").replace("super",
        Bindings.PREFIXES[model.prefix].to_lower().replace("windows","win")).replace("+"," ").split(" ",false)
    var candidates := model.bindings.keys() if _ids.is_empty() else _ids
    for id: String in candidates:
        var row: Dictionary = model.rows[id]
        if _group == "Customized":
            if not model.customized(id): continue
        elif _group != "All shortcuts" and row.group != _group: continue
        var words := ("%s %s %s %s" % [row.group,L10n.text(row.group),row.title,model.label(model.active_code(id))]).to_lower()
        var found := true
        for term in terms:
            if not words.contains(term):
                found = false
                break
        if found: _matches.append(id)
    _selected = clampi(_selected,0,maxi(0,_matches.size()-1)) if keep else 0
    _render()
    _hint.text = L10n.text("Choose a shortcut to change it. Use ↑ ↓ to browse and Enter to edit.")


func _render() -> void:
    U.clear(_list)
    U.clear(_footer)
    var first := _selected - _selected % _page_size
    var end := mini(first + _page_size,_matches.size())
    if _matches.is_empty():
        var empty := U.col(U.center(_list),U.GAP,BoxContainer.ALIGNMENT_CENTER)
        U.txt(empty,L10n.text("No custom shortcuts yet") if _group == "Customized" else L10n.text("No matching shortcuts"),U.BODY,U.SOFT)
        U.secondary(empty,L10n.text("Show all shortcuts"),_select_group.bind("All shortcuts"),"list",U.TOOL)
    for index in range(first,end):
        var id := _matches[index]
        var row: Dictionary = model.rows[id]
        var code := model.active_code(id)
        var custom := model.customized(id)
        var height := U.ROW_MD if _stacked else U.ACTION
        var button := U.button(_list,"",_edit.bind(id),U.SEA if index == _selected else U.WHITE,U.INK,"",height,0)
        button.name = "Bind_" + id
        button.accessibility_name = row.title + "    " + model.label(code)
        button.tooltip_text = row.title + "\n" + L10n.text(row.group) + L10n.text("    ·    Change shortcut")
        var stack := U.col(button,U.XS,BoxContainer.ALIGNMENT_CENTER) if _stacked else null
        var line := U.row(stack if stack else button,U.SM)
        U.fill(stack if stack else line)
        U.gap(line,U.SNUG)
        var symbol: String = ICONS.get(id,Bindings.GROUPS[row.group])
        U.glyph(line,symbol,U.ICON_MD,U.PINE if index == _selected or custom else U.SOFT)
        U.trim(U.txt(line,row.title,U.SMALL))
        if custom: U.badge(line,L10n.text("Edited"),U.MINT,U.PINE,U.MICRO)
        if stack:
            U.gap(line,U.SNUG)
            line = U.row(stack,U.XS)
            U.gap(line,U.SNUG)
        if code:
            for part in model.label(code).split(" + "):
                U.key(line,part,U.DARK,U.WHITE)
        else: U.txt(line,L10n.text("Unassigned"),U.CAPTION,U.SOFT)
        U.gap(line,U.SNUG)
    var items := [first + 1,end,_matches.size()]
    var count := L10n.text("%d – %d  of  %d") % items if _matches else L10n.text("0 results")
    var summary := U.txt(_footer,"%d–%d / %d" % items if _stacked and _matches else count,U.CAPTION,U.SOFT)
    summary.accessibility_name = count
    U.gap(_footer)
    var previous := U.round_btn(_footer,"left",L10n.text("Previous page    Page Up"),_move.bind(-_page_size),U.DENSE,U.FOG,U.PINE)
    previous.disabled = first == 0
    var next := U.round_btn(_footer,"right",L10n.text("Next page    Page Down"),_move.bind(_page_size),U.DENSE,U.FOG,U.PINE)
    next.disabled = end >= _matches.size()
    if _compact:
        U.round_btn(_footer,"reload",L10n.text("Restore defaults"),_reset_all,U.DENSE,U.FOG,U.PINE).name = "ResetShortcuts"


func _move(step: int) -> void:
    if _matches.is_empty(): return
    _selected = clampi(_selected + step,0,_matches.size()-1)
    _render()
    _query.grab_focus()


func key(event: InputEventKey) -> bool:
    if event.get_modifiers_mask(): return false
    if event.keycode != KEY_ESCAPE and not _query.has_focus(): return false
    match event.keycode:
        KEY_ESCAPE: _dismiss.call()
        KEY_UP: _move(-1)
        KEY_DOWN: _move(1)
        KEY_PAGEUP: _move(-_page_size)
        KEY_PAGEDOWN: _move(_page_size)
        KEY_ENTER,KEY_KP_ENTER:
            if not event.echo and _matches: _edit(_matches[_selected])
        _: return false
    return true


func pointer(event: InputEventMouseButton) -> bool:
    if recording():
        if _capture and _pending < 0 and event.get_modifiers_mask() and event.pressed:
            _propose(model.chord(event))
            return true
        return false
    if event.button_index not in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]: return false
    if event.pressed: _move(-_page_size if event.button_index == MOUSE_BUTTON_WHEEL_UP else _page_size)
    return true


func recording() -> bool:
    return is_instance_valid(_modal)


func _dialog(title: String) -> VBoxContainer:
    # The editor remains visible through the shade, but the recording sheet
    # owns both input paths, including while a replacement is pending.
    _panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    _panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    _modal = U.panel(_root,&"desktop.shortcut_editor_shade",0)
    _modal.mouse_filter = Control.MOUSE_FILTER_STOP
    U.fill(_modal)
    var center := U.center(_modal)
    U.fill(center)
    var sheet := U.sheet(center,U.PAPER,U.R_GROUP,U.XXL,U.XL)
    sheet.name = "ShortcutDialog"
    sheet.custom_minimum_size.x = minf(U.px(U.LIMIT) + U.px(U.PICKER),_root.size.x - 2 * U.px(U.MD))
    var col := U.col(sheet,U.LG)
    var heading := U.row(col,U.GAP)
    U.glyph(heading,"keyboard",U.ICON,U.PINE)
    U.wrap(U.txt(heading,title,U.LEAD,U.INK,U.HEAVY))
    U.round_btn(heading,"close",L10n.text("Cancel    Esc"),_cancel,U.DENSE,U.FOG,U.PINE).name = "CancelBinding"
    if _popup.is_valid(): _popup.call(_modal,center)
    return col


func _edit(id: String) -> void:
    _capture = id
    _pending = -1
    var row: Dictionary = model.rows[id]
    var col := _dialog(row.title)
    var current := U.row(col,U.GAP)
    U.wrap(U.txt(current,L10n.text("Current shortcut"),U.SMALL,U.SOFT))
    _current_value = U.badge(current,model.label(model.active_code(id)),U.MINT,U.PINE).get_child(0)
    var prompt := L10n.text("Press the new shortcut. Esc cancels.")
    match row.scope:
        "drag": prompt = L10n.text("Hold a modifier and click the left or right mouse button.")
        "wheel": prompt = L10n.text("Hold a modifier and scroll up or down.")
        "motion": prompt = L10n.text("Press one key without modifiers. Esc cancels.")
    _message = U.wrap(U.txt(U.sheet(col,U.WHITE,U.R_CONTROL,U.LG,U.MD),prompt,U.SMALL,U.PINE))
    _message.name = "RecordingPrompt"
    U.min_height(_message,U.HERO)
    _binding_actions = Layout.flow(col)
    U.secondary(_binding_actions,L10n.text("Unassign"),_save.bind(0),"minus",U.COMPACT).name = "ClearBinding"
    _default_button = U.secondary(_binding_actions,L10n.text("Default"),_use_default,"reload",U.COMPACT)
    _default_button.name = "DefaultBinding"
    _default_button.tooltip_text = model.label(model.default_code(id))
    _conflict_actions = Layout.decisions(col)
    U.cancel(_conflict_actions,L10n.text("Cancel"),_cancel,"",U.COMPACT).name = "CancelKeyConflict"
    U.danger(_conflict_actions,L10n.text("Replace"),_replace,"check",U.COMPACT).name = "ReplaceBinding"
    _conflict_actions.hide()


func _use_default() -> void:
    _propose(model.default_code(_capture))


func config_changed() -> void:
    _prefixes()
    _filter(true)
    if not recording() or _capture.is_empty(): return
    _current_value.text = model.label(model.active_code(_capture))
    _default_button.tooltip_text = model.label(model.default_code(_capture))
    if _pending >= 0:
        _pending = -1
        _conflict_actions.hide()
        _binding_actions.show()
        _message.text = L10n.text("Shortcuts changed. Press the combination again to check it.")


func record(event: InputEventKey) -> bool:
    if event.echo: return true
    if event.keycode == KEY_ESCAPE and not event.get_modifiers_mask():
        _cancel()
        return true
    # Tab, Space and Enter are recordable until a decision is on screen.
    # A pending replacement must never record the key used to reach a button.
    if not _capture or _pending >= 0:
        return not (event.is_action(&"ui_focus_next",true) or event.is_action(&"ui_focus_prev",true) or
            event.is_action(&"ui_accept",true))
    if event.keycode in [KEY_CTRL,KEY_META,KEY_ALT,KEY_SHIFT]: return true
    if _altgr.call(event):
        _message.text = L10n.text("Right Alt is reserved for typing. Use left Alt.")
        return true
    _propose(model.chord(event))
    return true


func _propose(code: int) -> void:
    if not model.valid(_capture,code):
        _message.text = L10n.text("Choose a modified mouse gesture.") if model.rows[_capture].scope in ["drag","wheel"] else L10n.text("Choose a different key for this action.")
        return
    var other := model.conflicts(_capture,code)
    var app: String = _app_keys.bound_app(model.translate(code)) if _uses_app_keys() else ""
    if other or app:
        _pending = code
        var titles := PackedStringArray()
        for action in other: titles.append("“%s”" % model.rows[action].title)
        if app: titles.append("“%s”" % _app_keys.Apps.display_name(app))
        _message.text = L10n.text("%s is already assigned. Replace will remove this shortcut from %s.") % [model.label(code),", ".join(titles)]
        _binding_actions.hide()
        _conflict_actions.show()
        _focus_confirmation(_conflict_actions.get_node("CancelKeyConflict"),_conflict_actions.get_node("ReplaceBinding"))
        Motion.reveal(_conflict_actions,_saved_motion)
        return
    _save(code)


func _replace() -> void:
    if _pending > 0: _save(_pending)


func _save(code: int) -> void:
    var title: String = model.rows[_capture].title
    if code and _uses_app_keys(): _app_keys.clear_app(model.translate(code))
    model.assign(_capture,code)
    _cancel()
    _changed(title + "    ·    " + model.label(code))

func _uses_app_keys() -> bool:
    return _app_keys != null and model.rows[_capture].scope not in ["build","drag","wheel"]


func _reset_all() -> void:
    var box := _dialog(L10n.text("Restore all keyboard shortcuts?"))
    U.wrap(U.txt(box,L10n.text("This clears your custom shortcuts and restores the configured defaults, including the Super key."),U.SMALL))
    var actions := Layout.decisions(box)
    var cancel := U.cancel(actions,L10n.text("Cancel"),_cancel)
    cancel.name = "CancelKeyReset"
    var confirm := U.danger(actions,L10n.text("Restore defaults"),_restore,"reload")
    confirm.name = "ConfirmKeyReset"
    _focus_confirmation(cancel,confirm)


func _focus_confirmation(cancel: Button, confirm: Button) -> void:
    var close := _modal.find_child("CancelBinding",true,false) as Button
    close.focus_previous = close.get_path_to(confirm)
    confirm.focus_next = confirm.get_path_to(close)
    cancel.grab_focus()


func _restore() -> void:
    model.restore()
    _prefixes()
    _cancel()
    _changed(L10n.text("Default shortcuts restored."))


func _cancel() -> void:
    _capture = ""
    _pending = -1
    _modal.hide()
    _modal.queue_free()
    _modal = null
    _panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
    _panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
    _query.grab_focus()


func _changed(message: String) -> void:
    _filter(true)
    _hint.text = message
    if _notify.is_valid(): _notify.call(message, _compact)


func _notify_main(message: String, compact: bool, host) -> void:
    if compact: host.game.toast(message,"keyboard")
    host.space.dock._last = ""
    host.space.refresh_dock()
    for view in host.space.views.values(): view.refresh_keys()
    host.game.ui.shortcuts.rebuild()
    host.game.ui.refresh_keys()
