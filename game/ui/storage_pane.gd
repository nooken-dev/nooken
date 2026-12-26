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
var rows: VBoxContainer
var scroll: ScrollContainer
var counter: Label
var previous: Button
var next: Button
var search: LineEdit
var showing: Array[String] = []
var moves: Array[Button] = []
var stacked := false


func render(app, split: BoxContainer, items: Array, on_left: bool, searchable: bool):
    owner = app
    inside = on_left
    prefix = "Stored" if inside else "Portable"
    contents = items
    var opts: Dictionary = owner.app.args
    if not opts.has(prefix):opts[prefix] = {}
    state = opts[prefix]
    var panel := U.col(split, U.SM)
    U.stretch(panel, true)
    var heading := L10n.text("Stored here") if inside else L10n.text("In your pockets")
    U.txt(panel, heading, U.LEAD, U.INK, U.HEAVY)
    if searchable:
        var tools := U.row(panel, U.SM)
        search = U.input(tools, L10n.text("Find an item."), state.get("query", ""), U.TOOL)
        search.accessibility_name = L10n.text("Find in %s") % heading
        search.name = prefix + "Filter"
        U.type_size(search, U.SMALL)
        search.text_changed.connect(_filter)
        previous = U.round_btn(tools, "left", L10n.text("Previous page"), _turn.bind(-1), U.COMPACT)
        previous.name = prefix + "Previous"
        counter = U.txt(tools, "", U.CAPTION, U.INK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
        counter.name = prefix + "Count"
        U.min_width(counter, U.ROW_SM)
        next = U.round_btn(tools, "right", L10n.text("Next page"), _turn.bind(1), U.COMPACT)
        next.name = prefix + "Next"
    scroll = U.scroll(panel)
    U.min_height(scroll, U.TILE_LG)
    var inset := U.pad(scroll, U.XS, U.SNUG)
    U.stretch(inset)
    rows = U.col(inset, U.SM)
    U.stretch(rows)
    rows.name = prefix + "Grid"
    _filter(state.get("query", ""), true)


func _direction() -> String:
    if stacked: return "down" if inside else "up"
    return "forward" if inside else "back"


func set_stacked(value: bool):
    stacked = value
    scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if stacked else ScrollContainer.SCROLL_MODE_AUTO
    U.min_height(scroll, 0 if stacked else U.TILE_LG)
    for move in moves:
        move.get_parent().vertical = stacked
        if move.get_meta("button_symbol") == "repeat": continue
        move.set_meta("button_symbol", _direction())
        U.glyph_icon(move, _direction(), U.INK)


func _turn(step: int):
    state.page += step
    _draw()
    # Repeating Enter at the end of the list must never move an item.
    if (previous.disabled or next.disabled) and showing:
        owner.item_buttons[showing.front()].grab_focus()


func next_action(index: int) -> Control:
    if moves.is_empty(): return search
    var slot := clampi(index, 0, moves.size() - 1)
    return owner.item_buttons[showing[slot]] if moves[slot].disabled else moves[slot]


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
    moves.clear()
    U.clear(rows)
    scroll.scroll_vertical = 0
    var pages := maxi(1, ceili(matches.size() / float(PER_PAGE)))
    var page := clampi(state.page, 0, pages - 1)
    state.page = page
    if counter:
        counter.text = "%d / %d" % [page + 1, pages] if matches else "0 / 0"
        previous.disabled = page == 0
        next.disabled = page == pages - 1
        search.tooltip_text = L10n.text("%d matching items") % matches.size()
    var first := page * PER_PAGE
    for i in range(first, mini(first + PER_PAGE, matches.size())):
        var item: Dictionary = matches[i]
        _item_row(item)
        showing.append(item.id)
    if matches:return
    if contents or state.query:
        U.txt(rows, L10n.text("No matches"), U.SMALL, U.SOFT, U.REGULAR)
    elif inside:
        U.txt(rows, L10n.text("Nothing stored here yet."), U.SMALL, U.SOFT)
    else:
        U.txt(rows, L10n.text("No compatible items in your pockets."), U.SMALL, U.SOFT)
        if owner.db.objects[owner.holder].kind=="computer":
            U.button(rows, L10n.text("Build a drive"), owner.app.open.bind("build", {"kind":"usb"}), U.MINT, U.PINE, "build")


func _item_row(item:Dictionary):
    var db=owner.db
    var app=owner.app
    var id:String=item.id
    var title:String=db.title(id)
    var row:=BoxContainer.new()
    U.attach(rows,row)
    U.separation(row,U.SM)
    row.vertical=stacked
    var summary:=U.stretch(U.row(row,U.SM))
    var external: bool = app.opens_in_default_app(item.get("filename", ""))
    var inspect: Callable = owner._open_inventory.bind("item",id)
    var open: Callable = app.open_file.bind(id) if external else inspect
    var details:=U.secondary(summary,"",open,"",U.TOOL)
    U.stretch(details)
    details.accessibility_name=title
    details.tooltip_text=title+(" · "+L10n.text("Open in default app") if external else L10n.text(" · View details"))
    if external:
        details.accessibility_description=L10n.text("Open in default app")
        details.tooltip_text+="\n"+L10n.text("Right-click or Shift + F10 for details")
        owner.details_button(summary,id)
    if app.carry.portable(id):
        details.set_meta("carry_id",id)
        details.tooltip_text+=L10n.text("\nDrag to place")
    owner.inspect_on_context(details,id)
    var preview:=U.row(details,U.SM)
    U.fill(preview,U.SM)
    U.texture(preview,U.Art.item(db,item),U.ICON)
    Layout.caption(details,preview,title,false,true).name="FileTitle"
    owner.item_buttons[id]=details

    var destination:String="bag" if inside else owner.holder
    var plan:Dictionary=db.transfer_to_pockets_plan(id) if inside else db.transfer_plan(id,destination,true)
    var problem:String=plan.get("error","")
    var swap:bool=plan.get("put",[]).size()>1
    var label:String=L10n.text("Move to Pockets") if inside else (L10n.text("Swap") if swap else L10n.text("Store here"))
    var invoke:Callable=owner._take.bind(id,false) if inside else owner._insert.bind(id,destination)
    var icon:="repeat" if swap else _direction()
    var move:=U.secondary(row,label,invoke,icon,U.TOOL)
    if inside:move.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    U.icon_width(move,U.ICON_SM)
    U.min_width(move,U.WIDE)
    moves.append(move)
    move.name=("MoveToPockets_" if inside else "StoreHere_")+id
    move.accessibility_name=label+" · "+title
    move.disabled=not problem.is_empty()
    move.tooltip_text=problem if problem else (L10n.text("Move this item here and return the current item to Pockets.") if swap else label)

