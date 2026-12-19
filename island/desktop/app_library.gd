extends Node
## One launcher for every desk. The bridge enumerates Linux's application
## database off the main thread and keeps launch commands on the Linux side.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const COLS := 4
const PAGE := COLS * 4

var app
var space
signal indexed
var pending := false
var _rescan := false
var shortcuts = preload("res://desktop/app_shortcuts.gd").new()
var problem := ""
var _poll := 0.
var _catalog_revision := ""
var _owner := ""
var _extra := false
var _slot := -1
var _results := []
var _cards: Array[Button] = []
var _selected := 0
var _live := {}
var _query: LineEdit
var _count: Label
var _detail: Label
var _grid: GridContainer
var _open_mode: Button
var _new_mode: Button
var _prev: Button
var _next: Button
var _refresh: Button
var _browsers: HBoxContainer

func setup(controller) -> void:
    app = controller
    space = app.monitors.workspace
    app.pages.app_library = present
    if OS.get_name()=="Linux": shortcuts.setup(app)
    set_process(false)
    refresh()

func refresh(after_edit := false) -> void:
    if pending:
        _rescan = _rescan or after_edit
        return
    _reply(app.feeds._call("catalog",-1,_catalog_revision))

func _process(dt: float) -> void:
    _poll -= dt
    if _poll <= 0.: _reply(app.feeds._call("catalog_poll",-1,_catalog_revision))

func _reply(reply: Dictionary) -> void:
    _poll = .08
    pending = reply.get("pending",false)
    set_process(pending)
    problem = reply.get("error","")
    var before := Apps.revision
    if reply.has("apps"):
        Apps.update(reply.apps,reply.get("icons",{}))
        _catalog_revision = str(int(reply.get("revision",0)))
    if not pending: Apps.refresh_icons()
    if app.mode == "app_library" and is_instance_valid(_query):
        if Apps.revision != before:
            _find(_query.text,true)
            _browser_choices()
        _status()
    if _rescan and not pending:
        _rescan = false
        refresh()
    if not pending: indexed.emit()
    if before != Apps.revision:
        space.refresh_dock()
        if app.monitors.mode == app.monitors.Mode.PICK:
            app.monitors.controls.populate_shortcuts()
        if app.mode == "corner_preset":
            app.modules.studio.workspaces._redraw()

func present(params: Dictionary) -> void:
    _owner = params.get("owner",space.computer)
    _extra = params.get("new",false)
    _slot = int(params.get("slot",-1))
    _live.clear()
    for info: Dictionary in space.windows_at(_owner):
        _live[info.kind] = int(_live.get(info.kind,0))+1
    app.ui.dim(.34)
    var sheet := U.sheet(app.ui.overlay,U.PAPER,U.R_FRAME,U.XXL,U.XL)
    sheet.name = "AppLibrary"
    U.anchor(sheet,Control.PRESET_CENTER,Vector2(862,735))
    var body := U.col(sheet,U.MD)
    var top := U.row(body)
    U.texture(top,app.ui.badge("all_apps"),U.ICON_HERO)
    var namebox := U.stretch(U.col(top,U.TIGHT))
    U.txt(namebox,"All apps",U.TITLE,U.INK,U.HEAVY)
    U.trim(U.txt(namebox,space.title(_owner),U.SMALL,U.PINE))
    _open_mode = U.button(top,"Open or resume",_mode.bind(false),U.WHITE,U.PINE,"",U.TOOL)
    _new_mode = U.button(top,"New window",_mode.bind(true),U.WHITE,U.PINE,"plus",U.TOOL)
    _new_mode.name = "LibraryNew"
    _open_mode.name = "LibraryResume"
    U.badge_button(top,"close","Back    Esc",app.back,U.TOOL).name = "CloseLibrary"
    var search := U.row(body,U.GAP)
    _query = U.input(search,"Find an app by name or keyword",params.get("query",""),U.LARGE)
    _query.name = "SearchApps"
    _query.text_changed.connect(_find)
    _query.text_submitted.connect(func(_text): _submit())
    _refresh = U.round_btn(search,"reload","Refresh apps and custom icons    F5",refresh,U.ACTION,U.MINT,U.PINE)
    _refresh.name = "RefreshApps"
    var icons := U.button(search,"Icon folder",_open_icons,U.MINT,U.PINE,"folder", U.TOOL)
    icons.tooltip_text = "Save an image named after an app, then press F5.\n" + Apps.Icons.folder()
    if app.pages.has("app_shortcuts"):
        var more := U.button(search,"Add app",app.open.bind("app_shortcuts"),U.MINT,U.PINE,"plus", U.TOOL)
        more.name = "ManageShortcuts"
        more.tooltip_text = "Add or remove shortcuts to installed programs without a Linux launcher"
    var header := U.row(body,U.SM)
    _count = U.stretch(U.txt(header,"",U.SMALL,U.INK,U.HEAVY))
    _prev = U.round_btn(header,"back","Previous page    Page Up",_page.bind(-1),U.DENSE,U.FOG,U.PINE)
    _prev.name = "PreviousApps"
    _next = U.round_btn(header,"right","Next page    Page Down",_page.bind(1),U.DENSE,U.FOG,U.PINE)
    _next.name = "NextApps"
    var area := U.stretch(U.col(body,0),true)
    _grid = U.grid(area,COLS,U.SM)
    _grid.name = "InstalledApps"
    _detail = U.trim(U.txt(body,"",U.SMALL,U.SOFT,U.REGULAR))
    _browsers = U.row(body,U.SNUG)
    _browser_choices()
    _mode(_extra)
    _find(_query.text)
    _query.caret_column = _query.text.length()
    refresh()
    app.ui.set_window_panel(sheet)

