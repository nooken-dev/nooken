extends CanvasLayer
## Keyboard shortcut reference and editor above a live workspace.
const U = preload("res://ui/paint.gd")
const ROWS := 7
const KEYS := [
    ["Launcher","Space"],["All apps grid","Alt + Space"],["Keyboard shortcuts","K"],
    ["Focus mode · pause island and mute game","P"],["Focus a neighboring window","←  ↑  ↓  →"],
    ["Swap panes or move a floating window","Shift + arrows"],
    ["Flip the split or stack a Niri window","J"],["Float or tile this window","T"],
    ["Cycle window layouts","L"],["Reverse layout cycle","Alt + L"],
    ["Adjust width","−   /   ="],["Adjust height","Shift + −   /   ="],
    ["Small resize step · 25 px","Alt + −   /   ="],["Large resize step · 300 px","Ctrl + −   /   ="],
    ["Save width","Alt + Home"],["Restore width","Home"],
    ["Move a window","Left drag"],["Resize a window","Right drag"],
    ["Pan the Niri layout","Middle drag"],["Scroll Niri columns","Shift + wheel",true],
    ["Move the focused 3D screen","Shift + arrows"],
    ["Full screen inside Puffin Bay","F"],["Maximize with dock","Alt + F"],
    ["Minimize to dock","M"],
    ["Request window close","W   /   Q"],["Switch workspace","1 – 9   /   0"],
    ["Move window to workspace","Shift + 1 – 9   /   0"],["Send window and stay","Shift + Alt + 1 – 9   /   0"],
    ["Next or previous workspace","Tab   /   Shift + Tab"],["Previous workspace","Ctrl + Tab"],
    ["Open a terminal","Enter"],["Browser","Shift + B   /   Shift + Enter"],
    ["Files","Shift + F"],["Text editor","Shift + N"],["Calculator","Shift + Q"],
    ["T3 Code","Shift + A   /   Ctrl + Enter"],["Agent activity","Ctrl + X"],
    ["Select all in app","A"],["Copy, cut, paste in app","C   /   X   /   V"],
    ["Switch apps","Alt + Tab   /   Ctrl + F8",true],
    ["Launcher (alternate shortcut)","Ctrl + Alt + K",true],
    ["Open All apps","Ctrl + Alt + A",true],["Switch project from the island","Ctrl + Shift + 1 – 6",true],
    ["Apps and screen layout","F8"],["Desktop statistics","F9"],["Full screen · Puffin Bay","F11"],
    ["Back to island","Shift + Esc"],["Escape inside the app","Esc",true]
]
var space
var game
var desk
var editor
var _root: Control
var _entry: Tween
var _panel: PanelContainer
var _field: LineEdit
var _list: VBoxContainer
var _hint: Label
var _entries: Array[Dictionary] = []
var _selected := 0
var _offset := 0
var _suggestions: Array[Button] = []
var _return_token := ""
var _restore_key := false


func setup(manager) -> void:
    space = manager
    desk = space.desk
    game = desk.app
    name = "DesktopPalette"
    layer = 28
    _root = U.layer(self)
    _root.theme = U.theme()
    hide()


func open() -> void:
    var opening := not visible
    if opening:
        _return_token = desk.feeds.info(desk.selected).get("token","")
        _restore_key = desk.mode == desk.Mode.USE
        game.moving_view = false
        desk._blur()
    editor = null
    _reset_entry()
    show()
    U.clear(_root)
    var shade := U.panel(_root,&"desktop.launcher_shade",0)
    shade.mouse_filter = Control.MOUSE_FILTER_STOP
    U.fill(shade)
    shade.gui_input.connect(_outside)
    var center := U.center(_root)
    center.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.fill(center)
    _panel = U.sheet(center,U.PAPER,U.R_DIALOG,U.XL,U.XL)
    _panel.name = "KeyboardShortcuts"
    if opening: _entry = game.ui.open_popup(_root,center)
    if space.keys.bindings:
        editor = preload("res://desktop/key_editor.gd").new()
        editor.draw(self,_panel)
        return
    U.min_width(_panel,U.BOOK_WIDTH)
    var body := U.col(_panel,U.MD)
    var header := U.row(body,U.GAP)
    U.glyph(header,"keyboard",U.ICON,U.PINE)
    U.txt(header,L10n.text("Keyboard shortcuts"),U.HEADING,U.INK,U.HEAVY)
    U.gap(header)
    var on: bool = space.keys.alternate()
    var switcher := U.button(header,L10n.text("Use Ctrl + Alt    ")+(L10n.text("On") if on else L10n.text("Off")),_alias,U.MINT if on else U.FOG,U.PINE,"",U.COMPACT)
    switcher.name = "AlternatePrefix"
    switcher.tooltip_text = L10n.text("Use Ctrl + left Alt in place of Super when the host intercepts shortcuts.")
    U.round_btn(header,"close",L10n.text("Dismiss    Esc"),dismiss,U.COMPACT).name = "DismissPalette"
    _field = U.input(body,L10n.text("Filter by shortcut or action"),"",U.LARGE)
    _field.name = "ShortcutQuery"
    # The query opens focused. Replace the rim in place so that the rounded
    # corners stay concentric when moving between the field and header.
    _field.add_theme_stylebox_override("focus",U.focus_ring(U.R_SMALL,U.PINE,U.SELECT,true))
    _field.text_changed.connect(_search)
    _list = U.col(body,U.XS)
    U.bind_appearance(_list,^"custom_minimum_size:y",_list_height)
    _hint = U.trim(U.txt(body,"",U.CAPTION,U.SOFT,U.REGULAR))
    _field.grab_focus()
    _search("")


