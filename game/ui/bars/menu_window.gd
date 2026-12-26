extends RefCounted
## The Menu window (Tab) and the on-screen layout editor of the bar HUD.
## Places, characters, projects, apps and Pockets, one page per job.
const Kit := preload("res://ui/bars/kit.gd")
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/bars/layout.gd")
const DockView := preload("res://ui/bars/dock_view.gd")
const Art := preload("res://ui/art.gd")
const StoragePane := preload("res://ui/storage_pane.gd")

# Sidebar: page id, words, icon, group heading shown above it.
const PAGES := [
    ["home", "Home", "grid", ""],
    ["places", "Places", "pin", "Where, who, what"],
    ["characters", "Characters", "user", ""],
    ["projects", "Projects", "brief", ""],
    ["apps", "Apps", "grid", "Your things"],
    ["pockets", "Pockets", "bag", ""],
    ["build", "Build", "ham", "Make"],
    ["devices", "Devices", "mon", ""],
]
const FOOTER := [["help", "Help", "help", ""], ["settings", "Settings", "gear", "Esc"]]

var bars
var app
var db
var root: Control
var page := "home"


func setup(owner) -> void:
    bars = owner
    app = owner.app
    db = owner.db
    app.pages.merge({"menu": open, "bars_layout": edit_layout})


## Pockets under the bar HUD: the slots as the HUD's pockets bar, then the items as cards.
func pockets(params: Dictionary) -> void:
    var pockets_ui = app.modules.pockets
    var items: Array = db.pocket_items()
    var actions := [["copy", L10n.text("Paste"), pockets_ui.clipboard.paste_here.bind({"holder": "bag", "spot": {}}), "PasteClipping"]]
    var skipped: int = app.service.skipped_files.size()
    if skipped: actions.append(["help", L10n.text("%d skipped") % skipped, app.open.bind("import_issues"), "SkippedFiles"])
    if not db.has_debug_console(): actions.append(["term", L10n.text("Replace Debug Console"), pockets_ui._replace_console, "ReplaceDebugConsole"])
    actions.append_array([["layers", L10n.text("Organize"), app.open.bind("organize", {"from": "bag"}), "PocketsOrganize"],
        ["sl", L10n.text("Pocket slots"), app.open.bind("pocket_slots"), "PocketSettings"],
        ["archive", L10n.text("Archive"), app.open.bind("archive"), "IslandArchive"],
        ["srch", L10n.text("Locate"), app.open.bind("search"), "PocketsLocate"],
        ["ham", L10n.text("Build"), app.open.bind("build_catalog"), "PocketsBuild"]])
    if db.hand: actions.append(["bag", L10n.text("Free hands"), app.equip.bind(""), "FreeHands"])
    var used: int = db.pocket_bar().filter(func(id): return id).size()
    var page := _store_window(L10n.text("Pockets"), "PocketsWindow", L10n.text("%d of %d slots") % [used, db.pocket_slots], actions,
        ["dl", L10n.text("Import files"), app.import_files.bind("bag"), "ImportFiles"],
        L10n.text("Numbered slots match the shortcuts on the island. Drag an item onto the island to place it, or into a slot to move it."),
        null, _grid_height(items.size()) + 76.)
    var bar := DockView.shell(page, false, "PocketsBar")
    bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    var cells := Kit.hbox(bar, Kit.n("cell_gap_px"))
    cells.name = "PocketSlots"
    for entry: Dictionary in bars._pocket_entries():
        DockView.cell(cells, entry).name = "Pocket%d" % entry.number
    _item_grid(page, items, "PocketItems", L10n.text("Find something in your pockets"), params,
        L10n.text("Your pockets are empty. Choose Import files to copy files from your computer."))


## A chest, drive or player under the bar HUD: what is stored and what could be,
## as two cards side by side.
func storage(holder: String, info: Dictionary) -> void:
    var o: Dictionary = db.objects[holder]
    var contents: Array = info.contents
    var actions: Array = info.actions
    var primary: Array = info.primary
    var page := _store_window(str(db.title(holder)), "StorageWindow", L10n.text("%d of %d slots") % [contents.size(), info.cap], actions,
        primary, info.caption, Kit.tile_with(null, Art.icon(o.kind, int(o.style)), Kit.of(40), Kit.of(28)),
        320., 320.)
    var split := Kit.hbox(page, Kit.of(12))
    split.size_flags_vertical = Control.SIZE_EXPAND_FILL
    # The cards hold the list title and one 64 px row per item in the longer list
    # (a page holds nine); the window then shrinks around them, so it never shows empty space.
    split.custom_minimum_size.y = Kit.of(88. + mini(9, maxi(1, maxi(contents.size(), info.eligible.size()))) * 64.)
    _hug.call_deferred(page)
    var pockets_ui = app.modules.pockets
    pockets_ui.item_buttons.clear()
    pockets_ui.panes = [StoragePane.new(), StoragePane.new()]
    var searchable: bool = maxi(contents.size(), info.eligible.size()) > StoragePane.PER_PAGE \
        or app.args.get("Stored", {}).get("query", "") or app.args.get("Portable", {}).get("query", "")
    for i in 2:
        var card := PanelContainer.new()
        card.add_theme_stylebox_override("panel", Kit.padded(Kit.box("surface", Kit.n("card_radius_px"), "", false, "line"), Kit.of(16)))
        card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        card.size_flags_vertical = Control.SIZE_EXPAND_FILL
        split.add_child(card)
        var holder_box := BoxContainer.new()
        card.add_child(holder_box)
        pockets_ui.panes[i].bars = true
        pockets_ui.panes[i].render(pockets_ui, holder_box, contents if i == 0 else info.eligible, i == 0, searchable)


