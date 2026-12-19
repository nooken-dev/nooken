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
        var bar := U.row(root, 9)
        U.round_btn(bar, "back", "Back to key", draw, 43, U.WHITE, U.PINE)
        var title := str({"actions": "Choose an action", "visit": "Choose a destination", "item": "Choose a saved item", "corner": "Choose a work corner", "tabs": "Add a browser tab"}[target])
        U.stretch(U.txt(bar, title, 23, U.DARK, 925))
        U.key(bar, "Key %d" % (pad.selected + 1), U.WHITE, U.PINE)
        if target == "actions":
            _actions(root)
        else:
            _picker(root)
        return

    var entry := key()
    var name := U.row(root, 10)
    U.txt(name, "Key %d" % (pad.selected + 1), 23, U.DARK, 940)
    var label := U.input(name, "Key label", entry.label, 45)
    fields.label = label
    label.max_length = 22
    label.editable = entry.action != "clear"
    label.accessibility_name = "Key label"
    label.text_changed.connect(_label)
    label.text_submitted.connect(func(_value): label.release_focus())
    fields.undo = U.round_btn(name, "undo", "Undo changes to this key", _undo_key, 43, U.WHITE, U.PINE)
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
    var button := U.button(parent, "", callback, U.WHITE, U.INK, "", 73, 0, 19)
    button.tooltip_text = cta + " · " + title
    button.accessibility_name = button.tooltip_text
    var row := U.row(button, 12)
    U.fill(row, 12)
    if icon is String: U.glyph(row, icon, 40, U.PINE)
    else: U.texture(row, icon, 40)
    var stack := U.col(row, -1, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(stack)
    U.trim(U.txt(stack, title, 20, U.DARK, 920))
    U.trim(U.txt(stack, detail, 16, U.SOFT, 730)).tooltip_text = detail
    U.txt(row, cta, 17, U.PINE, 905)
    U.glyph(row, "right", 19, U.PINE)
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
    var section := U.col(parent, 5, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(section, true)
    var line := U.row(section, 12)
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
    var words := U.col(line, 1, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(words)
    U.trim(U.txt(words, main, 21, U.DARK, 890))
    U.wrap(U.txt(words, sub, 17, U.SOFT, 750))

func _web(parent: Control, entry: Dictionary) -> void:
    var area := U.text_box(parent, "One address per line, up to four\nhttps://example.org/", 148)
    fields.addresses = area
    area.text = str(entry.get("addresses", ""))
    area.accessibility_name = "Web links, one per line"
    area.text_changed.connect(func():
        key().addresses = area.text
        pad.changed()
        _enable_undo()
        fields.tab.disabled = Actions.urls(key()).size() >= Actions.MAX_TABS)
    var row := U.row(parent, 10)
    fields.tab = U.button(row, "From open tabs", draw.bind("tabs"), U.WHITE, U.PINE, "plus", 42, 13, 15, 17)
    fields.tab.disabled = Actions.urls(entry).size() >= Actions.MAX_TABS
    fields.tab.tooltip_text = "Add a link from this corner’s open tabs"
    U.stretch(fields.tab)
    fields.tab.visible = not pad.app.feeds.nested
    var split := U.button(row, "Split with code", _toggle, U.WHITE, U.INK, "split", 42, 13, 15, 17)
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
    button.add_theme_stylebox_override("normal", U.plate(U.MINT if paired else U.WHITE, 15, 13, 0, 0, U.TEAL if paired else U.CLEAR, 2))
    button.tooltip_text = "Tile Mousepad next to Firefox" if pad.app.feeds.nested else "Open Workbench next to these pages"

func _draft(parent: Control, entry: Dictionary) -> void:
    var area := U.text_box(parent, "Write a prompt to review before sending…", 148)
    fields.body = area
    area.accessibility_name = "Unsent Pip prompt" if pad.app.feeds.nested else "Unsent Codex prompt"
    area.text = str(entry.get("body", ""))
    var row := U.row(parent, 5)
    U.glyph(row, "lock", 20, U.PINE)
    U.stretch(U.txt(row, "Appends to your draft. Never sends.", 16, U.PINE, 840))
    var count := U.txt(row, "%d / %d" % [area.text.length(), Actions.MAX_DRAFT], 16, U.SOFT)
    area.text_changed.connect(func():
        key().body = area.text
        count.text = "%d / %d" % [area.text.length(), Actions.MAX_DRAFT]
        pad.changed()
        _enable_undo())

func _target(parent: Control, entry: Dictionary) -> void:
    var id: String = entry.get("target", "")
    var mode: String = entry.action
    var label := str({"visit": "Destination", "item": "Island item", "corner": "Work corner"}[mode])
    var info := U.col(parent, 5, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(info, true)
    U.txt(info, label, 17, U.SOFT, 830)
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
    var row := U.row(parent, 8)
    for i in Layout.HUES.size():
        var btn := U.button(row, "", _pick_hue.bind(i), Color(Layout.PAINT[i]), U.INK, "", 44, 0, 17)
        btn.tooltip_text = Layout.HUES[i] + " keycap"
        btn.accessibility_name = btn.tooltip_text
        btn.disabled = key().action == "clear"
        U.stretch(btn)
        paints[i] = btn

func _glyph_grid(parent: Control) -> void:
    var grid := U.grid(parent, 8, 6)
    for symbol in Layout.ICONS:
        var btn := U.button(grid, "", _pick_icon.bind(symbol), U.WHITE, U.INK, symbol, 43, 0, 13)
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
        paints[i].add_theme_stylebox_override("normal", U.plate(base, 16, 0, 0, 0, U.PINE if selected else &"keypad.swatch_border", 3 if selected else 1))
        var hover := U.blend(base, &"keypad.swatch_hover_tint", 0.09)
        paints[i].add_theme_stylebox_override("hover", U.plate(hover, 16, 0, 0, 0, U.PINE if selected else U.TEAL, 3 if selected else 2))
    var paint: Variant = &"keypad.cap_unassigned" if entry.action == "clear" else Layout.tint(entry)
    for symbol in glyphs:
        var selected: bool = entry.icon == symbol
        var base: Variant = paint if selected else U.WHITE
        glyphs[symbol].add_theme_stylebox_override("normal", U.plate(base, 14, 0, 0, 0, U.PINE if selected else U.CLEAR, 2))
        glyphs[symbol].add_theme_stylebox_override("hover", U.plate(base if selected else U.MINT, 14, 0, 0, 0, U.PINE if selected else U.TEAL, 2))

func _actions(parent: Control) -> void:
    var view := U.scroll(parent)
    var list := U.col(view, 7)
    U.stretch(list)
    for section in GROUPS:
        U.txt(list, section, 18, U.SOFT, 860)
        var grid := U.grid(list, 3, 7)
        for id in GROUPS[section]:
            if pad.app.feeds.nested and id in ["native","desktop_browser","wechat"]: continue
            if not pad.app.feeds.nested and id=="app_set":continue
            var entry: Array = Layout.ACTIONS[id]
            var label := Layout.default_label(id)
            if id == "corner":
                label = "Resume other"
            var bg: Variant = Color(Layout.PAINT[entry[2]]) if id == key().action else U.WHITE
            var icon = pad.app.ui.badge(id) if id in ["t3", "desktop_browser", "wechat"] else entry[1]
            var btn := U.button(grid, label, _action.bind(id), bg, U.INK, icon, 51, 7, 15, 17)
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
    var box := U.input(parent, "Search by name or location", "", 42)
    fields.search = box
    box.text_changed.connect(_filter)
    box.text_submitted.connect(_choose_first)
    if page in ["visit", "item"]:
        var groups := U.row(parent, 7)
        fields.groups = {}
        var options := ["Computers", "Desks", "Studio", "Media", "All"] if page == "visit" else ["All", "Files", "Studio", "Media", "Storage"]
        for category in options:
            var btn := U.button(groups, category, _group.bind(category), U.WHITE, U.INK, "", 37, 9, 13, 16)
            fields.groups[category] = btn
            U.stretch(btn)
    fields.list = U.col(parent, 6)
    U.stretch(fields.list, true)
    fields.nav = U.row(parent, 10)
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
        fields.groups[name].add_theme_stylebox_override("normal", U.plate(bg, 14, 9, 0))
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
        var center := U.col(list, 8, BoxContainer.ALIGNMENT_CENTER)
        U.stretch(center, true)
        U.glyph(center, "find", 41, U.PINE)
        var empty := "No matches. Try another name."
        if not choice and page == "tabs":
            empty = "No open web pages in this work corner."
        elif not choice and page == "visit":
            empty = "Place a desk or a gadget to visit it."
        U.txt(center, empty, 18, U.SOFT, 790, HORIZONTAL_ALIGNMENT_CENTER)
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
        var btn := U.button(list, "", _choose.bind(item.id), U.MINT if selected else U.WHITE, U.INK, "", 54, 0, 15)
        btn.tooltip_text = item.name + "\n" + item.detail
        btn.accessibility_name = item.name
        var row := U.row(btn, 12)
        U.fill(row, 6)
        var art := U.texture(row, texture, 54, 44)
        if not texture: U.bind_appearance(art, ^"texture", U.glyph_texture.bind("browser", U.PINE))
        var stack := U.col(row, -3, BoxContainer.ALIGNMENT_CENTER)
        U.stretch(stack)
        U.trim(U.txt(stack, item.name, 18, U.INK, 890))
        U.trim(U.txt(stack, item.detail, 15, U.SOFT, 720))
        U.glyph(row, "check" if selected else "right", 23, U.PINE)
        U.gap(row, 5)
    var nav: HBoxContainer = fields.nav
    U.clear(nav)
    var upto := mini(offset + PAGE_SIZE, matches.size())
    U.stretch(U.txt(nav, "%d – %d of %d" % [offset + 1, upto, matches.size()] if matches else "No matches", 16, U.SOFT))
    U.round_btn(nav, "left", "Previous results", _turn.bind(-1), 38, U.WHITE).disabled = offset == 0
    U.round_btn(nav, "right", "More results", _turn.bind(1), 38, U.WHITE).disabled = upto == matches.size()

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
