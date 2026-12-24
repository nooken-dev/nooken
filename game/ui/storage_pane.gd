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
    U.txt(panel, L10n.text("Stored here") if inside else L10n.text("In your pockets"), U.LEAD, U.INK, U.HEAVY)
    if items.size() > PER_PAGE or state.get("query", ""):
        var tools := U.row(panel, U.SNUG)
        search = U.input(tools, L10n.text("Find a file"), state.get("query", ""), U.TOOL)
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
    var scroll := U.scroll(panel)
    U.min_height(scroll, U.TILE_LG)
    var inset := U.pad(scroll, U.XS, U.SNUG)
    U.stretch(inset)
    rows = U.col(inset, U.SM)
    U.stretch(rows)
    rows.name = prefix + "Grid"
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
    U.clear(rows)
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
    var row:=U.row(rows,U.SNUG)
    var external: bool = app.opens_in_default_app(item.get("filename", ""))
    var inspect: Callable = app.open.bind("item", {"id": id})
    var open: Callable = app.open_file.bind(id) if external else inspect
    var details:=U.button(row,"",open,U.FACE,U.INK,"",U.ACTION)
    U.stretch(details)
    details.accessibility_name=title
    details.tooltip_text=title+(" · "+L10n.text("Open in default app") if external else L10n.text(" · View details"))
    if app.carry.portable(id):
        details.set_meta("carry_id",id)
        details.tooltip_text+=L10n.text("\nDrag to place")
    details.gui_input.connect(func(event:InputEvent):
        if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
            details.accept_event()
            inspect.call())
    var preview:=U.row(details,U.SNUG)
    U.fill(preview,U.SNUG)
    U.texture(preview,U.Art.item(db,item),U.ICON_LG)
    Layout.caption(details,preview,title,false,true).name="FileTitle"
    owner.item_buttons[id]=details

    var destination:String="bag" if inside else owner.holder
    var plan:Dictionary=db.transfer_to_pockets_plan(id) if inside else db.transfer_plan(id,destination,true)
    var problem:String=plan.get("error","")
    var swap:bool=plan.get("put",[]).size()>1
    var label:String=L10n.text("Move to Pockets") if inside else (L10n.text("Swap") if swap else L10n.text("Store here"))
    var invoke:Callable=owner._take.bind(id,false) if inside else owner._insert.bind(id,destination)
    var move:=U.button(row,label,invoke,U.FOG,U.INK,"",U.ACTION)
    move.name=("MoveToPockets_" if inside else "StoreHere_")+id
    move.accessibility_name=label+" · "+title
    move.disabled=not problem.is_empty()
    move.tooltip_text=problem if problem else ("Move this item here and return the current item to Pockets." if swap else label)

