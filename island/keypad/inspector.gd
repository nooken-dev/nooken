extends RefCounted
## Adjacent editor for a selected cap. Changes affect the live preview only.
const U = preload("res://ui/paint.gd")
const Layout = preload("res://keypad/layout.gd")
const Actions = preload("res://keypad/actions.gd")
const GROUPS := {
    "Work corner": ["resume", "browser", "editor", "codex", "board", "drawer"],
    "Shortcuts": ["web", "split", "app_set", "draft", "corner", "native", "clear", "t3", "desktop_browser", "wechat"],
    "Island": ["visit", "item", "projects", "find", "album", "bag"],
}
const PAGE_SIZE := 6
const ITEM_SYMBOLS := {
    "photo": "camera", "frame": "camera", "wall_frame": "camera",
    "code": "terminal", "model": "build", "sheet": "grid", "mail": "send",
    "disc": "note", "radio": "note", "tape": "play", "tv": "play", "wall_cinema": "play",
    "link": "browser", "board": "pin", "usb": "folder", "case": "folder",
    "basket": "bag", "shelf": "list", "workbench": "build", "computer": "laptop",
    "nas": "cloud", "plotter": "camera", "sorter": "folder", "printer": "build",
}
var pad
var db
var page := ""
var fields := {}
var glyphs := {}
var paints := {}
var choice: Array = []
var matches: Array = []
var offset := 0
var group := ""

func _init(controller) -> void:
    pad = controller
    db = controller.db

func clear() -> void:
    page = ""
    fields = {}
    glyphs = {}
    paints = {}
    choice = []
    matches = []
    offset = 0
    group = ""

func key() -> Dictionary:
    return pad.keys[pad.selected]

func draw(target := "") -> void:
    clear()
    page = target
    var root: VBoxContainer = pad.controls.inspector
    U.clear(root)
    if target:
        var bar := U.row(root, U.SM)
        U.round_btn(bar, "back", "Back to key", draw, U.ACTION, U.WHITE, U.PINE)
        var title := str({"actions": "Choose an action", "visit": "Choose a destination", "item": "Choose a saved item", "corner": "Choose a work corner", "tabs": "Add a browser tab"}[target])
        U.stretch(U.txt(bar, title, U.HEADING, U.DARK, U.HEAVY))
        U.key(bar, "Key %d" % (pad.selected + 1), U.WHITE, U.PINE)
        if target == "actions":
            _actions(root)
        else:
            _picker(root)
        return

    var entry := key()
    var name := U.row(root, U.GAP)
    U.txt(name, "Key %d" % (pad.selected + 1), U.HEADING, U.DARK, U.HEAVY)
    var label := U.input(name, "Key label", entry.label, U.ACTION)
    fields.label = label
    label.max_length = 22
    label.editable = entry.action != "clear"
    label.accessibility_name = "Key label"
    label.text_changed.connect(_label)
    label.text_submitted.connect(func(_value): label.release_focus())
    fields.undo = U.round_btn(name, "undo", "Undo changes to this key", _undo_key, U.ACTION, U.WHITE, U.PINE)
    fields.undo.disabled = entry == pad.saved[pad.selected]

    var action: Array = Layout.ACTIONS[entry.action]
    _card(root, action[1], Layout.default_label(entry.action), pad.actions.explanation(entry.action), "Change", draw.bind("actions"))
    match entry.action:
        "web": _web(root, entry)
        "draft": _draft(root, entry)
        "item", "corner", "visit": _target(root, entry)
        _: _default(root, entry)
    if entry.action in ["web", "draft"]:
        U.gap(root)
    _colour_row(root)
    _glyph_grid(root)
    _picked()

