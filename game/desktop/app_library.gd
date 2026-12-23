extends Node
## One launcher for every desk. The bridge enumerates Linux's application
## database off the main thread and keeps launch commands on the Linux side.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const COLS := 4
const GRID_ROWS := 4
const LIST_ROWS := 7
const VIEWS := ["grid", "list"]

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
var _view := "grid"
var _columns := COLS
var _query: LineEdit
var _count: Label
var _error: Label
var _empty: Label
var _scroll: ScrollContainer
var _grid: GridContainer
var _grid_view: Button
var _list_view: Button
var _new_window: Button
var _prev: Button
var _next: Button
var _refresh: Button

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
    if Apps.revision != before: space.app_keys.catalog_changed()
    if app.mode == "app_library" and is_instance_valid(_query):
        if Apps.revision != before: _find(_query.text,true)
        _status()
    if _rescan and not pending:
        _rescan = false
        refresh()
    if not pending: indexed.emit()
    if before != Apps.revision:
        space.refresh_dock()
        if app.monitors.mode == app.monitors.Mode.PICK:
            app.monitors.controls.populate_shortcuts()
        if app.mode == "corner_preset" and app.work_corners():
            app.work_corners().workspaces._redraw()

func present(params: Dictionary) -> void:
    _owner = params.get("owner",space.computer)
    _extra = params.get("new",false)
    _slot = int(params.get("slot",-1))
    var saved: Variant = app.db.settings.get("desk_launcher_views",{}).get(_owner) if space.sessions.scoped(_owner) \
        else app.db.settings.get("launcher_view")
    _view = saved if saved in VIEWS else U.Config.text("desktop.launcher", "default_view", "grid", VIEWS)
    _live.clear()
    for info: Dictionary in space.windows_at(_owner):
        _live[info.kind] = int(_live.get(info.kind,0))+1
    app.ui.dim()
    U.bind_color(app.ui.shade,^"color",&"desktop.launcher_shade")
    var overlay: Control = app.ui.overlay
    var sheet := U.sheet(overlay,U.PAPER,U.R_DIALOG,U.XL,U.XL)
    sheet.name = "AppLibrary"
    var body := U.col(sheet,U.MD)
    var top := U.row(body,U.GAP)
    U.texture(top,app.ui.badge("all_apps"),U.ICON_FEATURE)
    var namebox := U.stretch(U.col(top,U.TIGHT))
    U.trim(U.txt(namebox,L10n.text("New app window") if _extra else L10n.text("All apps"),U.HEADING,U.INK,U.HEAVY))
    U.trim(U.txt(namebox,space.title(_owner),U.CAPTION,U.SOFT))
    _new_window = U.round_btn(top,"window_restore",L10n.text("New window    Shift + Enter"),_submit.bind(true),U.COMPACT)
    _new_window.name = "LibraryNew"
    _new_window.visible = not _extra
    U.round_btn(top,"close",L10n.text("Back    Esc"),app.back,U.COMPACT).name = "CloseLibrary"

    var search := U.row(body,U.SM)
    _query = U.input(search,L10n.text("Search apps"),params.get("query",""))
    _query.name = "SearchApps"
    _query.accessibility_name = L10n.text("Search apps")
    _query.text_changed.connect(_find)
    _query.text_submitted.connect(func(_text): _submit())
    _refresh = U.round_btn(search,"reload",L10n.text("Refresh apps and icons    F5"),refresh,U.ACTION)
    _refresh.name = "RefreshApps"

    var header := U.row(body,U.SM)
    _count = U.trim(U.txt(header,"",U.CAPTION,U.SOFT))
    var pages := U.row(header,U.XS)
    _prev = U.round_btn(pages,"back",L10n.text("Previous page    Page Up"),_page.bind(-1),U.DENSE)
    _prev.name = "PreviousApps"
    _next = U.round_btn(pages,"right",L10n.text("Next page    Page Down"),_page.bind(1),U.DENSE)
    _next.name = "NextApps"
    var views := U.row(header,U.XS)
    _grid_view = U.button(views,L10n.text("Grid"),_choose_view.bind("grid"),U.FACE,U.INK,"grid",U.COMPACT)
    _grid_view.name = "LibraryGrid"
    _list_view = U.button(views,L10n.text("List"),_choose_view.bind("list"),U.FACE,U.INK,"list",U.COMPACT)
    _list_view.name = "LibraryList"
    _mark_view()

    _error = U.wrap(U.txt(body,"",U.CAPTION,U.SOFT))
    _error.hide()
    _scroll = U.scroll(body)
    var inset := U.stretch(U.pad(_scroll,U.SNUG,U.SNUG))
    _grid = U.stretch(U.grid(inset,COLS,U.SM))
    _grid.name = "InstalledApps"
    var fit := func():
        var margin := U.px(U.XL)
        var gap := U.px(U.SM)
        var width := COLS * U.px(U.WIDE) + (COLS - 1) * gap + 2 * margin
        var rows := maxf(GRID_ROWS * U.px(U.TILE_MD) + (GRID_ROWS - 1) * gap,
            LIST_ROWS * U.px(U.ROW_SM) + (LIST_ROWS - 1) * gap)
        var chrome := top.get_combined_minimum_size().y + search.get_combined_minimum_size().y \
            + header.get_combined_minimum_size().y + 3 * U.px(U.MD) + 2 * (margin + U.px(U.SNUG))
        U.anchor(sheet,Control.PRESET_CENTER,Vector2(width,rows + chrome).min(overlay.size - Vector2.ONE * 2 * margin))
        _resize_results.call_deferred()
    overlay.resized.connect(fit)
    sheet.tree_exiting.connect(overlay.resized.disconnect.bind(fit),CONNECT_ONE_SHOT)
    U.watch_palette(sheet,fit)
    fit.call()
    _columns = _view_columns()
    _scroll.resized.connect(_resize_results)
    _find(_query.text)
    var previous: String = params.get("selected_app","")
    if previous:
        _select(maxi(0,_results.find_custom(func(entry): return entry[0] == previous)))
    _query.grab_focus()
    _query.caret_column = _query.text.length()
    refresh()
    app.ui.set_window_panel(sheet)

