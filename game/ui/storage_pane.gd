extends RefCounted
## One of the two sides of the physical storage view. At most nine model
## previews are loaded at once per side, even for a full 256-item drive.
const U = preload("res://ui/paint.gd")
const Layout = preload("res://ui/menu_layout.gd")
const PER_PAGE = 9
const Kit = preload("res://ui/bars/kit.gd")
## Drawn in the bar HUD's style: neutral tiles, bars type, compact buttons.
var bars := false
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
    var panel := Kit.vbox(split, Kit.of(8)) if bars else U.col(split, U.SM)
    if bars: panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    U.stretch(panel, true)
    var heading := L10n.text("Stored here") if inside else L10n.text("In your pockets")
    if bars: Kit.label(panel, heading, "type_control_px", "title")
    else: U.txt(panel, heading, U.LEAD, U.INK, U.HEAVY)
    if bars and searchable:
        var tools := Kit.hbox(panel, Kit.of(8), BoxContainer.ALIGNMENT_CENTER)
        search = owner.app.ui.bars.menu._search_box(tools, prefix + "Filter", L10n.text("Find an item."))
        search.accessibility_name = L10n.text("Find in %s") % heading
        search.text = state.get("query", "")
        search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        search.text_changed.connect(_filter)
        previous = Kit.button(tools, "sec", _turn.bind(-1), true, L10n.text("Previous page"))
        previous.name = prefix + "Previous"
        Kit.content(previous, "left")
        counter = Kit.label(tools, "", "type_secondary_px", "control", "soft")
        counter.name = prefix + "Count"
        counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        counter.custom_minimum_size.x = Kit.of(48)
        next = Kit.button(tools, "sec", _turn.bind(1), true, L10n.text("Next page"))
        next.name = prefix + "Next"
        Kit.content(next, "right")
    elif searchable:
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
    rows = Kit.vbox(inset, Kit.of(8)) if bars else U.col(inset, U.SM)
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
    if bars:
        var words := L10n.text("No matches") if contents or state.query else (L10n.text("Nothing stored here yet.") if inside else L10n.text("No compatible items in your pockets."))
        Kit.label(rows, words, "type_secondary_px", "body", "soft")
        if not (contents or state.query) and not inside and owner.db.objects[owner.holder].kind=="computer":
            var build := Kit.button(rows, "sec", owner.app.open.bind("build", {"kind":"usb"}), false, L10n.text("Build a drive"))
            Kit.content(build, "ham", L10n.text("Build a drive"))
            build.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
        return
    if contents or state.query:
        U.txt(rows, L10n.text("No matches"), U.SMALL, U.SOFT, U.REGULAR)
    elif inside:
        U.txt(rows, L10n.text("Nothing stored here yet."), U.SMALL, U.SOFT)
    else:
        U.txt(rows, L10n.text("No compatible items in your pockets."), U.SMALL, U.SOFT)
        if owner.db.objects[owner.holder].kind=="computer":
            U.button(rows, L10n.text("Build a drive"), owner.app.open.bind("build", {"kind":"usb"}), U.MINT, U.PINE, "build")


func _item_row(item:Dictionary):
    if bars:
        _bars_row(item)
        return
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



## A row as the bar HUD draws one: a neutral tile and the name, then the move button.
func _bars_row(item:Dictionary):
    var db=owner.db
    var app=owner.app
    var id:String=item.id
    var title:String=db.title(id)
    var row:=Kit.hbox(rows,Kit.of(8),BoxContainer.ALIGNMENT_CENTER)
    var details:Button=app.ui.bars._row_button(Kit.of(56))
    details.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    details.add_theme_stylebox_override("normal",Kit.box("surface",Kit.of(10),"",false,"line"))
    details.add_theme_stylebox_override("hover",Kit.box("hover",Kit.of(10),"",false,"outline"))
    details.accessibility_name=title
    details.tooltip_text=title+L10n.text(" · View details")
    details.pressed.connect(app.open.bind("item",{"id":id}))
    if app.carry.portable(id):
        details.set_meta("carry_id",id)
        details.tooltip_text+=L10n.text("\nDrag to place")
    row.add_child(details)
    var inner:=Kit.hbox(details,Kit.of(10),BoxContainer.ALIGNMENT_CENTER)
    inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    inner.offset_left=Kit.of(8)
    inner.offset_right=-Kit.of(12)
    inner.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var icon:Array=app.ui.bars._item_icon(item)
    var texture:Texture2D=U.Art.item(db,item)
    if str(item.get("kind",""))=="photo" and item.has("asset"):
        Kit.picture(inner,Kit.thumbnail(texture,Kit.of(40),Kit.tile_radius(Kit.of(40))),Kit.of(40))
    elif icon: Kit.picture(inner,Kit.tile(icon[0],icon[1],Kit.of(40)),Kit.of(40))
    else: Kit.tile_with(inner,texture,Kit.of(40),Kit.of(28))
    var name:=Kit.trim(Kit.label(inner,title,"type_control_px","control"))
    name.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    name.name="FileTitle"
    owner.item_buttons[id]=details
    var destination:String="bag" if inside else owner.holder
    var plan:Dictionary=db.transfer_plan(id,destination,not inside)
    var problem:String=plan.get("error","")
    var swap:bool=plan.get("put",[]).size()>1
    var label:String=L10n.text("Move to Pockets") if inside else (L10n.text("Swap") if swap else L10n.text("Store here"))
    var invoke:Callable=owner._take.bind(id,false) if inside else owner._insert.bind(id,destination)
    var move:=Kit.button(row,"sec",invoke,false,label)
    Kit.content(move,"",L10n.text("Move to Pockets") if inside else label)
    move.name=("MoveToPockets_" if inside else "StoreHere_")+id
    move.accessibility_name=label+" · "+title
    move.disabled=not problem.is_empty()
    move.tooltip_text=problem if problem else (L10n.text("Move this item here and return the current item to Pockets.") if swap else label)
