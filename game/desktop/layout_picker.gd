extends RefCounted
## Shared previews for the current desk and the island-wide default.
const Config := preload("res://config/game_config.gd")
const U = preload("res://ui/paint.gd")
const CHOICES := {
    "dwindle": ["DwindleWindows", "Split the focused pane when an app opens.", "Dwindle"],
    "tiled": ["TileWindows", "Arrange windows in an even grid.", "Tiled"],
    "floating": ["FloatWindows", "Move and resize windows freely. Drag to an edge to snap.", "Floating"],
    "niri": ["NiriWindows", "Scroll sideways between columns with Shift + wheel.", "Niri"]
}

static func label(mode: String) -> String:
    return L10n.text(CHOICES[mode][2])

static func description(mode: String) -> String:
    return L10n.text(CHOICES[mode][1])

static func draw(parent: Control, selected: String, choose: Callable, defaults := false) -> void:
    var row: Control = U.row(parent,U.GAP) if defaults else parent
    for mode: String in CHOICES:
        var active := mode == selected
        var color := U.ACTIVE_INK if active else U.INK
        # Flat menu rows share a contour for their fill and keyboard highlight.
        # The raised default choices still use the standard choice treatment.
        var button := U.button(row,"",choose.bind(mode),U.CLEAR,U.INK,"",U.LARGE if defaults else U.ACTION,
            0,U.R_CONTROL if defaults else U.R_SMALL,null,true,"",not defaults)
        button.name = "Default"+mode.capitalize() if defaults else CHOICES[mode][0]
        U.stretch(button)
        var content := U.row(button,U.SM,BoxContainer.ALIGNMENT_CENTER)
        U.fill(content,U.GAP)
        if defaults:
            U.min_width(button,U.SHORT)
            U.set_choice(button,active)
            button.disabled = Config.prefers_file("desktop.layout","default_window_layout")
        else:
            U.min_width(button,U.PICKER)
            if active:
                # Draw fill and stroke on one path. Stacking two antialiased
                # contours leaves a pale fringe outside dark rounded corners.
                var plain := U.plate(U.ACTIVE,U.R_SMALL)
                var focused := U.plate(U.ACTIVE,U.R_SMALL,0,0,0,U.ACTIVE_INK,U.FOCUS)
                button.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
                button.focus_entered.connect(_selected_face.bind(button,focused))
                button.focus_exited.connect(_selected_face.bind(button,plain))
                _selected_face(button,plain)
            U.glyph(content,mode,U.ICON_MD,color)
        var title := label(mode)
        var caption := U.txt(content,title,U.SMALL,color,U.HEAVY)
        if not defaults:
            U.stretch(caption)
            if active:
                var check := U.sheet(content,U.FRAME_RIM,U.R_FRAME,U.XS,U.XS)
                check.mouse_filter = Control.MOUSE_FILTER_IGNORE
                check.size_flags_vertical = U.MID
                U.glyph(check,"check",U.ICON_SM,U.KEYCAP)
        button.tooltip_text = description(mode)
        button.accessibility_name = title + (L10n.text(" selected") if active else "") + ". " + button.tooltip_text


static func _selected_face(button: Button, face: StyleBoxFlat) -> void:
    for state in ["normal","pressed","hover","hover_pressed"]:
        button.add_theme_stylebox_override(state,face)