func _choose_view(view: String) -> void:
    if space.sessions.scoped(_owner):
        var views: Dictionary = app.db.settings.get_or_add("desk_launcher_views",{})
        if views.get(_owner) != view:
            views[_owner] = view
            app.db.remember()
    elif app.db.settings.get("launcher_view") != view:
        app.db.settings.launcher_view = view
        app.db.remember()
    if view == _view: return
    _view = view
    _mark_view()
    _columns = _view_columns()
    _draw_page()

func _mark_view() -> void:
    for button in [_grid_view,_list_view]:
        var chosen: bool = button.get_meta("button_symbol") == _view
        U.set_choice(button,chosen,false)
        if chosen: U.glyph_icon(button,"check",U.ACTIVE_INK)

func _view_columns() -> int:
    if _view == "list": return 1
    if _scroll.size.x <= 0.: return COLS
    var gap := U.px(U.SM)
    var width := _scroll.size.x - 2 * U.px(U.SNUG)
    return clampi(floori((width + gap) / (U.px(U.TILE_LG) + gap)),1,COLS)

func _resize_results() -> void:
    if not is_instance_valid(_scroll) or not _scroll.is_inside_tree(): return
    var columns := _view_columns()
    if columns == _columns: return
    _columns = columns
    _draw_page()

func _page_size() -> int:
    return LIST_ROWS if _view == "list" else _columns * GRID_ROWS

func _status() -> void:
    _refresh.disabled = pending
    var page := _page_size()
    var start := _selected - _selected % page
    var n := _results.size()
    _count.text = L10n.plural("%d app", "%d apps", n) % n
    if n > page: _count.text = L10n.text("%d–%d of %d") % [start+1,mini(n,start+page),n]
    if pending: _count.text += L10n.text("   ·   Checking for apps…")
    _count.tooltip_text = _count.text
    _prev.get_parent().visible = n > page
    _prev.disabled = start == 0
    _next.disabled = start + page >= n
    _new_window.disabled = n == 0
    _error.text = problem
    _error.visible = not problem.is_empty()
    if is_instance_valid(_empty): _empty.text = L10n.text("Checking for apps…") if pending else L10n.text("No matching apps")

func _find(query: String, preserve := false) -> void:
    app.args.query = query
    var old: String = _results[_selected][0] if preserve and _results else ""
    _results = Apps.matches(query)
    _selected = maxi(0,_results.find_custom(func(entry):return entry[0]==old)) if old else 0
    _draw_page()

