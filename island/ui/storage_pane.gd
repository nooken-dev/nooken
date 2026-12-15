extends RefCounted
## One of the two sides of the physical storage view. At most nine model
## previews are loaded at once per side, even for a full 256-item drive.
const U = preload("res://ui/paint.gd")
const PER_PAGE = 9
var owner
var state: Dictionary
var inside: bool
var prefix: String
var contents: Array
var matches: Array
var grid: GridContainer
var counter: Label
var previous: Button
var next: Button
var search: LineEdit
var showing := []


func render(app, split: HBoxContainer, items: Array, on_left: bool):
    owner = app
    inside = on_left
    prefix = "Stored" if inside else "Portable"
    contents = items
    var opts: Dictionary = owner.app.args
    if not opts.has(prefix):opts[prefix] = {}
    state = opts[prefix]
    var panel := U.col(split, 7)
    U.stretch(panel, true)
    var head := U.row(panel, 7)
    U.txt(head, "Inside" if inside else "Pockets", 20, U.INK, 910)
    U.gap(head)
    U.txt(head, "Click to take out" if inside else "Click to insert", 15, U.SOFT, 770)
    if items.size() > PER_PAGE or state.get("query", ""):
        var tools := U.row(panel, 6)
        search = U.input(tools, "Find a file", state.get("query", ""), 39)
        search.name = prefix + "Filter"
        search.add_theme_font_size_override("font_size", 16)
        search.text_changed.connect(_filter)
        previous = U.round_btn(tools, "left", "Previous page", _turn.bind(-1), 38)
        previous.name = prefix + "Previous"
        counter = U.txt(tools, "", 15, U.INK, 830, HORIZONTAL_ALIGNMENT_CENTER)
        counter.name = prefix + "Count"
        counter.custom_minimum_size.x = 65
        next = U.round_btn(tools, "right", "Next page", _turn.bind(1), 38)
        next.name = prefix + "Next"
    var scroll := U.scroll(panel, 245)
    grid = U.grid(scroll, 3, 8)
    grid.name = prefix + "Grid"
    U.stretch(grid)
    _filter(state.get("query", ""), true)


func _turn(step: int):
    state.page += step
    _draw()


func _filter(query: String, resume := false):
    state.query = query
    state.page = int(state.get("page", 0)) if resume else 0
    var words := query.to_lower().split(" ", false)
    matches = []
    for item: Dictionary in contents:
        if words:
            var db = owner.db
            var label: String = (db.title(item.id) + " " + db.spec(item.id).name + " " + item.get("filename","") + " " + db.source_name(item)).to_lower()
            var include := true
            for word in words:
                if not label.contains(word):
                    include = false
                    break
            if not include:continue
        matches.append(item)
    _draw()


func _draw():
    for id in showing:owner.item_buttons.erase(id)
    showing.clear()
    U.clear(grid)
    var pages := maxi(1, ceili(matches.size() / float(PER_PAGE)))
    var page := clampi(state.page, 0, pages - 1)
    state.page = page
    if counter:
        counter.text = "%d / %d" % [page + 1, pages] if matches else "0 / 0"
        previous.disabled = page == 0
        next.disabled = page == pages - 1
        search.tooltip_text = "%d matching items" % matches.size()
    var first := page * PER_PAGE
    for i in range(first, mini(first + PER_PAGE, matches.size())):
        var item: Dictionary = matches[i]
        var use: Callable = owner._take.bind(item.id, false) if inside else owner._insert.bind(item.id, owner.holder)
        owner._tile(grid, item, use, "", 123, 111 if search else 120)
        showing.append(item.id)
    if matches:return
    if contents or state.query:
        U.txt(grid, "No matches", 17, U.SOFT, 750)
    elif inside:
        U.txt(grid, "Empty", 18, U.SOFT)
    else:
        var empty := U.col(grid, 8)
        U.txt(empty, "Nothing fits yet.", 17, U.SOFT)
        var game = owner.app
        if owner.db.objects[owner.holder].kind != "computer":
            U.button(empty, "Import file", game.import_files.bind("bag"), U.MINT, U.PINE, "download", 43)
        else:
            U.button(empty, "Build a drive", game.open.bind("build", {"kind":"usb"}), U.MINT, U.PINE, "build", 43)

