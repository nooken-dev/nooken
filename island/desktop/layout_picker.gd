extends RefCounted
## Shared previews for the current desk and the island-wide default.
const U = preload("res://ui/paint.gd")
const CHOICES := {
    "dwindle": ["DwindleWindows", "Split the focused pane when an app opens."],
    "tiled": ["TileWindows", "Arrange windows in an even grid."],
    "floating": ["FloatWindows", "Move and resize windows freely. Drag to an edge to snap."],
    "niri": ["NiriWindows", "Scroll sideways between columns with Shift + wheel."]
}

static func draw(parent: Control, selected: String, choose: Callable, defaults := false) -> void:
    var row := U.row(parent, 7)
    for mode: String in CHOICES:
        var active := mode == selected
        var color := U.WHITE if active else U.PINE
        var button := U.button(row,"",choose.bind(mode),U.PINE if active else U.WHITE,color,"",104 if defaults else 76,0,15)
        button.name = "Default"+mode.capitalize() if defaults else CHOICES[mode][0]
        button.custom_minimum_size.x = 88
        button.tooltip_text = CHOICES[mode][1]
        button.accessibility_name = mode.capitalize() + (" selected" if active else "") + ". " + button.tooltip_text
        U.stretch(button)
        var tile := U.col(button,3,BoxContainer.ALIGNMENT_CENTER)
        U.fill(tile)
        U.glyph(tile,mode,42. if defaults else 32.,color).size_flags_horizontal = U.MID
        U.txt(tile,mode.capitalize(),17 if defaults else 15,color,860,HORIZONTAL_ALIGNMENT_CENTER)
        if active:
            U.anchor(U.glyph(button,"check",15.,U.MINT),Control.PRESET_TOP_RIGHT,Vector2(15,15),Vector2(-7,6))
