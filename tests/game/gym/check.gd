extends RefCounted
## Run with --gym-check. Headless runs exercise navigation and timing.
## A windowed run also captures the live studio, thumbnails and comparisons.
var tree: SceneTree
var app: Control
var failures := 0
var checks := 0
var rendered := false


func _check(ok: bool, words: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL Gym ", words)


func _settle(frames := 3) -> void:
    for i in frames: await tree.process_frame
    if rendered:
        for i in 96:
            if not app.slides._busy: break
            await tree.process_frame
        await RenderingServer.frame_post_draw


func _capture(id: String) -> void:
    await _settle()
    _check(app._layout.size.x <= app.size.x + 1., "layout width " + id)
    _check(app._layout.size.y <= app.size.y + 1., "layout height " + id)
    _check(app.canvas.size.y > 240., "stage available " + id)
    _check(app.controls.body.size.x <= app._sidebar.size.x, "sidebar width " + id)
    for button: Button in app.find_children("*", "Button", true, false):
        if button.is_visible_in_tree() and not button.get_parent() is ScrollBar:
            _check(button.size.x > 0. and button.size.y > 0., "button area " + button.accessibility_name)
    if not rendered: return
    var shot := tree.root.get_texture().get_image()
    _check(shot.save_png(app.output.path_join(id + ".png")) == OK, "saved " + id)
    var model: Image = app.studio.get_texture().get_image()
    _check(model.get_used_rect().has_area(), "visible model " + id)
    _check(not app.slides._busy, "rendered thumbnails " + id)


func run(desk) -> int:
    app = desk
    tree = desk.get_tree()
    rendered = DisplayServer.get_name() != "headless"
    if rendered: DirAccess.make_dir_recursive_absolute(desk.output)
    await _capture("body")
    _check(desk.cast.size() >= 8 and desk.props.size() > 100, "loaded the staged collections")
    desk.select_view("Face")
    desk.choose("wink")
    await _capture("face")
    var skin = desk.studio.motion.actor._courier
    var lids: Vector3 = skin._lids
    desk.seek(78)
    desk.seek(30)
    _check(lids == skin._lids and lids.x > .99 and lids.y < .01, "left wink after a backwards seek")
    desk.show_tab("Rig")
    await _settle()
    desk.controls._edit(.67, "jaw", -1)
    desk.controls._edit(.26, "closed", 0)
    desk.controls._edit(.39, "grip", 1)
    _check(is_equal_approx(skin.face.get_blend_shape_value(skin.JAW), .67), "jaw override")
    _check(is_equal_approx(skin.suit.get_blend_shape_value(1), .39), "independent grip")
    desk.controls._release("closed")
    _check(not desk.options.has("closed") and desk.options.has("jaw"), "release only the eyes")
    await _capture("rig")
    desk.select_view("Animation")
    desk.choose("walk", 19)
    desk.canvas.gesture = true
    desk.transport.marker(1)
    _check(desk.tick == 34, "walk marker")
    await _capture("walk")
    desk.canvas.gesture = false
    desk.show_tab("Inspect")
    desk.show_surface("wire")
    await _capture("wire")
    var parts: Array = desk.studio.inspection.parts()
    desk.show_surface("normals", parts[0])
    _check(desk.studio.inspection.summary().meshes == 1, "isolating a mesh")
    desk.show_surface("lit")
    desk.select_actor(1)
    await _settle()
    desk.choose("thinking")
    desk.show_tab("Light")
    await _settle()
    desk.controls._preset("Sunset")
    await _capture("light")
    desk.select_view("Objects")
    desk.reset()
    await _capture("objects")
    desk.controls._query("no match for this phrase")
    _check(desk.controls._matches().is_empty(), "search empty state")
    desk.controls._query("lamp")
    _check(desk.controls._matches().size() >= 1, "search by item")
    desk.controls._query("")
    desk.choose("turn", 90)
    _check(is_equal_approx(desk.studio.orbit.x, desk.subject.angle.x + 90.), "quarter turn")
    await _settle()
    if rendered:
        _check(desk.canvas.pin("Reference"), "pin a real still")
        desk.show_tab("Compare")
        desk.show_surface("clay")
        await _capture("pair")
        desk.controls._mode("Wipe")
        await _capture("wipe")
    desk.reset()
    _check(desk.studio.mode == "lit" and desk.canvas.comparison == "Single", "reset inspection")
    await _settle()
    print("Gym %d characters and %d objects · %d checks, %d failures" % [desk.cast.size(), desk.props.size(), checks, failures])
    return 1 if failures else 0