## Fit the window's height to its content and keep it centred.
func _hug(page: Control) -> void:
    var frame := page.get_parent()
    while frame and frame.name != "StorageWindow" and frame is Control: frame = frame.get_parent()
    if not frame is Control or not is_instance_valid(frame): return
    # The content sits in a scroll, which reports no height of its own, so measure its margin box.
    var box: Control = page.get_parent()
    var style: StyleBox = frame.get_theme_stylebox("panel")
    var h: float = minf(box.get_combined_minimum_size().y + style.get_margin(SIDE_TOP) + style.get_margin(SIDE_BOTTOM),
        Kit.screen.y - 2 * Kit.n("edge_px"))
    frame.custom_minimum_size.y = h
    frame.size.y = h
    frame.position.y = Kit.window_rect(Vector2(1280., h / maxf(Kit.scale, 1.))).position.y


## The shared window for Pockets and storage: title, count, compact
## actions, one primary button and Close in the header; a caption below.
func _store_window(title: String, node_name: String, count: String, actions: Array, primary: Array, caption: String,
        lead: Control = null, height := 800., shortest := 480.) -> VBoxContainer:
    var parts := _window(title, Vector2(1280, clampf(height, shortest, 800.)))
    parts.frame.name = node_name
    var col := _content(parts.body)
    col.add_theme_constant_override(&"separation", Kit.of(12))
    var head := Kit.hbox(col, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
    if lead: head.add_child(lead)
    Kit.label(head, title, "type_window_px", "title")
    Kit.pill(head, count)
    var gap := Control.new()
    gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
    head.add_child(gap)
    for action: Array in actions:
        var b := Kit.button(head, "plain", action[2], true, action[1])
        b.name = action[3]
        Kit.content(b, action[0], action[1], "", "", true)
        if action.size() > 4: b.disabled = action[4]
    if primary:
        var main := Kit.button(head, "pri", primary[2], false, primary[1])
        main.name = primary[3]
        Kit.content(main, primary[0], primary[1])
    var close := Kit.button(head, "sec", app.close_all, false, L10n.text("Close") + "    Esc")
    close.name = "WindowClose"
    close.custom_minimum_size.x = Kit.n("control_px")
    Kit.content(close, "x")
    if caption:
        var words := Kit.label(col, caption, "type_secondary_px", "body", "soft")
        words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    return col


## The window height, in reference pixels, that shows `count` cards without empty space.
static func _grid_height(count: int) -> float:
    return 300. + maxi(1, ceili(count / 6.)) * 162.


## A search box over a card grid of items; typing hides cards that do not match.
func _item_grid(col: Control, items: Array, grid_name: String, hint: String, params: Dictionary, empty_words: String) -> void:
    var find := _search_box(col, grid_name.replace("Items", L10n.text("Search")), hint)
    find.text = str(params.get("query", ""))
    var grid := _grid(col, 6)
    grid.name = grid_name
    var cards := []
    for o: Dictionary in items:
        cards.append([str(db.title(o.id)).to_lower(), _item_card(grid, o)])
    var empty := Kit.label(col, empty_words, "type_secondary_px", "body", "soft")
    empty.visible = items.is_empty()
    find.text_changed.connect(func(words: String):
        var needle := words.strip_edges().to_lower()
        for card: Array in cards: card[1].visible = needle.is_empty() or card[0].contains(needle))
    if find.text: find.text_changed.emit(find.text)
    (func(): if is_instance_valid(find) and find.is_inside_tree(): find.grab_focus()).call_deferred()


static func _search_box(col: Control, node_name: String, hint: String) -> LineEdit:
    var find := LineEdit.new()
    find.name = node_name
    find.placeholder_text = hint
    find.custom_minimum_size.y = Kit.n("control_px")
    find.add_theme_font_override(&"font", Kit.U.font(Kit.weight("body")))
    find.add_theme_font_size_override(&"font_size", Kit.type(14))
    find.add_theme_color_override(&"font_color", Kit.c("ink"))
    find.add_theme_color_override(&"font_placeholder_color", Kit.c("faint"))
    find.add_theme_stylebox_override("normal", Kit.padded(Kit.box("surface", Kit.n("control_radius_px"), "", false, "outline"), Kit.of(12), 0))
    find.add_theme_stylebox_override("focus", Kit.padded(Kit.box("surface", Kit.n("control_radius_px"), "", false, "ink", Kit.of(2)), Kit.of(12), 0))
    col.add_child(find)
    return find


func _item_card(grid: Control, o: Dictionary) -> Button:
    var b: Button = bars._row_button(Kit.of(150))
    b.add_theme_stylebox_override("normal", Kit.box("surface", Kit.n("card_radius_px"), "", false, "line"))
    b.add_theme_stylebox_override("hover", Kit.box("hover", Kit.n("card_radius_px"), "", false, "outline"))
    b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var title := str(db.title(o.id))
    b.name = "Item_" + str(o.id).validate_node_name()
    b.tooltip_text = title + "    ·    " + str(db.location(o.id))
    b.accessibility_name = title
    # A file or container opens; a right-click, or Shift + F10, shows its details.
    b.pressed.connect(app.modules.pockets._pocket_action(o))
    app.modules.pockets.inspect_on_context(b, o.id)
    if app.carry.portable(o.id):
        b.set_meta("carry_id", o.id)
        b.tooltip_text += L10n.text("\nDrag to place")
    grid.add_child(b)
    var stack := Kit.vbox(b, Kit.of(8))
    stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "top", "right"]: stack.set("offset_" + side, Kit.of(10) * (-1 if side == "right" else 1))
    var icon: Array = bars._item_icon(o)
    var texture: Texture2D = Art.item(db, o)
    var photo: bool = str(o.get("kind", "")) == "photo" and o.has("asset")
    if photo: stack.add_child(_picture(texture, Kit.of(92), "img", "n"))
    else:
        var well := Panel.new()
        well.add_theme_stylebox_override("panel", Kit.box("tile_system", Kit.of(10), "", false, "tile_line"))
        well.custom_minimum_size.y = Kit.of(92)
        well.mouse_filter = Control.MOUSE_FILTER_IGNORE
        stack.add_child(well)
        var art := Kit.picture(well, Kit.tile(icon[0], icon[1], Kit.of(48)) if icon else Kit.resampled(texture, Kit.of(56)), Kit.of(48) if icon else Kit.of(56))
        art.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
    var name := Kit.trim(Kit.label(stack, title, "type_control_px", "control"))
    name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    Kit.fit_height(b, stack, Kit.of(20))
    return b