func _card(parent: Control, icon: Variant, title: String, detail: String, cta: String, callback: Callable) -> Button:
    var button := U.button(parent, "", callback, U.WHITE, U.INK, "", U.ROW_MD, 0, U.R_CONTROL)
    button.tooltip_text = cta + " · " + title
    button.accessibility_name = button.tooltip_text
    var row := U.row(button)
    U.fill(row, U.MD)
    if icon is String: U.glyph(row, icon, U.ICON_FEATURE, U.PINE)
    else: U.texture(row, icon, U.ICON_FEATURE)
    var stack := U.col(row, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(stack)
    U.trim(U.txt(stack, title, U.LEAD, U.DARK, U.HEAVY))
    U.trim(U.txt(stack, detail, U.SMALL, U.SOFT, U.REGULAR)).tooltip_text = detail
    U.txt(row, cta, U.SMALL, U.PINE, U.HEAVY)
    U.glyph(row, "right", U.ICON_MD, U.PINE)
    return button

func _label(value: String) -> void:
    key().label = value
    pad.changed()
    _enable_undo()

func _enable_undo() -> void:
    if fields.has("undo"):
        fields.undo.disabled = key() == pad.saved[pad.selected]

func _undo_key() -> void:
    pad.keys[pad.selected] = pad.saved[pad.selected].duplicate(true)
    pad.select_key(pad.selected)

func _default(parent: Control, entry: Dictionary) -> void:
    var section := U.col(parent, U.XS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(section, true)
    var line := U.row(section)
    var item := ""
    var main := str(db.projects[pad.corner].name)
    var sub := "Opens in this work corner."
    match entry.action:
        "board":
            item = "board"
            sub = "Pinned notes and references for this project."
        "drawer":
            item = "case"
            sub = "Pick project files to copy into your pockets."
        "resume":
            item = "desk"
            sub = "Continue where you left off in this corner."
        "bag":
            item = "basket"
            main = "Your pockets"
            sub = "Open your inventory without putting anything down."
        "album":
            item = "frame"
            main = "Photo album"
            sub = "Browse prints from across your islands."
        "projects":
            item = "house"
            main = "Your work corners"
            sub = "Move between your places and projects."
        "find":
            item = "shelf"
            main = "Island search"
            sub = "Find a file, device or piece of furniture."
        "clear":
            item = "keyboard"
            main = "Free key"
            sub = "Choose a new action whenever you like."
        "codex":
            item = "otter"
            sub = "Continue a chat. Nothing is sent when you open it."
        "t3", "desktop_browser", "wechat":
            item = "computer"
            sub = "Choose a window when you open this key."
        "native":
            item = "computer"
            sub = "Opens your editor on Windows."
        _:
            item = "computer"
    if pad.app.feeds.nested:
        match entry.action:
            "find":
                main = "Quick find"
                sub = "Search windows, chats and island objects across corners."
            "drawer": sub = "Edit a text file in Mousepad or copy files to Pockets."
            "codex": sub = "Pip uses Codex. Opening a chat never sends a message."
            "t3": sub = "Choose the project and conversation inside T3 Code."
            "browser": sub = "Return to this computer’s tabs and site sign-ins."
            "editor": sub = "Use Files to open a specific project file."
            "native", "desktop_browser": sub = pad.actions.explanation(entry.action)
    U.texture(line, U.Art.icon(item, pad._style()), 86)
    var words := U.col(line, U.HAIR, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(words)
    U.trim(U.txt(words, main, U.LEAD, U.DARK, U.HEAVY))
    U.wrap(U.txt(words, sub, U.SMALL, U.SOFT, U.REGULAR))

func _web(parent: Control, entry: Dictionary) -> void:
    var area := U.text_box(parent, "One address per line, up to four\nhttps://example.org/", U.EDIT_MEDIUM)
    fields.addresses = area
    area.text = str(entry.get("addresses", ""))
    area.accessibility_name = "Web links, one per line"
    area.text_changed.connect(func():
        key().addresses = area.text
        pad.changed()
        _enable_undo()
        fields.tab.disabled = Actions.urls(key()).size() >= Actions.MAX_TABS)
    var row := U.row(parent, U.GAP)
    fields.tab = U.button(row, "From open tabs", draw.bind("tabs"), U.WHITE, U.PINE, "plus", U.TOOL)
    fields.tab.disabled = Actions.urls(entry).size() >= Actions.MAX_TABS
    fields.tab.tooltip_text = "Add a link from this corner’s open tabs"
    U.stretch(fields.tab)
    fields.tab.visible = not pad.app.feeds.nested
    if pad.app.feeds.nested:
        var split := U.button(row, "Tile with Mousepad", _toggle, U.WHITE, U.INK, "split", U.TOOL)
        U.stretch(split)
        fields.split = split
        _sync_split()

func _toggle() -> void:
    key().paired = not key().get("paired", false)
    pad.changed()
    _enable_undo()
    _sync_split()

func _sync_split() -> void:
    var paired: bool = key().get("paired", false)
    var button: Button = fields.split
    button.text = pad.actions.split_label() + ("  ·  On" if paired else "")
    U.glyph_icon(button, "check" if paired else "split", U.PINE)
    button.add_theme_stylebox_override("normal", U.plate(U.MINT if paired else U.WHITE, U.R_CONTROL, U.MD, 0, 0, U.TEAL if paired else U.CLEAR, U.FOCUS))
    button.tooltip_text = "Tile Mousepad next to Firefox"

func _draft(parent: Control, entry: Dictionary) -> void:
    var area := U.text_box(parent, "Write a prompt to review before sending…", U.EDIT_MEDIUM)
    fields.body = area
    area.accessibility_name = "Unsent Pip prompt" if pad.app.feeds.nested else "Unsent Codex prompt"
    area.text = str(entry.get("body", ""))
    var row := U.row(parent, U.XS)
    U.glyph(row, "lock", U.ICON_MD, U.PINE)
    U.stretch(U.txt(row, "Appends to your draft. Never sends.", U.SMALL, U.PINE))
    var count := U.txt(row, "%d / %d" % [area.text.length(), Actions.MAX_DRAFT], U.SMALL, U.SOFT)
    area.text_changed.connect(func():
        key().body = area.text
        count.text = "%d / %d" % [area.text.length(), Actions.MAX_DRAFT]
        pad.changed()
        _enable_undo())

func _target(parent: Control, entry: Dictionary) -> void:
    var id: String = entry.get("target", "")
    var mode: String = entry.action
    var label := str({"visit": "Destination", "item": "Island item", "corner": "Work corner"}[mode])
    var info := U.col(parent, U.XS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(info, true)
    U.txt(info, label, U.SMALL, U.SOFT)
    var picture: Variant = "plus"
    var title := "Choose a destination"
    var about := "A key remembers its target even when it moves."
    if mode == "corner":
        if db.projects.has(id):
            title = db.projects[id].name
            about = "Resume this corner’s most recent view."
            picture = U.Art.icon("desk", int(db.projects[id].get("style", 0)))
    elif db.objects.has(id):
        title = db.title(id)
        about = db.location(id)
        picture = U.Art.item(db, db.objects[id])
    _card(info, picture, title, about, "Choose", draw.bind(mode))

func _colour_row(parent: Control) -> void:
    var row := U.row(parent, U.SM)
    for i in Layout.HUES.size():
        var btn := U.button(row, "", _pick_hue.bind(i), Color(Layout.PAINT[i]), U.INK, "", U.ACTION, 0)
        btn.tooltip_text = Layout.HUES[i] + " keycap"
        btn.accessibility_name = btn.tooltip_text
        btn.disabled = key().action == "clear"
        U.stretch(btn)
        paints[i] = btn

func _glyph_grid(parent: Control) -> void:
    var grid := U.grid(parent, 8, U.SNUG)
    for symbol in Layout.ICONS:
        var btn := U.button(grid, "", _pick_icon.bind(symbol), U.WHITE, U.INK, symbol, U.ACTION, 0)
        btn.tooltip_text = symbol.capitalize() + " icon"
        btn.accessibility_name = btn.tooltip_text
        btn.disabled = key().action == "clear"
        U.stretch(btn)
        glyphs[symbol] = btn

func _pick_hue(index: int) -> void:
    key().hue = index
    pad.changed()
    _picked()
    _enable_undo()

func _pick_icon(symbol: String) -> void:
    key().icon = symbol
    pad.changed()
    _picked()
    _enable_undo()

func _picked() -> void:
    var entry := key()
    for i in paints:
        var selected: bool = entry.hue == i
        var base := Color(Layout.PAINT[i])
        if selected: U.glyph_icon(paints[i], "check", U.INK)
        else: paints[i].icon = null
        paints[i].add_theme_stylebox_override("normal", U.plate(base, U.R_CONTROL, 0, 0, 0, U.PINE if selected else &"keypad.swatch_border", U.SELECT if selected else U.RULE))
        var hover := U.blend(base, &"keypad.swatch_hover_tint", 0.09)
        paints[i].add_theme_stylebox_override("hover", U.plate(hover, U.R_CONTROL, 0, 0, 0, U.PINE if selected else U.TEAL, U.SELECT if selected else U.FOCUS))
    var paint: Variant = &"keypad.cap_unassigned" if entry.action == "clear" else Layout.tint(entry)
    for symbol in glyphs:
        var selected: bool = entry.icon == symbol
        var base: Variant = paint if selected else U.WHITE
        glyphs[symbol].add_theme_stylebox_override("normal", U.plate(base, U.R_SMALL, 0, 0, 0, U.PINE if selected else U.CLEAR, U.FOCUS))
        glyphs[symbol].add_theme_stylebox_override("hover", U.plate(base if selected else U.MINT, U.R_SMALL, 0, 0, 0, U.PINE if selected else U.TEAL, U.FOCUS))

func _actions(parent: Control) -> void:
    var view := U.scroll(parent)
    var list := U.col(view, U.SNUG)
    U.stretch(list)
    for section in GROUPS:
        U.txt(list, section, U.BODY, U.SOFT, U.HEAVY)
        var grid := U.grid(list, 3, U.SNUG)
        for id in GROUPS[section]:
            if pad.app.feeds.nested and id in ["native","desktop_browser","wechat"]: continue
            if not pad.app.feeds.nested and id in ["app_set","split"]:continue
            if id in ["projects","resume","corner","app_set"] and not pad.app.work_corners():continue
            var entry: Array = Layout.ACTIONS[id]
            var label := Layout.default_label(id)
            if id == "corner":
                label = "Resume other"
            var bg: Variant = Color(Layout.PAINT[entry[2]]) if id == key().action else U.WHITE
            var icon = pad.app.ui.badge(id) if id in ["t3", "desktop_browser", "wechat"] else entry[1]
            var btn := U.button(grid, label, _action.bind(id), bg, U.INK, icon, U.LARGE, U.SNUG, U.R_CONTROL, U.SMALL)
            btn.name = "Action_" + id
            btn.tooltip_text = pad.actions.explanation(id)
            if id in Actions.OPEN_NATIVE and not pad.actions.desktop_available(id):
                btn.disabled = true
                btn.tooltip_text = "This desktop app isn’t installed."
            U.stretch(btn)

func _action(action: String) -> void:
    var old := key()
    if action != old.action:
        var entry := Layout.fresh(action)
        # Keep deliberate personalization when changing an action, but never
        # inherit a URL, reference or draft from a different action type.
        if action != "clear" and old.action != "clear":
            var original := Layout.fresh(old.action)
            if old.action in Actions.TARGETS and old.has("target"):
                original.label = _target_name(old.target, old.action)
                if old.action == "item":
                    original.icon = _target_icon(old.target)
            for prop in ["label", "hue", "icon"]:
                if old[prop] != original[prop]:
                    entry[prop] = old[prop]
        pad.keys[pad.selected] = entry
    pad.changed()
    draw(action if action in Actions.TARGETS else "")
    if action in ["draft", "web"]:
        fields["body" if action == "draft" else "addresses"].grab_focus()

func _picker(parent: Control) -> void:
    var box := U.input(parent, "Search by name or location", "", U.TOOL)
    fields.search = box
    box.text_changed.connect(_filter)
    box.text_submitted.connect(_choose_first)
    if page in ["visit", "item"]:
        var groups := U.row(parent, U.SNUG)
        fields.groups = {}
        var options := ["Computers", "Desks", "Studio", "Media", "All"] if page == "visit" else ["All", "Files", "Studio", "Media", "Storage"]
        for category in options:
            var btn := U.button(groups, category, _group.bind(category), U.WHITE, U.INK, "", U.COMPACT, U.SM, U.R_SMALL, U.SMALL)
            fields.groups[category] = btn
            U.stretch(btn)
    fields.list = U.col(parent, U.SNUG)
    U.stretch(fields.list, true)
    fields.nav = U.row(parent, U.GAP)
    _collect()
    if page in ["item", "visit"]:
        _group("Computers" if page == "visit" else "All")
    else:
        _filter("")
    box.grab_focus()

func _collect() -> void:
    if page == "tabs":
        for tab in pad.actions.recent_tabs(pad.corner):
            var title := str(tab.title) if tab.title else Actions.Links.host(tab.url)
            choice.append({"id": tab.url, "name": title, "detail": tab.url})
        return
    if page == "corner":
        for id in db.projects:
            choice.append({"id": id, "name": db.projects[id].name, "detail": "Current work corner" if id == db.active else "Resume work corner"})
    else:
        for id in db.objects:
            var item: Dictionary = db.objects[id]
            if page == "visit" and (item.kind not in Actions.DESTINATIONS or db.stored(id)):
                continue
            var spec: Dictionary = db.spec(id)
            var where: String = db.location(id)
            var summary: String = spec.name + ("   ·   " + where if where else "")
            var category: String = spec.section
            if page == "visit":
                category = Actions.DESTINATIONS[item.kind]
            elif item.kind == "link":
                category = "Files"
            choice.append({"id": id, "name": db.title(id), "detail": summary, "category": category})
    choice.sort_custom(func(a, b): return a.name.naturalnocasecmp_to(b.name) < 0)

func _group(category: String) -> void:
    group = category
    for name in fields.groups:
        var bg := U.SUN if name == category else U.WHITE
        fields.groups[name].add_theme_stylebox_override("normal", U.plate(bg, U.R_SMALL, U.SM, 0))
    _filter(fields.search.text)
    fields.search.grab_focus()

func _filter(text: String) -> void:
    var query := text.strip_edges().to_lower()
    matches = []
    for entry in choice:
        if group and group != "All" and entry.category != group:
            continue
        if query and not (entry.name + " " + entry.detail).to_lower().contains(query):
            continue
        matches.append(entry)
    offset = 0
    _rows()

func _rows() -> void:
    var list: VBoxContainer = fields.list
    U.clear(list)
    if not matches:
        var center := U.col(list, U.SM, BoxContainer.ALIGNMENT_CENTER)
        U.stretch(center, true)
        U.glyph(center, "find", U.ICON_FEATURE, U.PINE)
        var empty := "No matches. Try another name."
        if not choice and page == "tabs":
            empty = "No open web pages in this work corner."
        elif not choice and page == "visit":
            empty = "Place a desk or a gadget to visit it."
        U.txt(center, empty, U.BODY, U.SOFT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
    for i in range(offset, mini(offset + PAGE_SIZE, matches.size())):
        var item: Dictionary = matches[i]
        var texture: Texture2D
        if page == "corner":
            texture = U.Art.icon("desk", int(db.projects[item.id].get("style", 0)))
        elif page != "tabs":
            if not db.objects.has(item.id):
                continue
            texture = U.Art.item(db, db.objects[item.id])
        var selected: bool = item.id == key().get("target", "")
        var btn := U.button(list, "", _choose.bind(item.id), U.MINT if selected else U.WHITE, U.INK, "", U.HERO, 0)
        btn.tooltip_text = item.name + "\n" + item.detail
        btn.accessibility_name = item.name
        var row := U.row(btn)
        U.fill(row, U.SNUG)
        var art := U.texture(row, texture, 54, 44)
        if not texture: U.bind_appearance(art, ^"texture", U.glyph_texture.bind("browser", U.PINE))
        var stack := U.col(row, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
        U.stretch(stack)
        U.trim(U.txt(stack, item.name, U.BODY, U.INK, U.HEAVY))
        U.trim(U.txt(stack, item.detail, U.CAPTION, U.SOFT, U.REGULAR))
        U.glyph(row, "check" if selected else "right", U.ICON, U.PINE)
        U.gap(row, U.XS)
    var nav: HBoxContainer = fields.nav
    U.clear(nav)
    var upto := mini(offset + PAGE_SIZE, matches.size())
    U.stretch(U.txt(nav, "%d – %d of %d" % [offset + 1, upto, matches.size()] if matches else "No matches", U.SMALL, U.SOFT))
    U.round_btn(nav, "left", "Previous results", _turn.bind(-1), U.COMPACT, U.WHITE).disabled = offset == 0
    U.round_btn(nav, "right", "More results", _turn.bind(1), U.COMPACT, U.WHITE).disabled = upto == matches.size()

func _turn(direction: int) -> void:
    offset = maxi(0, offset + PAGE_SIZE * direction)
    _rows()

func _choose_first(_value: String) -> void:
    if offset < matches.size():
        _choose(matches[offset].id)

func _choose(id: String) -> void:
    var entry := key()
    if page == "tabs":
        var pages := Actions.urls(entry)
        if pages.size() >= Actions.MAX_TABS:
            return
        pages.append(id)
        entry.addresses = "\n".join(pages)
    else:
        var prev := str(entry.get("target", ""))
        if not entry.label or entry.label == Layout.ACTIONS[page][0] or entry.label == _target_name(prev, page):
            entry.label = _target_name(id, page)
        if page == "item" and entry.icon == _target_icon(prev):
            entry.icon = _target_icon(id)
        entry.target = id
    pad.changed()
    draw()

func _target_icon(id: String) -> String:
    return ITEM_SYMBOLS.get(db.objects.get(id, {}).get("kind", ""), "file")

func _target_name(id: String, action: String) -> String:
    if action == "corner":
        return str(db.projects.get(id, {}).get("name", "")).left(22)
    var title := str(db.title(id))
    if action == "visit":
        title = "Visit " + title
    elif db.spec(id).get("file", false):
        title = title.get_basename()
    return title.left(22)
