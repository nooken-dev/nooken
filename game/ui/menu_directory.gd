extends RefCounted
## Searchable rows shared by Devices and Plugins. Retain the filter on Back.
const U := preload("res://ui/paint.gd")

var search: LineEdit
var scroll: ScrollContainer
var rows: VBoxContainer
var _empty: Label
var _params: Dictionary
var _submit: Callable


func setup(parent: Control, label: String, params: Dictionary, submit := Callable()) -> void:
    _params = params
    _submit = submit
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


func _tile(action: Callable) -> Button:
    return U.button(null, "", action, U.FACE, U.INK, "", U.ROW_MD, 0, U.R_CARD,
        null, true, "", true)


func entry(title: String, summary: String, art: Texture2D, action: Callable, keywords := "") -> Button:
    # Let the live container see the completed row once, including both trimmed labels.
    var tile := _tile(action)
    tile.accessibility_name = title
    tile.accessibility_description = summary
    tile.tooltip_text = title
    tile.set_meta("search_terms", " ".join([title, summary, keywords]).to_lower())
    var line := U.row(tile, U.MD)
    line.name = "Line"
    U.fill(line, U.GAP)
    U.texture(line, art, U.ICON_FEATURE).name = "Artwork"
    var text := U.col(line, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    text.name = "Text"
    U.stretch(text)
    U.trim(U.txt(text, title, U.BODY, U.INK, U.HEAVY)).name = "Title"
    U.trim(U.txt(text, summary, U.CAPTION, U.SOFT)).name = "Summary"
    U.glyph(line, "right", U.ICON_MD, U.PINE).name = "Arrow"
    rows.add_child(tile)
    return tile


func finish() -> void:
    _filter(search.text)


func _filter(query: String) -> void:
    # A complete link can also be a prefix of a longer one. Wait for Enter when typing.
    if _submit.is_valid():
        var previous: String = _params.get("filter", "")
        # Replacing selected text can make the field shorter even on a paste.
        var pasted := query.length() > previous.length() + 1 or (search.caret_column > 1
            and not previous.begins_with(query.left(search.caret_column - 1)))
        if pasted and _submit.call(query): return
    _params.filter = query
    var needle := query.strip_edges().to_lower()
    var matched := false
    for row in rows.get_children():
        row.visible = needle.is_empty() or needle in row.get_meta("search_terms", "")
        matched = matched or row.visible
    scroll.visible = matched
    _empty.visible = not matched


func _open_first(query: String) -> void:
    if _submit.is_valid() and _submit.call(query): return
    for row in rows.get_children():
        if row.visible:
            row.pressed.emit()
            return
