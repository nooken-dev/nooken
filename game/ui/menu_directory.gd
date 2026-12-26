extends RefCounted
## Searchable rows shared by Devices and Plugins. Retain the filter on Back.
const U := preload("res://ui/paint.gd")
const BarsKit := preload("res://ui/bars/kit.gd")

var search: LineEdit
var scroll: ScrollContainer
var rows: VBoxContainer
var _empty: Label
var _params: Dictionary


func setup(parent: Control, label: String, params: Dictionary) -> void:
    _params = params
    var field := U.pad(parent, 0, 0)
    U.bind_appearance(field, ^"theme_override_constants/margin_right", U.scroll_thickness)
    search = U.input(field, label, params.get("filter", ""), U.ACTION)
    search.accessibility_name = label
    search.name = "DirectorySearch"
    search.text_changed.connect(_filter)
    search.text_submitted.connect(_open_first)
    scroll = U.scroll(parent)
    scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
    U.min_height(scroll, U.TILE_LG)
    var inset := U.stretch(U.pad(scroll, 0, U.SM))
    rows = U.col(inset, U.SM)
    _empty = U.wrap(U.txt(parent, L10n.text("No matches. Try another name."), U.SMALL, U.SOFT))
    _empty.hide()


func entry(title: String, summary: String, art: Texture2D, action: Callable, keywords := "") -> Button:
    var tile := U.button(rows, "", action, U.FACE, U.INK, "", U.ROW_MD, 0, U.R_CARD,
        null, true, "", true)
    tile.accessibility_name = title
    tile.accessibility_description = summary
    tile.tooltip_text = title
    tile.set_meta("search_terms", " ".join([title, summary, keywords]).to_lower())
    var line := U.row(tile, U.MD)
    line.name = "Line"
    U.fill(line, U.GAP)
    if BarsKit.active(): _bars_tile(line, art)
    else: U.texture(line, art, U.ICON_FEATURE)
    var text := U.col(line, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    text.name = "Text"
    U.stretch(text)
    U.trim(U.txt(text, title, U.BODY, U.INK, U.HEAVY)).name = "Title"
    U.trim(U.txt(text, summary, U.CAPTION, U.SOFT)).name = "Summary"
    U.glyph(line, "right", U.ICON_MD, U.PINE).name = "Arrow"
    return tile


func finish() -> void:
    _filter(search.text)


func _filter(query: String) -> void:
    _params.filter = query
    var needle := query.strip_edges().to_lower()
    var matched := false
    for row in rows.get_children():
        row.visible = needle.is_empty() or needle in row.get_meta("search_terms", "")
        matched = matched or row.visible
    scroll.visible = matched
    _empty.visible = not matched


func _open_first(_query: String) -> void:
    for row in rows.get_children():
        if row.visible:
            row.pressed.emit()
            return


## Under the bar HUD each icon sits on the neutral 32 px tile that Menu › Apps uses.
func _bars_tile(line: Control, art: Texture2D) -> void:
    var density := maxf(.01, line.get_viewport().get_final_transform().get_scale().y) if line.is_inside_tree() else 1.
    var side := BarsKit.of(32)
    var art_side := BarsKit.of(20)
    var frame := Panel.new()
    var style := StyleBoxFlat.new()
    style.bg_color = BarsKit.c("tile_system")
    style.border_color = BarsKit.c("tile_line")
    style.set_border_width_all(1)
    style.set_corner_radius_all(int(BarsKit.tile_radius(side) / density))
    style.corner_detail = 12
    frame.add_theme_stylebox_override("panel", style)
    frame.custom_minimum_size = Vector2.ONE * side / density
    frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    line.add_child(frame)
    var picture := TextureRect.new()
    picture.texture = BarsKit.resampled(art, art_side)
    picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
    frame.add_child(picture)
    picture.position = Vector2.ONE * (side - art_side) * .5 / density
    picture.size = Vector2.ONE * art_side / density
