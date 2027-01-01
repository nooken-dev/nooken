extends RefCounted
## These two tools use the same window controls as hosted applications.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Navigation := preload("res://sandbox/navigation.gd")

var _position: Label
var _bearing: Label
var _zoom: Label
var _last_reading := Vector3.INF
var _last_zoom := 0


func register(scene) -> void:
    scene.desktop.add_tool("navigation", L10n.text("Navigation"), _navigation(scene),
        Vector2(U.px(U.LIMIT) + U.px(U.SNUG), U.px(U.EDIT_TALL)))
    scene.desktop.add_tool("controls", L10n.text("Controls"), _controls(),
        Vector2(U.px(U.LIMIT) + U.px(U.ROW_LG), U.px(U.LIMIT) + U.px(U.TOOL)))


func _page(id: String) -> ScrollContainer:
    var page := Enamel.scroll(null)
    page.name = id
    return page


func _contents(page: ScrollContainer) -> VBoxContainer:
    var padding := U.pad(page, U.SM, U.SM)
    U.stretch(padding, true)
    return U.col(padding, U.SM)


func _navigation(scene) -> Control:
    var page := _page("Navigation")
    var contents := _contents(page)
    var readings := U.grid(contents, 2, U.SM)
    U.min_height(readings, U.DENSE)
    readings.draw.connect(_divider.bind(readings, true))
    U.watch_draw(readings)
    U.separation(readings, U.XXS, &"v_separation")
    var here := U.stretch(U.row(readings, U.SM))
    U.glyph(here, "location", U.ICON_SM, &"sandbox.windows")
    _position = Enamel.label(U.trim(U.txt(here, "", U.TITLE, &"sandbox.readout", U.HEAVY)), true)
    _position.uppercase = false
    _bearing = Enamel.label(U.txt(readings, "", U.HEADING, &"sandbox.windows"), true)
    var projection := U.grid(contents, 2, U.SNUG)
    var title := L10n.text("Camera projection")
    Enamel.label(U.wrap(U.txt(projection, title, U.CAPTION, &"sandbox.readout")))
    var picker := U.dropdown(projection, title)
    picker.name = "CameraProjection"
    picker.allow_reselect = true
    picker.add_item(L10n.text("Isometric"), Navigation.Mode.ISOMETRIC)
    picker.add_item(L10n.text("Perspective"), Navigation.Mode.PERSPECTIVE)
    picker.select(scene.navigation.mode)
    Enamel.button(picker)
    U.min_width(picker, U.EDIT_MEDIUM)
    picker.item_selected.connect(func(index: int):
        if index == Navigation.Mode.ISOMETRIC: scene.navigation.isometric_preset()
        else: scene.navigation.set_mode(Navigation.Mode.PERSPECTIVE)
    )
    scene.navigation.mode_changed.connect(picker.select)
    var zoom := U.row(contents, U.SM)
    var smaller := _icon(zoom, "minus", L10n.text("Zoom out"), scene.action.bind("out"))
    _zoom = Enamel.label(U.trim(U.txt(zoom, "", U.LEAD, &"sandbox.readout", U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)))
    var larger := _icon(zoom, "plus", L10n.text("Zoom in"), scene.action.bind("in"))
    var orbit := U.row(contents, U.SM)
    _icon(orbit, "left", L10n.text("Orbit left"), scene.action.bind("left"))
    # Fill the entire space between the two arrows, even on a tiled desktop.
    var center_text := L10n.text("Center")
    var center := U.secondary(null, center_text, scene.action.bind("center"), "camera")
    center.accessibility_name = center_text
    center.tooltip_text = L10n.text("Reset the camera view")
    center.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    orbit.add_child(U.stretch(Enamel.button(center)))
    _icon(orbit, "right", L10n.text("Orbit right"), scene.action.bind("right"))
    var fit := func():
        var compact := page.size.x < U.px(U.LIMIT) - U.px(U.SECTION)
        if compact == (readings.columns == 1): return
        readings.columns = 1 if compact else 2
        projection.columns = readings.columns
        U.min_width(picker, U.NORMAL if compact else U.EDIT_MEDIUM)
        center.text = "" if compact else center_text
        smaller.size_flags_horizontal = U.H if compact else Control.SIZE_FILL
        larger.size_flags_horizontal = U.H if compact else Control.SIZE_FILL
        if compact:
            _zoom.reparent(contents, false)
            contents.move_child(_zoom, zoom.get_index())
        else:
            _zoom.reparent(zoom, false)
            zoom.move_child(_zoom, 1)
    page.resized.connect(fit)
    U.watch_palette(page, fit)
    return page


