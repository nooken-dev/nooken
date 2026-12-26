extends RefCounted
## Let controls wrap and tiles follow the usable paper width, including when
## the scroll bar appears, the user changes the UI scale or a plugin adds rows.
const U := preload("res://ui/paint.gd")
const FileLabel := preload("res://ui/file_label.gd")


# Keep spacing with the relationship it describes. The screen owns the gap
# between sections, a section owns its rows, and a label owns only its hint.
static func section(parent: Control, title: String, gap := U.MD) -> VBoxContainer:
    var group := U.col(parent,gap)
    U.wrap(U.txt(group,title,U.LEAD,U.INK,U.HEAVY))
    return group


static func hint(parent: Control, words: String) -> Label:
    return U.wrap(U.txt(parent,words,U.SMALL,U.SOFT,U.REGULAR))


# One destination, one hit target. A link announces its destination and
# keeps the directional cue aligned even when the description wraps.
static func link(parent: Control, id: String, title: String, description: String,
        icon: String, invoke: Callable, external := false) -> Button:
    var surface := U.sheet(parent,U.WHITE,U.R_CONTROL,0,0)
    var button := U.button(surface,"",invoke,U.CLEAR,U.INK,"",U.ROW_SM)
    button.name = id
    button.size_flags_vertical = Control.SIZE_FILL
    button.accessibility_name = title
    button.accessibility_description = description
    var line := U.row(U.pad(surface,U.LG,U.MD),U.MD)
    U.glyph(line,icon,U.ICON,U.HEADING_INK)
    var copy := U.stretch(U.col(line,U.XXS,BoxContainer.ALIGNMENT_CENTER))
    U.wrap(U.txt(copy,title,U.BODY,U.INK,U.HEAVY))
    if description: hint(copy,description)
    U.glyph(line,"launch" if external else "right",U.ICON_MD,U.SOFT)
    return button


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
    var button := U.shortcut_tile(parent,invoke,U.TILE_SM if compact else U.TILE_MD)
    button.accessibility_name = title
    button.tooltip_text = title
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


# Build the exit before the commit action. Keep actions at the trailing
# edge and let them wrap in order when a larger typeface needs the room.
static func decisions(parent: Control) -> HFlowContainer:
    var actions := flow(parent,U.SM)
    actions.alignment = FlowContainer.ALIGNMENT_END
    U.stretch(actions)
    return actions


# The editor and this prompt take turns in the same body. Keep the question,
# consequence and actions together, even when the actions need a second line.
static func confirmation(parent: Control, title: String, detail: String, prefix: String) -> HFlowContainer:
    var box := U.col(U.sheet(parent,U.WHITE,U.R_GROUP,U.LG,U.LG),U.MD)
    U.wrap(U.txt(box,title,U.LEAD,U.DARK,U.HEAVY)).name = prefix + "Title"
    U.wrap(U.txt(box,detail,U.BODY,U.INK,U.REGULAR)).name = prefix + "Detail"
    return decisions(box)


# Tiles have room for two lines. Action rows fit a single line beside the icon.
static func caption(tile: Button, parent: Control, title: String, selected: bool, in_row := false) -> Label:
    var ink := U.ACTIVE_INK if selected else U.INK
    var alignment := HORIZONTAL_ALIGNMENT_LEFT if in_row else HORIZONTAL_ALIGNMENT_CENTER
    var label := U.trim(U.txt(parent, "", U.SMALL, ink, U.HEAVY, alignment))
    U.separation(label, U.TIGHT, &"line_spacing")
    var fit := func():
        var width := label.size.x if in_row else maxf(U.px(U.ROW_SM), tile.size.x - U.px(U.LG))
        label.text = FileLabel.fit(title, U.font(U.HEAVY), width, U.px(U.SMALL), in_row)
    var measured: Control = label if in_row else tile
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
