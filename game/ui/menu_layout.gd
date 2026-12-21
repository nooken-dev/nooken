extends RefCounted
## Let controls wrap and tiles follow the usable paper width, including when
## the scroll bar appears, the user changes the UI scale or a plugin adds rows.
const U := preload("res://ui/paint.gd")
const FileLabel := preload("res://ui/file_label.gd")


# An expanding button needs the icon and title centered as a single unit.
# Native left-aligned icons otherwise sit against the edge of the button.
static func action(parent: Control, title: String, key: String, invoke: Callable, height: StringName) -> Button:
    var button := U.button(parent,"",invoke,U.FACE,U.INK,"",height,0,U.R_SMALL)
    button.accessibility_name = title
    button.tooltip_text = title
    U.stretch(button)
    var pair := U.row(button,U.SM,BoxContainer.ALIGNMENT_CENTER)
    U.fill(pair,U.SNUG)
    U.glyph(pair,key,U.ICON_MD).name = "ActionIcon"
    var label := U.trim(U.txt(pair,title,U.SMALL,U.INK,U.HEAVY))
    label.name = "ActionLabel"
    U.bind_appearance(label,^"custom_maximum_size:x",func():
        return ceilf(U.font(U.HEAVY).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,U.px(U.SMALL)).x))
    return button


static func app_tile(parent: Control, title: String, art: Texture2D, invoke: Callable, compact := false) -> Button:
    var button := U.button(parent,"",invoke,U.FACE,U.INK,"",U.TILE_SM if compact else U.TILE_MD,0,U.R_CONTROL)
    button.accessibility_name = title
    button.tooltip_text = title
    U.style_shortcut(button,false,U.R_CONTROL)
    U.stretch(button)
    var box := U.col(button,U.SM,BoxContainer.ALIGNMENT_CENTER)
    box.name = "TileContent"
    U.fill(box,U.SNUG)
    var picture := U.texture(box,art,U.ICON_FEATURE if compact else U.ICON_HERO)
    picture.name = "AppArt"
    picture.size_flags_horizontal = U.MID
    caption(button,box,title,false).name = "Caption"
    return button


static func flow(parent: Control, gap := U.SM) -> HFlowContainer:
    var actions := HFlowContainer.new()
    actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.separation(actions, gap, &"h_separation")
    U.separation(actions, gap, &"v_separation")
    U.attach(parent, actions)
    return actions


# Keep a readable two-line caption when the grid gains or loses a column.
# The same middle elision keeps the extension visible on inventory files.
static func caption(tile: Button, parent: Control, title: String, selected: bool, alignment:=HORIZONTAL_ALIGNMENT_CENTER) -> Label:
    var ink := U.ACTIVE_INK if selected else U.INK
    var label := U.trim(U.txt(parent, "", U.SMALL, ink, U.HEAVY, alignment))
    if alignment==HORIZONTAL_ALIGNMENT_LEFT:U.stretch(label)
    U.separation(label, U.TIGHT, &"line_spacing")
    var fit := func():
        var width := label.size.x if alignment==HORIZONTAL_ALIGNMENT_LEFT else tile.size.x - U.px(U.LG)
        width=maxf(U.px(U.ROW_SM),width)
        label.text = FileLabel.fit(title, U.font(U.HEAVY), width)
    var measured:Control=label if alignment==HORIZONTAL_ALIGNMENT_LEFT else tile
    measured.resized.connect(fit)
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
