extends RefCounted
## A page of the desktop palette, so the same Wayland focus token is kept
## while searching, capturing a shortcut or resolving a conflict.
const U = preload("res://ui/paint.gd")
const Bindings = preload("res://desktop/keybindings.gd")
const PAGE := 8
const ICONS := {"launcher":"find", "keys":"keyboard", "all_apps":"laptop", "quick_find":"find",
    "focus":"moon", "screens":"split", "stats":"sliders", "fullscreen":"full", "back":"back",
    "terminal":"terminal", "files":"folder", "browser":"browser", "browser_enter":"browser",
    "editor":"edit", "agent":"agent", "copy":"copy", "close":"close", "close_q":"close",
    "minimize":"minus", "fill":"full", "next":"right", "prev":"left", "split":"dwindle",
    "power":"power", "wifi":"wifi", "bluetooth":"bluetooth", "sound":"volume", "clock":"clock",
    "lock":"lock", "phone":"phone", "visor":"visor", "bag":"bag", "camera":"camera", "build":"build",
    "watch":"clock", "help":"help", "settings":"settings", "capture":"camera", "home":"home"}
var palette
var model: Bindings
var _query: LineEdit
var _nav: VBoxContainer
var _options: HBoxContainer
var _list: VBoxContainer
var _footer: HBoxContainer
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


func draw(host, panel: Control) -> void:
    palette = host
    model = host.space.keys.bindings
    panel.custom_minimum_size.x = 920
    var body := U.col(panel,U.MD)
    var header := U.row(body,U.GAP)
    U.glyph(header,"keyboard",U.ICON_LG,U.PINE)
    U.txt(header,L10n.text("Keyboard shortcuts"),U.HEADING,U.INK,U.HEAVY)
    U.gap(header)
    U.txt(header,L10n.text("Super key"),U.SMALL,U.SOFT)
    _options = U.row(U.sheet(header,U.FOG,U.R_CONTROL,U.XS,U.XS),U.XXS)
    _prefixes()
    U.round_btn(header,"close",L10n.text("Close shortcuts    Esc"),palette.dismiss,U.TOOL,U.FOG,U.PINE).name = "DismissPalette"
    var columns := U.row(body)
    _nav = U.col(columns,U.XS)
    _nav.custom_minimum_size.x = 188
    var right := U.col(columns,U.SM)
    U.stretch(right)
    _query = U.input(right,L10n.text("Search actions or keys, like browser or Win + Shift"),"",U.ACTION)
    _query.name = "ShortcutSearch"
    _query.text_changed.connect(_search)
    _list = U.col(right,U.XS)
    _list.custom_minimum_size.y = PAGE * 50 - 5
    _footer = U.row(right,U.SM)
    var bottom := U.row(body)
    U.glyph(bottom,"edit",U.ICON_MD,U.PINE)
    _hint = U.trim(U.txt(bottom,"",U.SMALL,U.SOFT,U.REGULAR))
    U.button(bottom,L10n.text("Restore defaults"),_reset_all,U.FOG,U.INK,"reload",U.COMPACT).name = "ResetKeybindings"
    _filter()
    _query.grab_focus()


