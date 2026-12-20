extends RefCounted
## One of the two sides of the physical storage view. At most nine model
## previews are loaded at once per side, even for a full 256-item drive.
const U = preload("res://ui/paint.gd")
const Layout = preload("res://ui/menu_layout.gd")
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


func render(app, split: BoxContainer, items: Array, on_left: bool):
    owner = app
    inside = on_left
    prefix = "Stored" if inside else "Portable"
    contents = items
    var opts: Dictionary = owner.app.args
    if not opts.has(prefix):opts[prefix] = {}
    state = opts[prefix]
    var panel := U.col(split, U.SNUG)
    U.stretch(panel, true)
    var head := U.row(panel, U.SNUG)
    U.txt(head, "Inside" if inside else "Pockets", U.LEAD, U.INK, U.HEAVY)
    U.gap(head)
    U.trim(U.txt(head, "Click to take out" if inside else "Click to insert", U.CAPTION, U.SOFT))
    if items.size() > PER_PAGE or state.get("query", ""):
        var tools := U.row(panel, U.SNUG)
        search = U.input(tools, "Find a file", state.get("query", ""), U.TOOL)
        search.name = prefix + "Filter"
        U.type_size(search, U.SMALL)
        search.text_changed.connect(_filter)
        previous = U.round_btn(tools, "left", "Previous page", _turn.bind(-1), U.COMPACT)
        previous.name = prefix + "Previous"
        counter = U.txt(tools, "", U.CAPTION, U.INK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
        counter.name = prefix + "Count"
        U.min_width(counter, U.ROW_SM)
        next = U.round_btn(tools, "right", "Next page", _turn.bind(1), U.COMPACT)
        next.name = prefix + "Next"
    var scroll := U.scroll(panel)
    U.min_height(scroll, U.TILE_LG)
    var inset := U.pad(scroll, U.XS, U.SNUG)
    U.stretch(inset)
    grid = Layout.tiles(inset, 3, U.SHORT, U.SM)
    grid.name = prefix + "Grid"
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
        owner._tile(grid, item, use, "", U.TILE_MD)
        showing.append(item.id)
    if matches:return
    if contents or state.query:
        U.txt(grid, "No matches", U.SMALL, U.SOFT, U.REGULAR)
    elif inside:
        U.txt(grid, "Empty", U.BODY, U.SOFT)
    else:
        var empty := U.col(grid, U.SM)
        U.txt(empty, "Nothing fits yet.", U.SMALL, U.SOFT)
        var game = owner.app
        if owner.db.objects[owner.holder].kind != "computer":
            U.button(empty, "Import file", game.import_files.bind("bag"), U.MINT, U.PINE, "download")
        else:
            U.button(empty, "Build a drive", game.open.bind("build", {"kind":"usb"}), U.MINT, U.PINE, "build")

