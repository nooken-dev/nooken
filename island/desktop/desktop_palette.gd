extends CanvasLayer
## Small keyboard-first menu that can sit above live clients without changing
## the current corner, the game navigation trail, or an application's slot.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const ROWS := 7
const ACTIONS := [
    ["All apps","grid","grid"],["Keyboard shortcuts","keys","keyboard"],["Find across computers","find","find"],
    ["Focus mode","focus","moon"],["Files","files","folder"],["Dwindle layout","dwindle","dwindle"],
    ["Floating layout","floating","floating"],["Tiled layout","tiled","tiled"],["Niri layout","niri","niri"]
]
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
    ["Find windows and chats across corners","Ctrl + Alt + K",true],
    ["Open All apps","Ctrl + Alt + A",true],["Switch project from the island","Ctrl + Shift + 1 – 6",true],
    ["Apps and screen layout","F8"],["Desktop statistics","F9"],["Full screen · Puffin Bay","F11"],
    ["Back to island","Shift + Esc"],["Escape inside the app","Esc",true]
]
var space
var game
var desk
var kind := ""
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
var _candidates: Array[Dictionary] = []
var _catalog_revision := -1


func setup(manager) -> void:
    space = manager
    desk = space.desk
    game = desk.app
    name = "DesktopPalette"
    layer = 28
    _root = U.layer(self)
    _root.theme = U.theme()
    hide()


func open(page := "launcher") -> void:
    var opening := not visible
    var changed := kind != page
    if opening:
        _return_token = desk.feeds.info(desk.selected).get("token","")
        _restore_key = desk.mode == desk.Mode.USE
        game.moving_view = false
        desk._blur()
    kind = page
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
    _panel.name = "Launcher" if kind=="launcher" else "KeyboardShortcuts"
    if opening or changed:
        _entry = game.ui.open_popup(_root if opening else center,center)
    if kind == "keys" and space.keys.bindings:
        editor = preload("res://desktop/key_editor.gd").new()
        editor.draw(self,_panel)
        return
    U.min_width(_panel,U.BOOK_WIDTH)
    var body := U.col(_panel,U.MD)
    var header := U.row(body,U.GAP)
    if kind == "launcher":
        U.texture(header,game.ui.badge("launcher"),U.ICON_FEATURE)
    else:
        U.glyph(header,"keyboard",U.ICON,U.PINE)
    U.txt(header,"Launcher" if kind=="launcher" else "Keyboard shortcuts",U.HEADING,U.INK,U.HEAVY)
    U.gap(header)
    if kind=="launcher":
        U.badge(header,"Workspace "+str(space.pages.current()),U.MINT,U.PINE,U.CAPTION)
        U.badge_button(header,"all_apps","All apps    "+space.keys.hint("app_library","Super + Alt + Space"),_grid,U.COMPACT).name = "LaunchGrid"
        U.round_btn(header,"keyboard" if space.keys.bindings else "help","Keyboard shortcuts    "+space.keys.hint("keys","Super + K"),open.bind("keys"),U.COMPACT,U.FOG,U.PINE)
    else:
        var on: bool = space.keys.alternate()
        var switcher := U.button(header,"Use Ctrl + Alt    "+("On" if on else "Off"),_alias,U.MINT if on else U.FOG,U.PINE,"",U.COMPACT)
        switcher.name = "AlternatePrefix"
        switcher.tooltip_text = "Use Ctrl + left Alt in place of Super when the host intercepts shortcuts."
    U.round_btn(header,"close","Dismiss    Esc",dismiss,U.COMPACT).name = "DismissPalette"
    _field = U.input(body,"Search installed apps and open windows" if kind=="launcher" else "Filter by shortcut or action","",U.LARGE)
    _field.name = "LauncherQuery"
    # The query opens focused. Replace the rim in place so that the rounded
    # corners stay concentric when moving between the field and header.
    _field.add_theme_stylebox_override("focus",U.focus_ring(U.R_SMALL,U.PINE,U.SELECT,true))
    _field.text_changed.connect(_search)
    _list = U.col(body,U.XS)
    U.bind_appearance(_list,^"custom_minimum_size:y",_list_height)
    _hint = U.trim(U.txt(body,"",U.CAPTION,U.SOFT,U.REGULAR))
    _field.grab_focus()
    if kind == "launcher":
        _index()
        game.modules.app_library.refresh()
        if game.modules.app_library.pending and not game.modules.app_library.indexed.is_connected(_updated):
            game.modules.app_library.indexed.connect(_updated,CONNECT_ONE_SHOT)
    _search("")


