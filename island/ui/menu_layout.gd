extends RefCounted
## Let controls wrap and tiles follow the usable paper width, including when
## the scroll bar appears, the user changes the UI scale or a plugin adds rows.
const U := preload("res://ui/paint.gd")
const FileLabel := preload("res://ui/file_label.gd")


static func flow(parent: Control, gap := U.SM) -> HFlowContainer:
    var actions := HFlowContainer.new()
    actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.separation(actions, gap, &"h_separation")
    U.separation(actions, gap, &"v_separation")
    U.attach(parent, actions)
    return actions


# Keep a readable two-line caption when the grid gains or loses a column.
# The same middle elision keeps the extension visible on inventory files.
static func caption(tile: Button, parent: Control, title: String, selected: bool) -> Label:
    var ink := U.ACTIVE_INK if selected else U.INK
    var label := U.trim(U.txt(parent, "", U.SMALL, ink, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    U.separation(label, U.TIGHT, &"line_spacing")
    var fit := func():
        var width := maxf(U.px(U.ROW_SM), tile.size.x - U.px(U.LG))
        label.text = FileLabel.fit(title, U.font(U.HEAVY), width)
    tile.resized.connect(fit)
    U.watch_palette(tile, fit)
    fit.call()
    return label


static func tiles(parent: Control, count: int, minimum := U.TILE_MD, gap := U.GAP) -> GridContainer:
    var grid := U.grid(parent, count, gap)
    U.stretch(grid)
    var fit := func():
        var spacing := U.px(gap)
        var columns := floori((grid.size.x + spacing) / (U.px(minimum) + spacing))
        grid.columns = clampi(columns, 1, count)
    grid.resized.connect(fit)
    U.watch_palette(grid, fit)
    return grid