func _icon(parent: Control, symbol: String, label: String, callback: Callable) -> Button:
    var button := Enamel.button(U.secondary(parent, "", callback, symbol))
    button.tooltip_text = label
    button.accessibility_name = label
    return button


func update(position: Vector3, yaw: float, zoom: float) -> void:
    if not _position.is_visible_in_tree(): return
    var reading := Vector3(position.x, -position.z, yaw).snapped(Vector3(.1, .1, .001))
    var percent := roundi(zoom * 100.)
    if reading == _last_reading and _last_zoom == percent: return
    _last_reading = reading
    _last_zoom = percent
    _position.text = "%.1f, %.1f m" % [reading.x, reading.y]
    _bearing.text = "%03d°" % posmod(-roundi(rad_to_deg(yaw)), 360)
    _zoom.text = L10n.text("Zoom %d%%") % percent


func _controls() -> Control:
    var page := _page("Controls")
    var contents := _contents(page)
    _shortcut(contents, L10n.text("Click", &"sandbox"), L10n.text("Return focus to the scene."))
    _shortcut(contents, L10n.text("Right drag"), L10n.text("Orbit and tilt the camera"))
    _shortcut(contents, L10n.text("Middle drag"), L10n.text("Pan the camera. Shift + right drag also works."))
    _shortcut(contents, "+ / −", L10n.text("Zoom with the keys, wheel or pinch"))
    _shortcut(contents, "Q / R", L10n.text("Orbit left or right"))
    _shortcut(contents, "P", L10n.text("Switch between Isometric and Perspective"))
    _shortcut(contents, "YouTube", L10n.text("Open YouTube in Firefox to place the projector."))
    _shortcut(contents, L10n.text("Click device"), L10n.text("Expand its Firefox window."))
    _shortcut(contents, L10n.text("Drag device"), L10n.text("Drag the frame to move it. Shift + drag turns it."))
    _shortcut(contents, L10n.text("Move device"), L10n.text("Choose a spot or use arrows. Enter places it. Esc cancels."))
    _shortcut(contents, "Home", L10n.text("Reset the camera view"))
    _shortcut(contents, "1 – 8", L10n.text("Use the numbered actions"))
    _shortcut(contents, "Ctrl + Alt + A", L10n.text("Open the app launcher"))
    _shortcut(contents, "Super + Space", L10n.text("Open the app launcher"))
    _shortcut(contents, "Ctrl + 1 – 4", L10n.text("Switch workspace"))
    _shortcut(contents, "Ctrl + Shift + 1 – 4", L10n.text("Move the active window"))
    _shortcut(contents, "Esc", L10n.text("Release focus or close a menu"))
    _shortcut(contents, "F1", L10n.text("Show controls"))
    _shortcut(contents, "F11", L10n.text("Full screen"))
    var fit := func():
        var columns := 1 if page.size.x < U.px(U.LIMIT) else 2
        if (contents.get_child(0) as GridContainer).columns == columns: return
        var width := U.MINI if columns == 1 else U.NORMAL
        for row: GridContainer in contents.get_children():
            row.columns = columns
            U.min_width(row.get_child(0), width)
    page.resized.connect(fit)
    U.watch_palette(page, fit)
    return page


func _divider(row: GridContainer, below: bool) -> void:
    var y: float = row.size.y if below else -U.px(U.XS)
    row.draw_rect(Rect2(0., y, row.size.x, U.px(U.RULE)), U.color(&"sandbox.divider"))


func _shortcut(parent: Control, key: String, description: String) -> void:
    var row := U.grid(parent, 2, U.MD)
    if row.get_index() > 0:
        row.draw.connect(_divider.bind(row, false))
        U.watch_draw(row)
    U.separation(row, U.XXS, &"v_separation")
    var slot := U.row(row, 0)
    U.min_width(slot, U.NORMAL)
    var keycap := U.key(slot, key, &"sandbox.ink", &"sandbox.keycap")
    Enamel.key(keycap)
    Enamel.label(U.wrap(U.txt(row, description, U.LEAD, &"sandbox.readout", U.STRONG)))
