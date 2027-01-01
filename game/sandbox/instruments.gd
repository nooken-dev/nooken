extends RefCounted
## These two tools use the same window controls as hosted applications.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Navigation := preload("res://sandbox/navigation.gd")

var _position: Label
var _bearing: Label
var _zoom: Label
var _return: Button
var _last_reading := Vector3.INF
var _last_zoom := 0


func register(scene) -> void:
    scene.desktop.add_tool("navigation", L10n.text("Navigation"), _navigation(scene),
        Vector2(U.px(U.PICKER) * 2, U.px(U.LIMIT)))
    scene.desktop.add_tool("controls", L10n.text("Controls"), _controls(),
        Vector2(U.px(U.PICKER) * 2 + U.px(U.GUTTER), U.px(U.PICKER) * 2))


func _page(id: String) -> ScrollContainer:
    var page := Enamel.scroll(null)
    page.name = id
    return page


func _contents(page: ScrollContainer) -> VBoxContainer:
    var padding := U.pad(page, U.MD, U.SM)
    U.stretch(padding, true)
    return U.col(padding, U.MD)


func _navigation(scene) -> Control:
    var page := _page("Navigation")
    var contents := _contents(page)
    var face := U.sheet(contents, &"sandbox.field", 0, U.LG, U.MD)
    Enamel.panel(face, Enamel.Face.WELL, U.LG, U.MD)
    var readings := U.col(face, U.XS)
    var here := U.row(readings, U.SM)
    U.glyph(here, "location", U.ICON, &"sandbox.windows")
    _position = Enamel.label(U.trim(U.txt(here, "", U.TITLE, &"sandbox.readout", U.HEAVY)), true)
    _position.uppercase = false
    _bearing = Enamel.label(U.txt(here, "", U.HEADING, &"sandbox.windows"), true)
    var projection := U.col(contents, U.XS)
    var title := L10n.text("Camera projection")
    Enamel.label(U.txt(projection, title, U.BODY, &"sandbox.readout"))
    var picker := U.dropdown(projection, title)
    picker.name = "CameraProjection"
    picker.allow_reselect = true
    picker.add_item(L10n.text("Isometric"), Navigation.Mode.ISOMETRIC)
    picker.add_item(L10n.text("Perspective"), Navigation.Mode.PERSPECTIVE)
    picker.select(scene.navigation.mode)
    Enamel.button(picker)
    picker.item_selected.connect(func(index: int):
        if index == Navigation.Mode.ISOMETRIC: scene.navigation.isometric_preset()
        else: scene.navigation.set_mode(Navigation.Mode.PERSPECTIVE)
    )
    scene.navigation.mode_changed.connect(picker.select)
    var zoom := U.row(contents, U.SM)
    _icon(zoom, "minus", L10n.text("Zoom out"), scene.action.bind("out"))
    _zoom = Enamel.label(U.trim(U.txt(zoom, "", U.LEAD, &"sandbox.readout", U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)))
    _icon(zoom, "plus", L10n.text("Zoom in"), scene.action.bind("in"))
    var orbit := U.row(contents, U.SM)
    _icon(orbit, "left", L10n.text("Orbit left"), scene.action.bind("left"))
    # Fill the entire space between the two arrows, even on a tiled desktop.
    var center := U.secondary(null, L10n.text("Center"), scene.action.bind("center"), "camera")
    center.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    orbit.add_child(U.stretch(Enamel.button(center)))
    _icon(orbit, "right", L10n.text("Orbit right"), scene.action.bind("right"))
    _return = Enamel.button(U.primary(contents, L10n.text("Walk to start"), scene.action.bind("return"), "home"), true)
    return page


func _icon(parent: Control, symbol: String, label: String, callback: Callable) -> void:
    var button := Enamel.button(U.secondary(parent, "", callback, symbol))
    button.tooltip_text = label
    button.accessibility_name = label


func update(position: Vector3, yaw: float, zoom: float) -> void:
    if not _position.is_visible_in_tree(): return
    var reading := Vector3(position.x, -position.z, yaw).snapped(Vector3(.1, .1, .001))
    var percent := roundi(zoom * 100.)
    _return.disabled = position.length() < .1
    if reading == _last_reading and _last_zoom == percent: return
    _last_reading = reading
    _last_zoom = percent
    _position.text = "%.1f, %.1f m" % [reading.x, reading.y]
    _bearing.text = "%03d°" % posmod(-roundi(rad_to_deg(yaw)), 360)
    _zoom.text = L10n.text("Zoom %d%%") % percent


func _controls() -> Control:
    var page := _page("Controls")
    var contents := _contents(page)
    _shortcut(contents, "WASD / ↑←↓→", L10n.text("Walk"))
    _shortcut(contents, "Shift", L10n.text("Hold while walking to run"))
    _shortcut(contents, L10n.text("Click", &"sandbox"), L10n.text("Move to a point. Hold and drag to steer."))
    _shortcut(contents, L10n.text("Right drag"), L10n.text("Orbit and tilt the camera"))
    _shortcut(contents, L10n.text("Middle drag"), L10n.text("Pan the camera. Shift + right drag also works."))
    _shortcut(contents, "+ / −", L10n.text("Zoom with the keys, wheel or pinch"))
    _shortcut(contents, "Q / R", L10n.text("Orbit left or right"))
    _shortcut(contents, "P", L10n.text("Switch between Isometric and Perspective"))
    _shortcut(contents, "YouTube", L10n.text("Open YouTube in Firefox to place its live screen."))
    _shortcut(contents, L10n.text("Click device"), L10n.text("Expand its Firefox window."))
    _shortcut(contents, L10n.text("Drag device"), L10n.text("Drag the frame to move it. Shift + drag turns it."))
    _shortcut(contents, L10n.text("Move device"), L10n.text("Choose a spot or use arrows. Enter places it. Esc cancels."))
    _shortcut(contents, "Home", L10n.text("Reset the camera and follow the player"))
    _shortcut(contents, "1 – 8", L10n.text("Use the numbered actions"))
    _shortcut(contents, "Ctrl + Alt + A", L10n.text("Open the app launcher"))
    _shortcut(contents, "Super + Space", L10n.text("Open the app launcher"))
    _shortcut(contents, "Ctrl + 1 – 4", L10n.text("Switch workspace"))
    _shortcut(contents, "Ctrl + Shift + 1 – 4", L10n.text("Move the active window"))
    _shortcut(contents, "Esc", L10n.text("Release focus, close a menu or stop walking"))
    _shortcut(contents, "F1", L10n.text("Show controls"))
    _shortcut(contents, "F11", L10n.text("Full screen"))
    return page


func _shortcut(parent: Control, key: String, description: String) -> void:
    var row := U.row(parent, U.MD)
    var keycap := U.key(row, key, &"sandbox.ink", &"sandbox.keycap")
    Enamel.key(keycap)
    U.min_width(keycap, U.WIDE)
    Enamel.label(U.wrap(U.txt(row, description, U.LEAD, &"sandbox.readout", U.STRONG)))
