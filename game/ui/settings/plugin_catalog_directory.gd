extends "res://ui/menu_directory.gd"
## Catalog rows all have the same face. Keep one set of live Paint surfaces per
## directory until a row needs to animate a tint independently of its neighbors.
var _faces: Dictionary[StringName, StyleBoxFlat] = {}


func _tile(action: Callable) -> Button:
    if _faces.is_empty():
        var sample := super._tile(Callable())
        for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
            _faces[state] = sample.get_theme_stylebox(state) as StyleBoxFlat
        sample.free()

    # The labels and artwork are children. The button itself has no text or icon.
    var tile := Button.new()
    U.min_height(tile, U.ROW_MD)
    tile.size_flags_vertical = U.MID
    tile.set_meta(&"inset_focus", true)
    tile.set_meta(&"paint_component", "button")
    U.connect_click(tile, action)
    tile.begin_bulk_theme_override()
    for state in _faces:
        tile.add_theme_stylebox_override(state, _faces[state])
    tile.end_bulk_theme_override()
    U.bevel(tile, _faces[&"normal"], U.BUTTON_LIP, U.BUTTON_BEVEL)
    tile.mouse_entered.connect(_own_faces.bind(tile, true))
    tile.button_down.connect(_own_faces.bind(tile, false))
    return tile


func _own_faces(tile: Button, hover: bool) -> void:
    tile.mouse_entered.disconnect(_own_faces.bind(tile, true))
    tile.button_down.disconnect(_own_faces.bind(tile, false))
    tile.begin_bulk_theme_override()
    U.style_button(tile, U.FACE, U.INK, U.R_CARD)
    tile.end_bulk_theme_override()
    # Paint's new listeners start with the next signal. Forward this one too,
    # including a keyboard press on a row the pointer has never visited.
    if hover: U._hover_button(tile, true)
    else: U._press_button(tile, true)