# ---------- window ----------

## Marks a window sized like the stock Settings sheet.
const SETTINGS_SHEET := Vector2(-1, -1)


func _window(title: String, size_ref: Vector2) -> Dictionary:
    app.ui.dim()
    var overlay: Control = app.ui.overlay
    Kit.measure(overlay.get_viewport())
    root = Control.new()
    root.name = "BarsWindowRoot"
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    root.theme = Kit.theme()
    overlay.add_child(root)
    root.scale = Vector2.ONE / Kit.density
    root.size = Kit.screen
    # Settings windows use the Menu's frame, so moving between them keeps the window still.
    if size_ref == SETTINGS_SHEET: size_ref = Vector2(1280, 800)
    var frame_rect := Kit.window_rect(size_ref)
    var w := frame_rect.size.x
    var h := frame_rect.size.y
    var frame := PanelContainer.new()
    frame.name = "BarsWindow"
    # No clip here: clips nested inside a clip draw unmasked in Godot, and pictures need theirs.
    frame.add_theme_stylebox_override("panel", Kit.box("surface", Kit.n("window_radius_px"), "window"))
    root.add_child(frame)
    frame.position = frame_rect.position
    frame.size = Vector2(w, h)
    frame.custom_minimum_size = Vector2(w, h)
    var body := Kit.hbox(frame, 0)
    app.ui.set_window_panel(frame)
    return {"frame": frame, "body": body, "title": title}


## The content column's header: title or greeting, search and Close.
func _content_head(col: Control, title: String, with_back := true) -> void:
    var line := Kit.hbox(col, Kit.of(12), BoxContainer.ALIGNMENT_CENTER)
    if with_back and app.trail.size() > 0:
        var back := Kit.button(line, "plain", app.back, false, L10n.text("Back"))
        back.custom_minimum_size.x = Kit.n("control_px")
        Kit.content(back, "left")
    var t := Kit.label(line, title, "type_title_px", "title")
    t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    t.name = "WindowTitle"
    var search := Kit.button(line, "sec", app.open.bind("quick_find"), false, L10n.text("Search apps, places, settings") + "    /")
    search.name = "MenuSearch"
    var row := Kit.content(search, "srch", L10n.text("Search apps, places, settings"), "", "/")
    (row.get_child(1) as Label).add_theme_color_override(&"font_color", Kit.c("faint"))
    (row.get_child(1) as Label).add_theme_font_override(&"font", Kit.U.font(Kit.weight("body")))
    search.custom_minimum_size.x = maxf(search.custom_minimum_size.x, Kit.of(340))
    Kit.fit_height(search, row, 0)
    var close := Kit.button(line, "sec", app.close_all, false, L10n.text("Close") + "    Esc")
    close.name = "WindowClose"
    close.custom_minimum_size.x = Kit.n("control_px")
    Kit.content(close, "x")


func _line_box(right: bool) -> StyleBoxFlat:
    var s := StyleBoxFlat.new()
    s.bg_color = Color(0, 0, 0, 0)
    s.border_color = Kit.c("line")
    if right: s.border_width_right = 1
    else: s.border_width_bottom = 1
    return s