func _open_icons() -> void:
    var folder := Apps.Icons.folder()
    if DirAccess.make_dir_recursive_absolute(folder) == OK:
        var explorer := "/mnt/c/Windows/explorer.exe"
        if OS.has_environment("WSL_DISTRO_NAME") and FileAccess.file_exists(explorer):
            var windows_path := []
            if OS.execute("/usr/bin/wslpath", ["-w", folder], windows_path) == 0 \
                    and OS.create_process(explorer, [windows_path[0].strip_edges()]) > 0:
                return
        if OS.shell_open(folder) == OK: return
    app.toast("Could not open the icon folder at " + folder, "folder")

func _mode(extra: bool) -> void:
    _extra = extra
    for b: Button in [_open_mode,_new_mode]:
        var chosen := (b == _new_mode) == _extra
        b.add_theme_stylebox_override("normal",U.plate(U.MINT if chosen else U.WHITE,U.R_CONTROL,U.MD,0))
        b.add_theme_stylebox_override("hover",U.plate(U.SEA if chosen else U.FOG,U.R_CONTROL,U.MD,0))
        b.accessibility_name = b.text+(" selected" if chosen else "")
    _query.grab_focus()
    _status()

func _status() -> void:
    _refresh.disabled = pending
    var start := _selected - _selected % PAGE
    var n := _results.size()
    _count.text = "%d app%s" % [n,"" if n == 1 else "s"]
    if n > PAGE: _count.text += "    ·    %d–%d" % [start+1,mini(n,start+PAGE)]
    if pending: _count.text += "    ·    Checking for apps…"
    if _extra:
        _detail.text = "Opens another window. Browsers on this computer use separate profiles." if space.sessions.scoped(_owner) else "Opens another window with the shared app profile."
    else: _detail.text = "Choose an app to open it or return to its last window."
    if problem: _detail.text = problem
    _detail.tooltip_text = _detail.text

func _browser_choices() -> void:
    U.clear(_browsers)
    _browsers.visible = Apps.available("chrome")
    if not _browsers.visible: return
    var choice: String = "Open links on this computer with" if space.sessions.scoped(_owner) else "Open shared browser links with"
    U.stretch(U.txt(_browsers,choice,U.SMALL))
    for kind: String in ["firefox","chrome"]:
        var on: bool = kind == space.browser(_owner)
        var label := Apps.display_name(kind)
        var b := U.button(_browsers,label,_choose_browser.bind(kind),U.MINT if on else U.WHITE,U.PINE,"check" if on else "",U.TOOL)
        b.name = "Default"+kind.capitalize()
        b.accessibility_name = label+(" selected" if on else "")
        b.tooltip_text = "Use "+label+" for links and browser shortcuts"