func _prefixes() -> void:
    U.clear(_options)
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
    var choices := {"All shortcuts":"list"}
    choices.merge(Bindings.GROUPS)
    if not model.work_corners_enabled:
        choices.erase("Corners")
        if _group == "Corners": _group = "All shortcuts"
    choices["Customized"] = "edit"
    for group: String in choices:
        var selected := _group == group
        var b := U.button(_nav,group,_select_group.bind(group),U.MINT if selected else U.CLEAR,
            U.PINE if selected else U.INK,choices[group],U.COMPACT,null,null,U.SMALL)
        b.name = "Group" + group.replace(" ","")
        b.alignment = HORIZONTAL_ALIGNMENT_LEFT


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
    for id: String in model.bindings:
        var pages: Dictionary = palette.space.desk.app.pages
        if id in ["phone", "camera", "capture"] and not pages.has("camera" if id == "capture" else id): continue
        var row: Dictionary = model.rows[id]
        if _group == "Customized":
            if not model.customized(id): continue
        elif _group != "All shortcuts" and row.group != _group: continue
        var words := ("%s %s %s" % [row.group,row.title,model.label(model.active_code(id))]).to_lower()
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
    var first := _selected - _selected % PAGE
    var end := mini(first + PAGE,_matches.size())
    if _matches.is_empty():
        var empty := U.col(U.center(_list),U.GAP,BoxContainer.ALIGNMENT_CENTER)
        U.txt(empty,L10n.text("No custom shortcuts yet") if _group == "Customized" else L10n.text("No matching shortcuts"),U.BODY,U.SOFT)
        U.button(empty,L10n.text("Show all shortcuts"),_select_group.bind(L10n.text("All shortcuts")),U.MINT,U.PINE,"list",U.TOOL)
    for index in range(first,end):
        var id := _matches[index]
        var row: Dictionary = model.rows[id]
        var code := model.active_code(id)
        var custom := model.customized(id)
        var button := U.button(_list,"",_edit.bind(id),U.SEA if index == _selected else U.WHITE,U.INK,"",U.ACTION,0)
        button.name = "Bind_" + id
        button.accessibility_name = row.title + "    " + model.label(code)
        button.tooltip_text = row.group + L10n.text("    ·    Change shortcut")
        var line := U.row(button,U.SM)
        U.fill(line)
        line.mouse_filter = Control.MOUSE_FILTER_IGNORE
        U.gap(line,U.SNUG)
        var symbol: String = ICONS.get(id,Bindings.GROUPS[row.group])
        U.glyph(line,symbol,U.ICON_MD,U.PINE if index == _selected or custom else U.SOFT)
        U.trim(U.txt(line,row.title,U.SMALL))
        if custom: U.badge(line,L10n.text("Edited"),U.MINT,U.PINE,U.MICRO)
        if code:
            for part in model.label(code).split(" + "):
                U.key(line,part,U.DARK,U.WHITE)
        else: U.txt(line,L10n.text("Unassigned"),U.CAPTION,U.SOFT)
        U.gap(line,U.SNUG)
    U.txt(_footer,(L10n.text("%d – %d  of  %d") % [first+1,end,_matches.size()]) if _matches else L10n.text("0 results"),U.CAPTION,U.SOFT)
    U.gap(_footer)
    var previous := U.round_btn(_footer,"left",L10n.text("Previous page    Page Up"),_move.bind(-PAGE),U.DENSE,U.FOG,U.PINE)
    previous.disabled = first == 0
    var next := U.round_btn(_footer,"right",L10n.text("Next page    Page Down"),_move.bind(PAGE),U.DENSE,U.FOG,U.PINE)
    next.disabled = end >= _matches.size()


func _move(step: int) -> void:
    if _matches.is_empty(): return
    _selected = clampi(_selected + step,0,_matches.size()-1)
    _render()
    _query.grab_focus()


func key(event: InputEventKey) -> bool:
    if event.get_modifiers_mask(): return false
    match event.keycode:
        KEY_ESCAPE: palette.dismiss()
        KEY_UP: _move(-1)
        KEY_DOWN: _move(1)
        KEY_PAGEUP: _move(-PAGE)
        KEY_PAGEDOWN: _move(PAGE)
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
    if event.pressed: _move(-PAGE if event.button_index == MOUSE_BUTTON_WHEEL_UP else PAGE)
    return true


func recording() -> bool:
    return is_instance_valid(_modal)


func _dialog(title: String) -> VBoxContainer:
    _query.release_focus()
    _modal = U.panel(palette._root,&"desktop.shortcut_editor_shade",0)
    _modal.mouse_filter = Control.MOUSE_FILTER_STOP
    U.fill(_modal)
    var center := U.center(_modal)
    U.fill(center)
    var sheet := U.sheet(center,U.PAPER,U.R_GROUP,U.XXL,U.XL)
    sheet.name = "ShortcutDialog"
    sheet.custom_minimum_size.x = 518
    var col := U.col(sheet,U.LG)
    var heading := U.row(col,U.GAP)
    U.glyph(heading,"keyboard",U.ICON,U.PINE)
    U.txt(heading,title,U.LEAD,U.INK,U.HEAVY)
    U.gap(heading)
    U.round_btn(heading,"close",L10n.text("Cancel    Esc"),_cancel,U.DENSE,U.FOG,U.PINE).name = "CancelBinding"
    return col