func _draw_page() -> void:
    U.clear(_grid)
    _cards.clear()
    _empty = null
    var page := _page_size()
    var first := _selected - _selected % page
    var keys: Dictionary = space.app_keys.assignments()
    _grid.columns = _columns if _results else 1
    if not _results:
        var empty := U.col(U.sheet(_grid,U.WHITE,U.R_CARD,U.LG,U.XL),U.SM,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(empty.get_parent())
        U.glyph(empty,"find",U.ICON_XL,U.PINE).size_flags_horizontal = U.MID
        _empty = U.wrap(U.txt(empty,"",U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
        U.wrap(U.txt(empty,L10n.text("Try a different name or keyword."),U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    for i in range(first,mini(first + page,_results.size())):
        _cards.append(_app_button(_results[i],i,keys.get(_results[i][0],"")))
    if _cards and _cards.size() < _columns:
        for _i in range(_columns - _cards.size()): U.stretch(U.gap(_grid,U.HAIR,U.HAIR))
    _scroll.scroll_vertical = 0
    _highlight()
    _status()
    _reveal()

func _app_button(entry: Array, index: int, key: String) -> Button:
    var kind: String = entry[0]
    var title := Apps.display_name(kind)
    var opened := L10n.text("%d open") % _live[kind] if _live.has(kind) else ""
    var list := _view == "list"
    var button := U.button(_grid,"",_open.bind(kind),U.FACE,U.INK,"",U.ROW_SM if list else U.TILE_MD,0,U.R_CONTROL)
    button.name = "App_" + kind
    button.set_meta("app_id",kind)
    button.accessibility_name = title
    button.accessibility_description = opened
    button.tooltip_text = title + ("   ·   " + opened if opened else "")
    U.stretch(button)
    var content: BoxContainer = U.row(button,U.MD) if list else U.col(button,U.XS,BoxContainer.ALIGNMENT_CENTER)
    content.name = "Content"
    U.fill(content,U.MD if list else U.SNUG)
    var shortcut_slot := content
    var icon: Texture2D = app.ui.badge(entry[2])
    if key and not list:
        # Equal flexible sides center the icon until a wide chord needs more room.
        var header := U.row(content,0)
        U.gap(header)
        U.texture(header,icon,U.ICON_FEATURE)
        shortcut_slot = U.row(U.stretch(U.pad(header,U.XS,0)),0,BoxContainer.ALIGNMENT_END)
        shortcut_slot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
    else:
        U.texture(content,icon,U.ICON_XL if list else U.ICON_FEATURE).size_flags_horizontal = U.MID
    var align := HORIZONTAL_ALIGNMENT_LEFT if list else HORIZONTAL_ALIGNMENT_CENTER
    U.trim(U.txt(content,title,U.SMALL,U.INK,U.HEAVY,align)).name = "Caption"
    var status := U.txt(content,opened,U.MICRO,U.SOFT,U.STRONG,align)
    status.name = "Status"
    status.visible = not list or not opened.is_empty()
    space.app_keys.bind_button(shortcut_slot,button,kind,key)
    button.focus_entered.connect(func():
        _selected = index
        _highlight())
    return button

func _highlight() -> void:
    if _results: app.args.selected_app = _results[_selected][0]
    var choice := _selected % _page_size()
    for i in _cards.size():
        var selected := choice == i
        var button: Button = _cards[i]
        if button.get_meta("chosen",false) == selected: continue
        button.set_meta("chosen",selected)
        var ink := U.ACTIVE_INK if selected else U.INK
        U.style_button(button,U.ACTIVE if selected else U.FACE,ink,U.R_CONTROL)
        U.font_color(button.get_node("Content/Caption"),ink)
        U.font_color(button.get_node("Content/Status"),U.ACTIVE_INK if selected else U.SOFT)

func _reveal() -> void:
    if _cards.is_empty(): return
    var button := _cards[_selected % _page_size()]
    await get_tree().process_frame
    if is_instance_valid(button) and button.is_inside_tree(): _scroll.ensure_control_visible(button)

func _select(index: int) -> void:
    if not _results: return
    var page := _page_size()
    var previous := _selected - _selected % page
    _selected = clampi(index,0,_results.size()-1)
    if _selected - _selected % page != previous: _draw_page()
    else:
        _highlight()
        _reveal()
    _query.grab_focus()

func _page(by: int) -> void:
    var page := _page_size()
    var next := _selected - _selected % page + by * page
    if next >= 0 and next < _results.size(): _select(next)

func shortcut(event: InputEventKey) -> bool:
    if _query.has_focus() and _results and space.app_keys.context_event(event):
        space.app_keys.edit(_results[_selected][0])
        return true
    match event.keycode:
        KEY_UP,KEY_DOWN:
            if not _query.has_focus(): return false
            _select(_selected + (_columns if event.keycode == KEY_DOWN else -_columns))
        KEY_LEFT,KEY_RIGHT:
            if not _query.has_focus() or _view == "list" or (_query.text and not event.alt_pressed): return false
            _select(_selected + (1 if event.keycode == KEY_RIGHT else -1))
        KEY_PAGEUP: _page(-1)
        KEY_PAGEDOWN: _page(1)
        KEY_F5:
            if not event.echo: refresh()
        KEY_ESCAPE:
            if not event.echo: app.back()
        KEY_ENTER,KEY_KP_ENTER:
            if not _query.has_focus(): return false
            if not event.echo: _submit(event.shift_pressed)
        _: return false
    return true

func _submit(extra := false) -> void:
    if _results: _open(_results[_selected][0],extra)

func _open(kind: String, extra := false) -> void:
    if not space.launch(kind,_owner,_extra or extra,_slot):
        refresh()
        _query.grab_focus()