func _choose_browser(kind: String) -> void:
    space.set_browser(_owner,kind)
    _browser_choices()
    _query.grab_focus()

func _find(query: String, preserve := false) -> void:
    var old: String = _results[_selected][0] if preserve and _results else ""
    _results = Apps.matches(query)
    _selected = maxi(0,_results.find_custom(func(entry):return entry[0]==old)) if old else 0
    _draw_page()

func _draw_page() -> void:
    U.clear(_grid)
    _cards.clear()
    var first := _selected - _selected % PAGE
    _prev.visible = _results.size() > PAGE
    _next.visible = _prev.visible
    _prev.disabled = first == 0
    _next.disabled = first + PAGE >= _results.size()
    _grid.columns = COLS if _results else 1
    if not _results:
        var empty := U.col(U.sheet(_grid,U.WHITE,U.R_CARD,U.XXL,U.SECTION),U.GAP,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(empty.get_parent())
        U.glyph(empty,"find",U.ICON_FEATURE,U.PINE).size_flags_horizontal = U.MID
        U.txt(empty,"No matching apps",U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        U.txt(empty,"Try another name or refresh after installing a Linux app.",U.SMALL,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    for i in range(first,mini(first + PAGE,_results.size())):
        var entry: Array = _results[i]
        var kind: String = entry[0]
        var label := Apps.display_name(kind)
        var button := U.button(_grid,"",_open.bind(kind),U.WHITE,U.INK,"",U.TILE_SM,0,U.R_CARD)
        button.name = "App_"+kind
        button.set_meta("app_id",kind)
        button.accessibility_name = label
        button.tooltip_text = label
        U.stretch(button)
        var box := U.col(button,U.XS,BoxContainer.ALIGNMENT_CENTER)
        U.fill(box,U.SNUG)
        U.texture(box,app.ui.badge(entry[2]),U.ICON_HERO).size_flags_horizontal = U.MID
        U.trim(U.txt(box,label,U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
        if _live.has(kind):
            var badge := U.badge(button,str(_live[kind])+" open",U.MINT,U.PINE,U.MICRO)
            U.anchor(badge,Control.PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-6,6))
            button.tooltip_text += "   ·   %d open" % _live[kind]
        _cards.append(button)
    # Empty grid columns must still occupy their share of a full row.
    if _cards and _cards.size() < COLS:
        for _i in range(COLS-_cards.size()):
            U.stretch(U.gap(_grid,U.HAIR,U.HAIR))
    _highlight()
    _status()

func _highlight() -> void:
    for i in _cards.size():
        var selected := _selected % PAGE == i
        _cards[i].add_theme_stylebox_override("normal",U.plate(U.SEA if selected else U.WHITE,U.R_CONTROL,0,0,0,U.TEAL,U.FOCUS if selected else 0))

func _select(index: int) -> void:
    if not _results: return
    var previous := _selected - _selected % PAGE
    _selected = clampi(index,0,_results.size()-1)
    if _selected - _selected % PAGE != previous: _draw_page()
    else: _highlight()
    _query.grab_focus()

func _page(by: int) -> void:
    _select(_selected - _selected % PAGE + by * PAGE)

func shortcut(event: InputEventKey) -> bool:
    match event.keycode:
        KEY_UP: _select(_selected-COLS)
        KEY_DOWN: _select(_selected+COLS)
        KEY_LEFT,KEY_RIGHT:
            if _query.text and not event.alt_pressed: return false
            _select(_selected + (1 if event.keycode == KEY_RIGHT else -1))
        KEY_PAGEUP: _page(-1)
        KEY_PAGEDOWN: _page(1)
        KEY_F5:
            if not event.echo: refresh()
        KEY_ESCAPE:
            if not event.echo: app.back()
        KEY_ENTER,KEY_KP_ENTER:
            if not event.echo: _submit(event.shift_pressed)
        _: return false
    return true

func _submit(extra := false) -> void:
    if _results: _open(_results[_selected][0],extra)

func _open(kind: String, extra := false) -> void:
    if not space.launch(kind,_owner,_extra or extra,_slot):
        refresh()
        _query.grab_focus()