func _edit(id: String) -> void:
    _capture = id
    _pending = -1
    var row: Dictionary = model.rows[id]
    var col := _dialog(row.title)
    var current := U.row(col,U.GAP)
    U.txt(current,L10n.text("Current shortcut"),U.SMALL,U.SOFT)
    U.gap(current)
    _current_value = U.badge(current,model.label(model.active_code(id)),U.MINT,U.PINE).get_child(0)
    var prompt := L10n.text("Press the new shortcut. Esc cancels.")
    match row.scope:
        "drag": prompt = L10n.text("Hold a modifier and click the left or right mouse button.")
        "wheel": prompt = L10n.text("Hold a modifier and scroll up or down.")
        "motion": prompt = L10n.text("Press one key without modifiers. Esc cancels.")
    _message = U.wrap(U.txt(U.sheet(col,U.WHITE,U.R_CONTROL,U.LG,U.MD),prompt,U.SMALL,U.PINE))
    _message.name = "RecordingPrompt"
    _message.custom_minimum_size.y = 54
    var actions := U.row(col,U.SM)
    U.button(actions,L10n.text("Unassign"),_save.bind(0),U.FOG,U.INK,"minus", U.COMPACT).name = "ClearBinding"
    _default_button = U.button(actions,L10n.text("Default"),_use_default,U.FOG,U.INK,"reload", U.COMPACT)
    _default_button.name = "DefaultBinding"
    _default_button.tooltip_text = model.label(model.default_code(id))
    U.gap(actions)
    var replace := U.button(actions,L10n.text("Replace"),_replace,U.PINE,U.WHITE,"check", U.COMPACT)
    replace.name = "ReplaceBinding"
    replace.hide()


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
        _modal.find_child("ReplaceBinding",true,false).hide()
        _message.text = L10n.text("Shortcuts changed. Press the combination again to check it.")


func record(event: InputEventKey) -> void:
    if event.echo: return
    if event.keycode == KEY_ESCAPE and not event.get_modifiers_mask():
        _cancel()
        return
    if not _capture or event.keycode in [KEY_CTRL,KEY_META,KEY_ALT,KEY_SHIFT]: return
    if palette.space.keys.altgr(event):
        _message.text = L10n.text("Right Alt is reserved for typing. Use left Alt.")
        return
    _propose(model.chord(event))


func _propose(code: int) -> void:
    _pending = -1
    var button: Button = _modal.find_child("ReplaceBinding",true,false)
    button.hide()
    if not model.valid(_capture,code):
        _message.text = L10n.text("Choose a modified mouse gesture.") if model.rows[_capture].scope in ["drag","wheel"] else L10n.text("Choose a different key for this action.")
        return
    var other := model.conflicts(_capture,code)
    var app: String = palette.space.app_keys.bound_app(model.translate(code)) if _uses_app_keys() else ""
    if other or app:
        _pending = code
        var titles := PackedStringArray()
        for action in other: titles.append("“%s”" % model.rows[action].title)
        if app: titles.append("“%s”" % palette.space.app_keys.Apps.display_name(app))
        _message.text = L10n.text("%s is already assigned. Replace will clear %s.") % [model.label(code)," and ".join(titles)]
        button.show()
        return
    _save(code)


func _replace() -> void:
    if _pending > 0: _save(_pending)


func _save(code: int) -> void:
    var title: String = model.rows[_capture].title
    if code and _uses_app_keys(): palette.space.app_keys.clear_app(model.translate(code))
    model.assign(_capture,code)
    _cancel()
    _changed(title + "    ·    " + model.label(code))

func _uses_app_keys() -> bool:
    return model.rows[_capture].scope not in ["build","drag","wheel"]


func _reset_all() -> void:
    var box := _dialog(L10n.text("Restore all keyboard shortcuts?"))
    U.wrap(U.txt(box,L10n.text("This clears your custom shortcuts and restores the configured defaults, including the Super key."),U.SMALL))
    var actions := U.row(box,U.GAP,BoxContainer.ALIGNMENT_END)
    U.button(actions,L10n.text("Cancel"),_cancel,U.FOG,U.INK)
    U.button(actions,L10n.text("Restore defaults"),_restore,U.PINE,U.WHITE,"reload").name = "ConfirmKeyReset"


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
    _query.grab_focus()


func _changed(message: String) -> void:
    _filter(true)
    _hint.text = message
    palette.space.dock._last = ""
    palette.space.refresh_dock()
    for view in palette.space.views.values(): view.refresh_keys()
    palette.game.ui.shortcuts.rebuild()
    palette.game.ui.refresh_keys()