func _list_height() -> float:
    return ROWS * U.px(U.LARGE) + (ROWS - 1) * U.px(U.XS)


func _alias() -> void:
    space.keys.toggle_alternate()
    open()


func _outside(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        dismiss()


func dismiss(restore := true) -> void:
    if not visible: return
    editor = null
    hide()
    _reset_entry()
    U.clear(_root)
    _suggestions.clear()
    _entries.clear()
    if not restore: return
    if _restore_key and desk.mode == desk.Mode.USE and desk.feeds.info(desk.selected).get("token","") == _return_token:
        desk.restore_launcher_input()
    space.check_focus()


func _reset_entry() -> void:
    if _entry: _entry.kill()
    _entry = null
    _root.modulate.a = 1.


func _search(text: String) -> void:
    _entries.clear()
    var parts := text.strip_edges().to_lower().split(" ",false)
    for line in KEYS:
        var binding: String = ("" if line.size()>2 else "Super + ")+line[1]
        var terms: String = (line[0]+" "+binding).to_lower()
        if not Array(parts).all(func(p): return p in terms): continue
        _entries.append({"name":line[0],"tag":binding})
    _selected = 0
    _offset = 0
    _render()


func _render() -> void:
    U.clear(_list)
    _suggestions.clear()
    for i in range(_offset,mini(_entries.size(),_offset+ROWS)):
        var item := _entries[i]
        var button := U.button(_list,"",Callable(),U.CLEAR,U.INK,"",U.LARGE,0,U.R_CONTROL,U.SMALL)
        button.name = "Result"+str(i)
        button.focus_mode = Control.FOCUS_NONE
        button.accessibility_name = item.name+"   ·   "+item.tag
        button.tooltip_text = item.name
        _suggestions.append(button)
        var row := U.row(button)
        U.fill(row,U.GAP)
        U.stretch(U.trim(U.txt(row,item.name,U.SMALL)))
        U.badge(row,item.tag,&"desktop.launcher_tag",U.PINE,U.CAPTION)
    if not _entries:
        U.txt(_list,L10n.text("No matches. Try a shorter name."),U.BODY,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    _mark()


func _mark() -> void:
    for i in _suggestions.size():
        var chosen := _selected == _offset+i
        var button := _suggestions[i]
        button.add_theme_stylebox_override("normal",U.plate(U.MINT if chosen else U.CLEAR,U.R_SMALL,0,0,0,U.TEAL,U.FOCUS if chosen else 0))
        button.add_theme_stylebox_override("hover",U.plate(U.SEA,U.R_SMALL,0,0))
    var count := "%d / %d" % [(_selected+1 if _entries else 0),_entries.size()]
    var alt := "Ctrl + Alt can replace Super. Ctrl + Alt + / opens this list." if space.keys.alternate() else "Super is the Windows or Command key."
    _hint.text = count+"     "+alt


func key(event: InputEventKey) -> bool:
    if editor: return editor.key(event)
    var code := event.keycode
    if event.meta_pressed or event.ctrl_pressed or event.alt_pressed:
        var alias: bool = space.keys.alternate() and event.ctrl_pressed and event.alt_pressed and not space.keys.altgr(event)
        if not space.keys.bindings and (event.meta_pressed and code==KEY_K or alias and code==KEY_SLASH):
            if not event.echo: dismiss()
            return true
        return false
    var step := 0
    match code:
        KEY_ESCAPE:
            if not event.echo: dismiss()
            return true
        KEY_TAB: step = -1 if event.shift_pressed else 1
        KEY_UP: step = -1
        KEY_DOWN: step = 1
        KEY_PAGEUP: step = -ROWS
        KEY_PAGEDOWN: step = ROWS
        _: return false
    step_selection(step)
    return true


func step_selection(step: int) -> void:
    if _entries:
        _selected = clampi(_selected+step,0,_entries.size()-1)
        if _selected >= _offset + ROWS or _selected < _offset:
            _offset = clampi(_selected-(ROWS-1 if step>0 else 0),0,maxi(0,_entries.size()-ROWS))
            _render()
        else: _mark()
