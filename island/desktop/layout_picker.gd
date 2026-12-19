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
    var row := U.row(parent, U.SNUG)
    for mode: String in CHOICES:
        var active := mode == selected
        var color := U.WHITE if active else U.PINE
        var button := U.button(row,"",choose.bind(mode),U.PINE if active else U.WHITE,color,"",U.TILE_SM if defaults else U.ROW_MD,0,U.R_CONTROL)
        button.name = "Default"+mode.capitalize() if defaults else CHOICES[mode][0]
        button.custom_minimum_size.x = 88
        button.tooltip_text = CHOICES[mode][1]
        button.accessibility_name = mode.capitalize() + (" selected" if active else "") + ". " + button.tooltip_text
        U.stretch(button)
        var tile := U.col(button,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        U.fill(tile)
        U.glyph(tile,mode,U.ICON_FEATURE if defaults else U.ICON_XL,color).size_flags_horizontal = U.MID
        U.txt(tile,mode.capitalize(),U.SMALL if defaults else U.CAPTION,color,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        if active:
            U.anchor(U.glyph(button,"check",U.ICON_SM,U.MINT),Control.PRESET_TOP_RIGHT,Vector2(15,15),Vector2(-7,6))
