extends RefCounted

const U := preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const Layout := preload("res://ui/menu_layout.gd")

var app
var _search: LineEdit
var _grid: GridContainer
var _limit: int


func draw(args: Dictionary) -> void:
    var book := Book.new()
    var frame := book.setup(app, L10n.text("Photo album"), L10n.text("Select a print to view it or put it into a frame."))
    var row := U.row(frame, U.GAP)
    _search = U.input(row, L10n.text("Find a photo"), args.get("query", ""))
    U.button(row, L10n.text("New photo"), app.open.bind("camera"), U.ACTIVE, U.ACTIVE_INK, "camera")
    var scroll := U.scroll(frame)
    U.min_height(scroll, U.TILE_LG)
    var inset := U.pad(scroll, U.SNUG, U.SNUG)
    U.stretch(inset)
    _grid = Layout.tiles(U.col(inset, U.SM), 3, U.WIDE)
    _limit = 42
    app.modules.pockets._footer(frame)
    _search.text_changed.connect(_filter)
    _filter(_search.text)


func _filter(query: String) -> void:
    app.args.query = query
    U.clear(_grid)
    var pockets = app.modules.pockets
    pockets.item_buttons.clear()
    var needle := query.strip_edges().to_lower()
    var shown := 0
    for item: Dictionary in app.db.objects.values():
        if item.kind != "photo" or not pockets.matches_item(item, needle): continue
        if shown == _limit:
            U.button(_grid, L10n.text("More…"), _more, U.MINT, U.PINE, "down", U.LARGE)
            break
        var args := {"id": item.id}
        var tile: Button = pockets._tile(_grid, item, app.open.bind("photo", args), "", U.TILE_LG, U.ROW_LG)
        tile.gui_input.connect(_inspect.bind(tile, args))
        tile.tooltip_text += L10n.text("\nRight-click for details")
        shown += 1
    if not shown: U.txt(_grid, L10n.text("No matches here."), U.BODY, U.SOFT)


func _more() -> void:
    _limit += 70
    _filter(_search.text)


func _inspect(event: InputEvent, tile: Button, args: Dictionary) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
        tile.accept_event()
        app.open("item", args)