func _sidebar(body: Control, current: String) -> void:
    var side := PanelContainer.new()
    side.name = "BarsSidebar"
    var style := _line_box(true)
    style.bg_color = Kit.c("surface_alt")
    style.corner_radius_top_left = Kit.n("window_radius_px")
    style.corner_radius_bottom_left = Kit.n("window_radius_px")
    style.content_margin_left = Kit.of(12)
    style.content_margin_right = Kit.of(12)
    style.content_margin_top = Kit.of(20)
    style.content_margin_bottom = Kit.of(12)
    side.add_theme_stylebox_override("panel", style)
    side.custom_minimum_size.x = Kit.n("sidebar_px")
    body.add_child(side)
    var list := Kit.vbox(side, Kit.of(2))
    var head := Kit.hbox(list, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
    var pad := Control.new()
    pad.custom_minimum_size.x = Kit.of(8)
    head.add_child(pad)
    Kit.label(head, L10n.text("Menu"), "type_window_px", "title").size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.keycap(head, "Tab")
    _gap(list, 12)
    var search := Kit.button(list, "sec", app.open.bind("quick_find"), false, L10n.text("Search"))
    search.name = "SidebarSearch"
    var row := Kit.content(search, "srch", L10n.text("Search"))
    row.alignment = BoxContainer.ALIGNMENT_BEGIN
    (row.get_child(1) as Label).add_theme_color_override(&"font_color", Kit.c("faint"))
    (row.get_child(1) as Label).add_theme_font_override(&"font", Kit.U.font(Kit.weight("body")))
    search.custom_minimum_size.x = 0
    search.add_theme_stylebox_override("normal", Kit.box("surface", Kit.n("control_radius_px"), "", false, "outline"))
    _gap(list, 12)
    for entry: Array in _pages():
        if entry[3]:
            _gap(list, 10)
            var m := MarginContainer.new()
            m.add_theme_constant_override(&"margin_left", Kit.of(10))
            m.add_theme_constant_override(&"margin_bottom", Kit.of(4))
            Kit.label(m, L10n.text(entry[3]), "type_label_px", "control", "soft")
            list.add_child(m)
        _nav(list, entry, current, _count(entry[0]))
    var spacer := Control.new()
    spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
    list.add_child(spacer)
    var rule := Panel.new()
    rule.custom_minimum_size.y = 1
    rule.add_theme_stylebox_override("panel", Kit.box("line", 0, "", false))
    list.add_child(rule)
    _gap(list, 8)
    for entry: Array in FOOTER:
        _nav(list, entry, current, "", entry[3])


## One project needs no list of its own.
func _pages() -> Array:
    return PAGES.filter(func(entry): return entry[0] != "projects" or bars.has_projects())


func _gap(parent: Control, height: float) -> void:
    var g := Control.new()
    g.custom_minimum_size.y = Kit.of(height)
    g.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(g)


func _nav(list: Control, entry: Array, current: String, count: String, key := "") -> void:
    var b := Kit.button(list, "plain", _go.bind(entry[0]), false, L10n.text(entry[1]))
    b.name = "Menu_" + entry[0]
    Kit.style_button(b, "plain", false, entry[0] == current)
    var row := Kit.content(b, entry[2], L10n.text(entry[1]), "", key)
    row.alignment = BoxContainer.ALIGNMENT_BEGIN
    var label: Label = row.get_child(1)
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    if count: Kit.label(row, count, "type_secondary_px", "control", "soft")
    b.custom_minimum_size.x = 0
    b.custom_minimum_size.y = Kit.of(38)


func _count(id: String) -> String:
    match id:
        "projects": return str(db.projects.size())
        "apps": return str(app.ui.shortcuts.actions.size())
        "pockets": return str(db.pocket_items().size())
    return ""


func _go(id: String) -> void:
    match id:
        "build": app.open("build_catalog")
        "devices": app.open("devices")
        "help": app.open("help")
        "settings": app.open("settings")
        _: app.open("menu", {"page": id})


func _content(body: Control) -> VBoxContainer:
    var scroll := ScrollContainer.new()
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    body.add_child(scroll)
    var m := MarginContainer.new()
    m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for side in ["left", "right", "top", "bottom"]:
        m.add_theme_constant_override("margin_" + side, Kit.n("content_padding_px"))
    scroll.add_child(m)
    var col := Kit.vbox(m, Kit.of(20))
    col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    return col


func _heading(col: Control, title: String, words := "", action_icon := "", action_words := "", action := Callable()) -> HBoxContainer:
    var row := Kit.hbox(col, Kit.of(12), BoxContainer.ALIGNMENT_CENTER)
    var text := Kit.vbox(row, Kit.of(4))
    text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    if title: Kit.label(text, title, "type_window_px", "title")
    if words:
        var w := Kit.label(text, words, "type_secondary_px", "body", "soft")
        w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    if action_words:
        var b := Kit.button(row, "sec", action, false, action_words)
        Kit.content(b, action_icon, action_words)
    return row


func _grid(col: Control, columns: int) -> GridContainer:
    var g := GridContainer.new()
    g.columns = columns
    g.add_theme_constant_override(&"h_separation", Kit.of(12))
    g.add_theme_constant_override(&"v_separation", Kit.of(12))
    col.add_child(g)
    return g


## A card: art on top, name and detail below, a button on the right.
func _card(parent: Control, art: Control, title: String, detail: String, current: bool, pill: String,
        action_words: String, action: Callable) -> PanelContainer:
    var card := PanelContainer.new()
    card.add_theme_stylebox_override("panel", Kit.padded(Kit.box("surface", Kit.n("card_radius_px"), "", true,
        "ink" if current else "line", Kit.of(2) if current else 1), Kit.of(12)))
    card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    parent.add_child(card)
    var col := Kit.vbox(card, Kit.of(10))
    if art: col.add_child(art)
    var row := Kit.hbox(col, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
    var text := Kit.vbox(row, Kit.of(2))
    text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.trim(Kit.label(text, title, "type_control_px", "title"))
    if detail: Kit.trim(Kit.label(text, detail, "type_secondary_px", "body", "soft"))
    if current: Kit.pill(row, pill, true)
    elif action.is_valid():
        var b := Kit.button(row, "pri", action, true, action_words + " · " + title)
        Kit.fit_height(b, Kit.content(b, "", action_words, "", "", true), 0)
    return card


func _picture(texture: Texture2D, height: int, fallback_icon: String, tone: String) -> Control:
    var frame := Panel.new()
    frame.custom_minimum_size.y = height
    frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    frame.add_theme_stylebox_override("panel", Kit.box(Kit.TONES.get(tone, "tile_system"), Kit.of(10), "", false))
    frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
    if texture:
        var art := TextureRect.new()
        art.texture = texture
        art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
        art.mouse_filter = Control.MOUSE_FILTER_IGNORE
        frame.add_child(art)
        art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    else:
        var tile := Kit.tile_rect(frame, fallback_icon, tone, 48)
        tile.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
    return frame


# ---------- Menu pages ----------

func open(params: Dictionary) -> void:
    page = str(params.get("page", "home"))
    if page not in _pages().map(func(p): return p[0]): page = "home"
    var title := _greeting()
    for entry: Array in PAGES:
        if entry[0] == page and page != "home": title = L10n.text(entry[1])
    var parts := _window(title, Vector2(1280, 800))
    _sidebar(parts.body, page)
    var col := _content(parts.body)
    # The sidebar is the way around the Menu, so no Back button beside the title.
    _content_head(col, title, false)
    match page:
        "places": _places(col)
        "characters": _characters(col)
        "projects": _projects(col)
        "apps": _apps(col)
        "pockets": _pockets(col)
        _: _home(col)
    # Tab closes the Menu, as its key cap on the context bar promises.
    root.gui_input.connect(func(event: InputEvent):
        if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB \
                and not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed or event.shift_pressed) \
                and not root.get_viewport().gui_get_focus_owner() is LineEdit:
            root.accept_event()
            app.close_all())
    # Bar parts resolve their colors when built: reopen this page when the appearance changes.
    var opened := root
    var shown := page
    Kit.U.watch_palette(opened, func():
        if is_instance_valid(opened) and opened.is_inside_tree() and root == opened and app.mode == "menu":
            app.open("menu", {"page": shown}))
    # Focus the page's sidebar item for arrow keys, without a ring until the keyboard is used.
    var first: Button = parts.frame.find_child("Menu_" + page, true, false)
    if first: (func(): if is_instance_valid(first) and first.is_inside_tree(): first.grab_focus(true)).call_deferred()


func _greeting() -> String:
    var hour: int = app.ui.local_datetime().hour
    var words := L10n.text("Good evening, %s")
    if hour >= 5 and hour < 12: words = L10n.text("Good morning, %s")
    elif hour >= 12 and hour < 18: words = L10n.text("Good afternoon, %s")
    return words % bars._current_character().name


## A destination tile: icon tile, name and a line of live detail.
func _tile(parent: Control, icon_id: String, tone: String, words: String, detail: String, action: Callable) -> Button:
    var b: Button = bars._row_button(Kit.of(132))
    b.add_theme_stylebox_override("normal", Kit.box("surface", Kit.n("card_radius_px"), "", false, "line"))
    b.add_theme_stylebox_override("hover", Kit.box("hover", Kit.n("card_radius_px"), "", false, "outline"))
    b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    b.tooltip_text = words
    b.accessibility_name = words + ", " + detail
    b.pressed.connect(action)
    parent.add_child(b)
    var col := Kit.vbox(b, Kit.of(2))
    col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    col.offset_left = Kit.of(16)
    col.offset_top = Kit.of(16)
    col.offset_right = -Kit.of(16)
    Kit.tile_rect(col, icon_id, tone, 48).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    _gap(col, 10)
    Kit.label(col, words, "type_control_px", "title")
    Kit.trim(Kit.label(col, detail, "type_secondary_px", "body", "soft"))
    Kit.fit_height(b, col, Kit.of(32))
    return b


func _home(col: Control) -> void:
    var place: Dictionary = bars.current_place()
    var tiles := [
        ["pin", "w", L10n.text("Places"), L10n.text("Here: %s") % place.name, "places"],
        ["user", "r", L10n.text("Characters"), L10n.text("Playing as %s") % bars._current_character().name, "characters"]]
    if bars.has_projects():
        tiles.append(["brief", "n", L10n.text("Projects"), L10n.text("Open: %s") % db.project().get("name", L10n.text("Personal")), "projects"])
    tiles.append_array([
        ["grid", "n", L10n.text("Apps"), L10n.text("%d installed") % app.ui.shortcuts.actions.size(), "apps"],
        ["bag", "n", L10n.text("Pockets"), L10n.text("%d in pockets") % db.pocket_items().size(), "pockets"],
        ["pad", "m", L10n.text("Build"), L10n.text("Pieces and saved layouts"), "build"],
        ["mon", "m", L10n.text("Devices"), L10n.text("Printers, watch and more"), "devices"]])
    # Fill the last row either way: two rows of three, or two of four with a project tile.
    if bars.has_projects(): tiles.append(["help", "w", L10n.text("Help"), L10n.text("Keys and how things work"), "help"])
    var g := _grid(col, 4 if tiles.size() > 6 else 3)
    for tile: Array in tiles: _tile(g, tile[0], tile[1], tile[2], tile[3], _go.bind(tile[4]))
    Kit.label(col, L10n.text("Jump back in"), "type_secondary_px", "control", "soft")
    var jump := _grid(col, 3)
    _jump(jump, "code", "k", str(db.project().get("name", L10n.text("Personal"))), L10n.text("Your desks and apps"), app.open_desktop)
    for row: Dictionary in bars._agents_waiting().slice(0, 1):
        _jump(jump, "bot", "r", (L10n.text("%s needs you") if row.state == "ask" else L10n.text("%s finished")) % row.title,
            row.task, func():
                app.close_all()
                bars.open_agent(row.name))
    _jump(jump, "palm" if place.kind == "moon" else "moon", "n", L10n.text("Travel"), L10n.text("Every place you can go"), app.open.bind("islands"))
    var photos: Array = db.objects.values().filter(func(o): return o.get("kind", "") == "photo")
    if photos: _recent_photos(col, photos.slice(maxi(0, photos.size() - 4)))


## The newest photos on the island, as the spec's "Recent photos" row.
func _recent_photos(col: Control, photos: Array) -> void:
    Kit.label(col, L10n.text("Recent photos"), "type_secondary_px", "control", "soft")
    var g := _grid(col, 4)
    photos.reverse()
    for photo: Dictionary in photos:
        var b: Button = bars._row_button(Kit.of(150))
        b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b.tooltip_text = db.title(photo.id)
        b.accessibility_name = b.tooltip_text
        b.pressed.connect(app.open.bind("photo", {"id": photo.id}))
        g.add_child(b)
        var picture := _picture(bars.Art.item(db, photo), Kit.of(150), "img", "w")
        picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
        b.add_child(picture)


func _jump(parent: Control, icon_id: String, tone: String, words: String, detail: String, action: Callable) -> void:
    var b: Button = bars._row_button(Kit.of(64))
    b.add_theme_stylebox_override("normal", Kit.box("surface", Kit.n("card_radius_px"), "", false, "line"))
    b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    if action.is_valid(): b.pressed.connect(action)
    b.accessibility_name = words
    parent.add_child(b)
    var row := Kit.hbox(b, Kit.of(12), BoxContainer.ALIGNMENT_BEGIN)
    row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    row.offset_left = Kit.of(14)
    row.offset_right = -Kit.of(14)
    Kit.tile_rect(row, icon_id, tone, 40)
    var text := Kit.vbox(row, Kit.of(1), BoxContainer.ALIGNMENT_CENTER)
    text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.trim(Kit.label(text, words, "type_control_px", "title"))
    Kit.trim(Kit.label(text, detail, "type_secondary_px", "body", "soft"))
    Kit.glyph(row, "right", true, "soft")
    Kit.fit_height(b, row, Kit.of(16))


func _places(col: Control) -> void:
    _heading(col, "", L10n.text("Every place you can go. Add more in Travel or with a plugin."), "map", L10n.text("Travel"), app.open.bind("islands"))
    var g := _grid(col, 3)
    var here: String = app.locations.current_instance()
    for place: Dictionary in bars.places():
        var art := _picture(bars._load(bars.PLACE_PICTURES.get(place.kind, "")), Kit.of(150), "cols", "k")
        _card(g, art, place.name, app.locations.type_name(place.kind), place.id == here, L10n.text("Here"), L10n.text("Go"),
            func():
                app.close_all()
                app.locations.choose_instance(place.id))


func _characters(col: Control) -> void:
    _heading(col, "", L10n.text("Play as Kitt or a character from a plugin."), "eye", L10n.text("Preview"), app.open.bind("player_characters"))
    var g := _grid(col, 4)
    var current: Dictionary = bars._current_character()
    for person: Dictionary in bars.characters():
        var art := CenterContainer.new()
        art.custom_minimum_size.y = Kit.of(120)
        bars.character_face(art, person, 96)
        _card(g, art, person.name, bars.character_detail(person),
            person.key == current.key, L10n.text("You"), L10n.text("Play as"), func():
                app.close_all()
                bars._play_as(person.key))


func _projects(col: Control) -> void:
    _heading(col, "", L10n.text("Each project keeps its own desks, apps and agents."))
    var active: String = db.active
    var keys: Array = bars.project_keys()
    for key: String in keys:
        var info: Dictionary = db.projects[key]
        var b: Button = bars._row_button(Kit.of(64))
        col.add_child(b)
        var row := Kit.hbox(b, Kit.of(12), BoxContainer.ALIGNMENT_BEGIN)
        row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        row.offset_left = Kit.of(12)
        row.offset_right = -Kit.of(12)
        Kit.tile_rect(row, "brief", "k", 40)
        var text := Kit.vbox(row, Kit.of(2), BoxContainer.ALIGNMENT_CENTER)
        text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        Kit.trim(Kit.label(text, str(info.get("name", key)), "type_control_px", "title"))
        Kit.trim(Kit.label(text, str(info.get("path", "")), "type_secondary_px", "body", "soft"))
        Kit.fit_height(b, row, Kit.of(16))
        if key == active:
            Kit.pill(row, L10n.text("Open", &"state"), true)
        else:
            var go := Kit.button(row, "pri", Callable(), true)
            go.mouse_filter = Control.MOUSE_FILTER_IGNORE
            go.focus_mode = Control.FOCUS_NONE
            Kit.fit_height(go, Kit.content(go, "", L10n.text("Go"), "", "", true), 0)
            b.pressed.connect(func():
                app.close_all()
                app.open_project(key))


func _apps(col: Control) -> void:
    _heading(col, "", L10n.text("Every app and tool. Pin one to the dock from its right-click menu."))
    var g := _grid(col, 6)
    var actions: Dictionary = app.ui.shortcuts.actions
    var seen := {}
    for id: String in actions:
        var action: Array = actions[id]
        # The same app can arrive twice (a built-in and its desktop entry): show it once.
        var name := str(action[0]).strip_edges().to_lower()
        if seen.has(name): continue
        seen[name] = true
        var b: Button = bars._row_button(Kit.of(112))
        b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b.tooltip_text = str(action[0])
        b.pressed.connect(func():
            app.close_all()
            app.ui.shortcuts._activate(id))
        g.add_child(b)
        var stack := Kit.vbox(b, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
        stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        # Every app gets the same 48 px tile: a line glyph, or its own icon at 32 px.
        var art := DockView.app_icon(id)
        if art: Kit.tile_rect(stack, art[0], art[1], 48).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        else: Kit.tile_with(stack, app.ui.shortcut_texture(str(action[1])), Kit.of(48), Kit.of(32))
        var l := Kit.trim(Kit.label(stack, str(action[0]), "type_secondary_px", "control"))
        l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        Kit.fit_height(b, stack, Kit.of(16))


func _pockets(col: Control) -> void:
    _heading(col, L10n.text("Pockets"), L10n.text("One-click items on number keys 1 to %d.") % db.pocket_slots)
    var row := Kit.hbox(col, Kit.n("cell_gap_px"))
    for entry: Dictionary in bars._pocket_entries():
        DockView.cell(row, entry)
    _heading(col, L10n.text("Everything you carry"), L10n.text("Items beyond the numbered slots stay in Pockets too."))
    var b := Kit.button(col, "pri", app.open.bind("bag"), false, L10n.text("Open Pockets"))
    b.name = "OpenPockets"
    Kit.content(b, "bag", L10n.text("Open Pockets"))
    b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


# ---------- Settings › Dock and HUD ----------

# Settings sidebar in the spec's groups; each opens the stock category.
const SETTINGS_PAGES := [
    ["appearance", "Appearance", "pal", "General"],
    ["environment", "Island and weather", "sun", ""],
    ["graphics", "Display", "mon", ""],
    ["audio", "Sound", "vol", ""],
    ["desktop", "Desktop", "layers", "Desktop"],
    ["bars_layout", "Dock and HUD", "side", ""],
    ["controls", "Keyboard", "key", ""],
    ["plugins", "Plugins", "puz", "Extensions"],
    ["agents", "Agents", "bot", ""],
    ["connectivity", "Network", "net", "Connections and system"],
    ["system", "System", "sl", ""],
]


func _settings_go(id: String) -> void:
    match id:
        "bars_layout": app.open("bars_layout")
        "plugins": app.open("plugins")
        _: app.open("settings", {"category": id})


## Settings › Dock and HUD: every bar with its place, direction and a switch.
func edit_layout(_params: Dictionary) -> void:
    var layout: Layout = bars.layout
    layout.read()
    var parts := _window(L10n.text("Dock and HUD"), SETTINGS_SHEET)
    var side := PanelContainer.new()
    var style := _line_box(true)
    style.bg_color = Kit.c("surface_alt")
    style.corner_radius_top_left = Kit.n("window_radius_px")
    style.corner_radius_bottom_left = Kit.n("window_radius_px")
    for edge in ["left", "right", "bottom"]: style.set("content_margin_" + edge, Kit.of(12))
    style.content_margin_top = Kit.of(20)
    side.add_theme_stylebox_override("panel", style)
    side.custom_minimum_size.x = Kit.n("sidebar_px")
    parts.body.add_child(side)
    var list := Kit.vbox(side, Kit.of(2))
    var head := Kit.hbox(list, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
    var pad := Control.new()
    pad.custom_minimum_size.x = Kit.of(8)
    head.add_child(pad)
    Kit.label(head, L10n.text("Settings"), "type_window_px", "title").size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.keycap(head, "Esc")
    _gap(list, 12)
    var search := Kit.button(list, "sec", app.open.bind("quick_find"), false, L10n.text("Search settings"))
    var search_row := Kit.content(search, "srch", L10n.text("Search settings"))
    search_row.alignment = BoxContainer.ALIGNMENT_BEGIN
    (search_row.get_child(1) as Label).add_theme_color_override(&"font_color", Kit.c("faint"))
    (search_row.get_child(1) as Label).add_theme_font_override(&"font", Kit.U.font(Kit.weight("body")))
    search.custom_minimum_size.x = 0
    search.add_theme_stylebox_override("normal", Kit.box("surface", Kit.n("control_radius_px"), "", false, "outline"))
    _gap(list, 8)
    for entry: Array in SETTINGS_PAGES:
        if entry[3]:
            _gap(list, 10)
            var m := MarginContainer.new()
            m.add_theme_constant_override(&"margin_left", Kit.of(10))
            m.add_theme_constant_override(&"margin_bottom", Kit.of(4))
            Kit.label(m, L10n.text(entry[3]), "type_label_px", "control", "soft")
            list.add_child(m)
        var b := Kit.button(list, "plain", _settings_go.bind(entry[0]), false, L10n.text(entry[1]))
        b.name = "Settings_" + entry[0]
        Kit.style_button(b, "plain", false, entry[0] == "bars_layout")
        var row := Kit.content(b, entry[2], L10n.text(entry[1]))
        row.alignment = BoxContainer.ALIGNMENT_BEGIN
        (row.get_child(1) as Label).size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b.custom_minimum_size = Vector2(0, Kit.of(38))
    var col := _content(parts.body)
    var line := Kit.hbox(col, Kit.of(12), BoxContainer.ALIGNMENT_CENTER)
    Kit.label(line, L10n.text("Dock and HUD"), "type_title_px", "title").size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var edit := Kit.button(line, "pri", bars.edit_layout, false, L10n.text("Edit layout on screen"))
    edit.name = "EditOnScreen"
    Kit.content(edit, "move", L10n.text("Edit layout on screen"))
    var close := Kit.button(line, "sec", app.close_all, false, L10n.text("Close") + "    Esc")
    close.name = "WindowClose"
    close.custom_minimum_size.x = Kit.n("control_px")
    Kit.content(close, "x")
    var start := Kit.vbox(col, Kit.of(8))
    Kit.label(start, L10n.text("Start from"), "type_secondary_px", "control", "soft")
    var names: Array = Layout.PRESET_NAMES.keys()
    _segmented(start, names.map(func(k): return L10n.text(Layout.PRESET_NAMES[k])), names.find(layout.preset), func(i: int):
        layout.apply_preset(names[i])
        _changed())
    var group := Kit.vbox(col, Kit.of(8))
    Kit.label(group, L10n.text("Bars"), "type_secondary_px", "control", "soft")
    var card := _list_card(group)
    for id: String in ["context", "status", "dock", "pockets", "focus", "widgets"]:
        if id in Layout.BARS: _bar_row(card, id)
    var dock := Kit.vbox(col, Kit.of(8))
    Kit.label(dock, L10n.text("In the dock"), "type_secondary_px", "control", "soft")
    var options := _list_card(dock)
    for key: String in Layout.DOCK_OPTIONS:
        var row := _list_row(options, Kit.of(48))
        Kit.label(row, L10n.text(Layout.DOCK_OPTIONS[key][0]), "type_control_px", "control").size_flags_horizontal = Control.SIZE_EXPAND_FILL
        Kit.switch(row, layout.options.get(key, true), func(value: bool):
            layout.set_option(key, value)
            _changed(), L10n.text(Layout.DOCK_OPTIONS[key][0])).name = "Dock_" + key


func _changed() -> void:
    bars.layout.save()
    bars.queue()
    app.redraw.call_deferred()


func _list_card(parent: Control) -> VBoxContainer:
    var card := PanelContainer.new()
    card.add_theme_stylebox_override("panel", Kit.box("surface", Kit.n("card_radius_px"), "", false, "line"))
    parent.add_child(card)
    return Kit.vbox(card, 0)


func _list_row(parent: Control, height: int) -> HBoxContainer:
    var m := MarginContainer.new()
    m.add_theme_constant_override(&"margin_left", Kit.of(14))
    m.add_theme_constant_override(&"margin_right", Kit.of(14))
    m.custom_minimum_size.y = height
    if parent.get_child_count() > 0:
        var rule := Panel.new()
        rule.custom_minimum_size.y = 1
        rule.add_theme_stylebox_override("panel", Kit.box("line", 0, "", false))
        parent.add_child(rule)
    parent.add_child(m)
    return Kit.hbox(m, Kit.of(12), BoxContainer.ALIGNMENT_CENTER)


## A segmented choice, as the spec's `.seg`: a sunken track with a raised selection.
func _segmented(parent: Control, labels: Array, selected: int, pick: Callable, enabled := true) -> PanelContainer:
    var track := PanelContainer.new()
    track.add_theme_stylebox_override("panel", Kit.padded(Kit.box("surface_alt", Kit.of(10), "", false, "line"), Kit.of(3)))
    track.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    parent.add_child(track)
    var row := Kit.hbox(track, Kit.of(2))
    for i in labels.size():
        var on := i == selected
        var b := Kit.button(row, "plain", pick.bind(i) if enabled else Callable(), true, str(labels[i]))
        var face := Kit.box("surface" if on else "", Kit.of(7), "", false)
        if on:
            face.shadow_color = Color(Kit.c("float_shadow"), .16)
            face.shadow_size = Kit.of(2)
            face.shadow_offset = Vector2(0, 1)
        b.add_theme_stylebox_override("normal", face)
        b.add_theme_stylebox_override("hover", face if on else Kit.box("hover", Kit.of(7), "", false))
        var r := Kit.content(b, "", str(labels[i]), "", "", true)
        (r.get_child(0) as Label).add_theme_color_override(&"font_color", Kit.c("ink" if on and enabled else ("soft" if enabled else "faint")))
        b.disabled = not enabled
        b.set_meta("on", on)
    return track


## One bar in the list: name, place, direction and an on/off switch.
func _bar_row(card: Control, id: String) -> void:
    var layout: Layout = bars.layout
    var title := L10n.text(Layout.TITLES[id][0])
    var row := _list_row(card, Kit.of(56))
    row.get_parent().name = "Row_" + id
    Kit.tile_rect(row, Layout.TITLES[id][2], Layout.TITLES[id][3], 32)
    var text := Kit.vbox(row, 0, BoxContainer.ALIGNMENT_CENTER)
    text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Kit.label(text, title, "type_control_px", "control")
    Kit.label(text, L10n.text(Layout.TITLES[id][1]), "type_secondary_px", "body", "soft")
    var place := OptionButton.new()
    place.name = "Place_" + id
    place.accessibility_name = L10n.text("%s place") % title
    var zones: Array = Layout.ZONES if id != "widgets" else ["left_side", "right_side"]
    for zone: String in zones:
        place.add_item(L10n.text(Layout.ZONE_NAMES[zone]))
    place.select(zones.find(layout.zone(id)))
    Kit.style_button(place, "sec", false)
    for state in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
        var style: StyleBoxFlat = place.get_theme_stylebox(state)
        style.content_margin_left = Kit.of(12)
        style.content_margin_right = Kit.of(10)
    place.add_theme_font_override(&"font", Kit.U.font(Kit.weight("control")))
    place.add_theme_font_size_override(&"font_size", Kit.n("type_control_px"))
    place.custom_minimum_size = Vector2(Kit.of(170), Kit.n("control_px"))
    place.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    place.clip_text = true
    # Every row's dropdown is the same width, however long its longest place is.
    place.fit_to_longest_item = false
    place.item_selected.connect(func(i: int):
        var zone: String = zones[i]
        layout.set_bar(id, zone, "down" if zone in ["left_side", "right_side"] else "across")
        _changed())
    row.add_child(place)
    var turns := id in Layout.CAN_TURN
    _segmented(row, [L10n.text("Across"), L10n.text("Down")], 1 if layout.down(id) else 0, func(i: int):
        layout.set_bar(id, "", "down" if i == 1 else "across")
        _changed(), turns)
    Kit.switch(row, layout.shown(id), func(value: bool):
        layout.set_bar(id, "", "", value)
        _changed(), L10n.text("Show %s") % title).name = "Show_" + id