func _list_height() -> float:
    return ROWS * U.px(U.LARGE) + (ROWS - 1) * U.px(U.XS)


func has_query() -> bool:
    return visible and kind == "launcher" and not _field.text.is_empty()


func _updated() -> void:
    if visible and kind=="launcher" and _catalog_revision!=Apps.revision:
        _index()
        _search(_field.text)


func _alias() -> void:
    space.keys.toggle_alternate()
    open("keys")


func _outside(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        dismiss()


func _grid() -> void:
    dismiss(false)
    game.open("app_library",{"owner":space.launch_owner()})


func dismiss(restore := true) -> void:
    if not visible: return
    editor = null
    hide()
    _reset_entry()
    kind = ""
    U.clear(_root)
    _suggestions.clear()
    _entries.clear()
    _candidates.clear()
    if not restore: return
    if _restore_key and desk.mode == desk.Mode.USE and desk.feeds.info(desk.selected).get("token","") == _return_token:
        desk.focus_screen(desk.selected,desk.close_up)
    space.check_focus()


func _reset_entry() -> void:
    if _entry: _entry.kill()
    _entry = null
    _root.modulate.a = 1.


func _index() -> void:
    _candidates.clear()
    _catalog_revision = Apps.revision
    var running := {}
    for info: Dictionary in space.windows_at(space.computer):
        var slot: int = space.slot_for(info.token)
        var label: String = space.sessions.window_title(info)
        var app_name := Apps.display_name(info.kind)
        var tag := "Detached" if slot == -1 else ("Minimized" if space.hidden(slot) else "Open")
        if slot >= 0: tag += "   ·   "+str(space.pages.number(slot))
        _candidates.append({"name":label,"app":info.kind,"icon":Apps.choice(info.kind)[2],
            "tag":tag,"token":info.token,"terms":app_name+" "+Apps.keywords(info)})
        running[info.kind] = true
    for item in Apps.entries():
        var label := Apps.display_name(item[0])
        _candidates.append({"name":label,"app":item[0],"icon":item[2],"tag":"New window" if running.has(item[0]) else "App",
            "terms":Apps.keywords({"kind":item[0]})})
    for item in ACTIONS:
        var terms: String = item[1]
        if terms=="files":
            if Apps.available("nautilus"): continue
            terms += " finder folders file manager explorer documents"
        if terms=="niri": terms += " scroll scrolling columns tiling"
        if terms=="focus": terms += " quiet freeze performance work pause mute"
        if terms=="keys": terms += " hotkeys bindings guide"
        _candidates.append({"name":item[0],"cmd":item[1],"icon":item[2],"tag":"Action","terms":terms})

func _search(text: String) -> void:
    _entries.clear()
    var q := text.strip_edges().to_lower()
    var parts := q.split(" ",false)
    if kind == "keys":
        for line in KEYS:
            var binding: String = ("" if line.size()>2 else "Super + ")+line[1]
            if parts.size() and not Array(parts).all(func(p):return p in (line[0]+" "+binding).to_lower()): continue
            _entries.append({"name":line[0],"tag":binding})
    else:
        for item in _candidates:
            var label := str(item.name).to_lower()
            var both := label+" "+str(item.terms).to_lower()
            if not Array(parts).all(func(p):return p in both or p.is_subsequence_of(label)): continue
            var rank := 0 if not q or label.begins_with(q) else (1 if q in label else (2 if q in both else 3))
            if item.has("token") and str(Apps.display_name(item.app)).to_lower().begins_with(q): rank = 0
            if q=="finder" and (item.get("app")=="nautilus" or item.get("cmd")=="files"): rank = -1
            item.rank = rank
            _entries.append(item)
        if q: _entries.sort_custom(_before)
    _selected = 0
    _offset = 0
    _render()


func _before(a: Dictionary,b: Dictionary) -> bool:
    if a.rank != b.rank: return a.rank < b.rank
    if a.has("token") != b.has("token"): return a.has("token")
    return a.name.naturalnocasecmp_to(b.name) < 0


func _render() -> void:
    U.clear(_list)
    _suggestions.clear()
    for i in range(_offset,mini(_entries.size(),_offset+ROWS)):
        var item := _entries[i]
        var button := U.button(_list,"",_choose.bind(i,false),U.CLEAR,U.INK,"",U.LARGE,0,U.R_CONTROL,U.SMALL)
        button.name = "Result"+str(i)
        button.focus_mode = Control.FOCUS_NONE
        button.accessibility_name = item.name+"   ·   "+item.tag
        button.tooltip_text = item.name
        _suggestions.append(button)
        var row := U.row(button)
        U.fill(row,U.GAP)
        if item.has("app"):
            U.texture(row,desk.controls._icon(item.icon),U.ICON_LG).size_flags_vertical = U.MID
        elif item.has("icon"):
            U.glyph(row,item.icon,U.ICON,U.PINE)
        U.stretch(U.trim(U.txt(row,item.name,U.SMALL)))
        U.badge(row,item.tag,&"desktop.launcher_tag",U.PINE,U.CAPTION)
    if not _entries:
        U.txt(_list,"No matches. Try a shorter name.",U.BODY,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    _mark()


func _mark() -> void:
    for i in _suggestions.size():
        var chosen := _selected == _offset+i
        var button := _suggestions[i]
        button.add_theme_stylebox_override("normal",U.plate(U.MINT if chosen else U.CLEAR,U.R_SMALL,0,0,0,U.TEAL,U.FOCUS if chosen else 0))
        button.add_theme_stylebox_override("hover",U.plate(U.SEA,U.R_SMALL,0,0))
    var count := "%d / %d" % [(_selected+1 if _entries else 0),_entries.size()]
    if kind=="keys":
        var alt := "Ctrl + Alt can replace Super. Ctrl + Alt + / opens this list." if space.keys.alternate() else "Super is the Windows or Command key."
        _hint.text = count+"     "+alt
    else:
        _hint.text = count+"      ↑ ↓   Choose      Enter   Open      Shift + Enter   New window      Esc   Back"


func key(event: InputEventKey) -> bool:
    if editor: return editor.key(event)
    var code := event.keycode
    var alias: bool = not event.meta_pressed and space.keys.alternate() and event.ctrl_pressed and event.alt_pressed and not space.keys.altgr(event)
    if space.keys.bindings:
        if event.meta_pressed or event.ctrl_pressed or event.alt_pressed: return false
        if space.keys.bindings.lookup(event) in ["launcher","keys","app_library","all_apps"] and event.unicode < 32: return false
    elif event.meta_pressed or alias:
        if code==KEY_SPACE and event.meta_pressed and event.alt_pressed:
            if not event.echo: _grid()
            return true
        if code==KEY_SPACE or code==(KEY_SLASH if alias else KEY_K):
            if not event.echo:
                var next := "launcher" if code == KEY_SPACE else "keys"
                if next == kind: dismiss()
                else: open(next)
            return true
        return false
    var step := 0
    match code:
        KEY_ESCAPE:
            if not event.echo: dismiss()
            return true
        KEY_ENTER,KEY_KP_ENTER:
            if not event.echo: _choose(_selected,event.shift_pressed)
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


func _choose(i: int, fresh: bool) -> void:
    if kind != "launcher" or i < 0 or i >= _entries.size(): return
    var item := _entries[i]
    if item.has("app"):
        var success: bool
        if item.has("token") and not fresh:
            success = space.attach(item.token)
        else:
            success = space.launch(item.app,space.launch_owner(),true)
        if success:
            dismiss(false)
        else:
            _hint.text = "Couldn’t open that window. Check the app and available screens."
            _field.grab_focus()
        return
    match item.cmd:
        "keys": open("keys")
        "grid": _grid()
        "find":
            dismiss(false)
            game.open("quick_find")
        "files":
            if not space.keys.open_files() and visible:
                _hint.text = "Couldn’t start Files. Check the available screens and try again."
                _field.grab_focus()
        "focus":
            var on: bool = not game.work_focus.active
            dismiss(false)
            space.set_focus(on)
            if space.showing: desk.focus_screen(desk.selected)
        _:
            space.set_layout(item.cmd)
            dismiss()
