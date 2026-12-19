extends "res://qa/managed_windows.gd"
## Exercise the headset with live Wayland pixels, on a disposable island.

func add_neighbour(side: String) -> bool:
    var button: Button = desk.controls.root.find_child("Add" + side,true,false)
    if not button or not button.is_visible_in_tree():
        check(false, "Visible add control " + side)
        return false
    # Release on the next frame like a physical click.
    await hit(button.get_global_rect().get_center())
    await pause(.4)
    check(desk.layout.pending >= 0, "Add " + side.to_lower() + " previews a new screen")
    return desk.layout.pending >= 0

func check_facing(screen, camera: Camera3D) -> void:
    var actor: Node3D = game.stage.player
    var forward := actor.global_basis.z
    var center: Vector3 = screen.global_position - actor.global_position
    check(center.dot(forward) > 1. and absf(center.dot(actor.global_basis.x)) < .01
        and screen.global_basis.z.normalized().dot(forward) < -.9 and screen.global_basis.z.y < 0.,
        "Screen faces down toward Kitt from the direction Kitt is looking")
    var cap := camera.unproject_position(actor.global_position + Vector3.UP * 1.75)
    var bottom := camera.unproject_position(screen.to_global(Vector3.DOWN * (screen.aperture.y*.5+screen.RIM)))
    check(cap.y > bottom.y and root.get_visible_rect().has_point(cap), "The frame leaves Kitt's head uncovered")

func drag_corner(screen) -> void:
    var old: Vector2 = screen.aperture
    var top_right := Vector3(old.x, old.y, 0.) * .5
    var target := top_right - Vector3(old.x * .17, old.y * .08, 0.)
    await drag(desk.lens.unproject_position(screen.to_global(top_right)),
        desk.lens.unproject_position(screen.to_global(target)))
    check(screen.aperture.is_equal_approx(old * Vector2(.83, .92))
        and screen.content == screen.aperture and desk.mode == desk.Mode.EDIT,
        "Arrange changes width and height independently and the live image follows")

func wait_for_frame(screen) -> bool:
    var target: Vector2i = screen.frame_pixels()
    var deadline := Time.get_ticks_msec() + 3000
    while screen.pixels != target and Time.get_ticks_msec() < deadline:
        await process_frame
    return screen.pixels == target

func check_walking_resize(screen) -> void:
    desk.show_in_world(screen.id)
    await pause(.35)
    var camera := root.get_camera_3d()
    var before: Vector2 = screen.aperture
    var native: Vector2i = screen.frame_pixels()
    var at := camera.unproject_position(screen.to_global(Vector3.RIGHT * before.x * .5))
    var target := camera.unproject_position(screen.to_global(Vector3.RIGHT * before.x * .38))
    await drag(at, target)
    check(desk.mode == desk.Mode.WALK and screen.aperture.is_equal_approx(before * Vector2(.88, 1.)),
        "A side drag on the island changes width alone")
    check(await wait_for_frame(screen) and screen.pixels.x < native.x and screen.pixels.y == native.y,
        "The app uses the new width on release and keeps its height")

func turn_screen(screen: Node3D, delta: Vector2, tilt := false, capture := "") -> void:
    var point := root.get_camera_3d().unproject_position(screen.global_position)
    for down in [true, false]:
        var button := InputEventMouseButton.new()
        button.button_index = MOUSE_BUTTON_RIGHT
        button.pressed = down
        button.position = point
        button.global_position = point
        button.shift_pressed = tilt and down
        root.push_input(button, true)
        await process_frame
        if not down: break
        for step in 6:
            point += delta / 6.
            var motion := InputEventMouseMotion.new()
            motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
            motion.shift_pressed = tilt
            motion.position = point
            motion.global_position = point
            motion.relative = delta / 6.
            root.push_input(motion, true)
            await process_frame
        if capture: await shot(capture)

func check_rotation(screen) -> void:
    var start: Transform3D = screen.global_transform
    await turn_screen(screen, Vector2(90,100), false, "turn")
    var turn: Vector3 = screen.rotation
    check(is_equal_approx(start.basis.orthonormalized().get_euler().x,turn.x) and is_zero_approx(turn.z)
        and absf(start.basis.x.normalized().dot(screen.global_basis.x.normalized())-cos(deg_to_rad(27.)))<.001,
        "A diagonal drag on live Firefox only turns horizontally")
    await turn_screen(screen, Vector2(80,185), true, "tilt")
    check(is_equal_approx(screen.rotation.x,deg_to_rad(20.)) and is_equal_approx(screen.rotation.y,turn.y)
        and is_zero_approx(screen.rotation.z) and screen.global_position.is_equal_approx(start.origin),
        "Shift adjusts just the tilt without changing the screen center")
    var tilted: Transform3D = screen.global_transform
    await turn_screen(screen, Vector2(600,0))
    var at := root.get_camera_3d().unproject_position(screen.global_position)
    check(desk.ray_at(at).get("case",false),"The rear of a real app remains selectable")
    await shot("browser-back")
    # Compare the center strip of the actual rear face with the adjacent
    # enamel at the same local height, independent of sky and case color.
    var camera := root.get_camera_3d()
    var frame := root.get_texture().get_image()
    var short_side := minf(screen.aperture.x, screen.aperture.y)
    var mark := 0
    var base: Color
    for x in range(-16, 13):
        var pos: Vector3 = screen.to_global(Vector3(short_side * x * .01, 0., -.079))
        var color := frame.get_pixelv(Vector2i(camera.unproject_position(pos)))
        if x == -16: base = color
        if absf(color.r - base.r) + absf(color.g - base.g) + absf(color.b - base.b) > .08: mark += 1
    check(mark > 5, "The browser logo is visible on the rendered case")
    await turn_screen(screen, Vector2(600,0))
    check(screen.global_transform.is_equal_approx(tilted) and desk.mode == desk.Mode.WALK, "Two half turns come back to the starting pose")
    # Rebind an old position with excessive tilt and bank. Keep center, size
    # and heading, and put the original frame back for the layout checks.
    var saved: Dictionary = space.places._place(screen.id)
    check(saved.has("pose"), "Save the rotated screen in its app profile")
    if saved.has("pose"):
        var axes := Basis.from_euler(Vector3(1.1,turn.y,-.72)).scaled(screen.scale)
        var old: Array = saved.pose
        for i in 9: old[3+i] = axes[i/3][i%3]
        space.places.bind(screen.id)
        check(screen.global_transform.is_equal_approx(tilted), "Old coordinates reopen upright with the same heading and size")
    screen.global_transform = start
    space.places.save_screen(screen.id)

func check_round_trip(screen, camera: Camera3D) -> void:
    var transition = desk.panel_transition
    var duration: float = transition.seconds(db.settings.get("hud_animation"))
    var before: Transform3D = screen.global_transform
    var at := camera.unproject_position(screen.global_position)
    await hit(at)
    var view = desk.flat
    check(view.id == screen.id and feeds.active == screen.id, "A VR tap focuses the live app")
    if duration > 0.:
        check(transition.visible and view._caption.get_viewport() == transition._capture,
            "The title travels with the app into the flat view")
        await pause(duration * .4)
        await shot("panel-opening")
    await pause(duration + .05)
    check(not transition.visible and view._caption.get_viewport() == root, "The flat view restores its live title controls")
    await hit(Vector2(2., root.get_visible_rect().end.y - 2.))
    if duration > 0.:
        check(transition.returning() and not screen.visible and view._caption.get_viewport() == transition._capture,
            "Clicking outside animates the titled window back to the island")
        await pause(duration * .25)
        await shot("panel-returning")
    await pause(duration + .05)
    check(not transition.visible and screen.visible and screen.global_transform.is_equal_approx(before)
        and view._caption.get_viewport() == root, "The browser returns to its original VR pose")
    await hit(at)
    await keyboard(KEY_ESCAPE)
    await pause(duration + .05)
    check(not transition.visible and screen.visible and not desk.is_focused(), "Escape during opening returns to the island")

func run_desks() -> void:
    space.set_layout("floating")
    check(space.launch("firefox",space.computer), "Launch a private Firefox")
    var web := await ready_slot("firefox",space.sessions.app_owner("firefox",space.computer))
    if web < 0: return
    var screen = desk.screens[web]
    var ui = desk.controls.root
    var token: String = feeds.info(web).token
    var pixels: Vector2i = screen.pixels
    screen.global_position += Vector3(33.,0.,-31.)
    game.stage.orbit = 2.2
    game.stage.snap_view()
    await pause(.25)
    if not await window_action(web,"ShowInWorld"): return
    await pause(.4)
    var camera: Camera3D = game.stage.camera
    var center := camera.unproject_position(screen.global_position)
    check(camera.current and screen.visible and desk.ray_at(center).get("id",-1) == web,
        "VR brings the original client into view after turning")
    check(absf(center.x-root.get_visible_rect().get_center().x) < 4., "Screen lines up with the player")
    check_facing(screen,camera)
    check(not game.ui.info.visible or not desk.ray_at(game.ui.info.get_rect().get_center()),
        "Island interaction hints stay off the app")
    await shot("world-view")
    await check_round_trip(screen, camera)
    await check_rotation(screen)
    await keyboard(KEY_F8)
    if not await tap_named(ui,"ArrangeScreens"): return
    await pause(.2)
    check(desk.screens.values().filter(func(s):return s.visible).size()==1,"Only the running browser is visible")
    await shot("single")
    var before: Vector3 = screen.rotation
    await turn_screen(screen, Vector2(-92,-150),true,"arrange-tilt")
    check(is_equal_approx(screen.rotation.y,before.y) and is_zero_approx(screen.rotation.z)
        and screen.rotation.x < 0., "Arrange tilts a live screen without changing its heading")
    if not await tap_named(ui,"GatherHere"): return
    await pause(.35)
    var original_scale: float = screen.scale.x
    if not await tap_named(ui,"GrowScreen"): return
    check(screen.scale.x > original_scale, "Size button enlarges the selected panel")
    if not await tap_named(ui,"ShrinkScreen"): return
    check(is_equal_approx(screen.scale.x,original_scale), "Size buttons reverse exactly")
    await drag_corner(screen)
    var custom: Vector2 = screen.aperture
    var dragged: float = screen.scale.x
    await hit(desk.lens.unproject_position(screen.global_position),MOUSE_BUTTON_WHEEL_DOWN)
    var scale: Vector3 = screen.scale
    check(scale.x < dragged, "The wheel resizes a screen after dragging its corner")
    if not await tap_named(ui,"GatherHere"): return
    await pause(.2)
    check(scale.is_equal_approx(screen.scale) and screen.aperture == custom and screen.pixels == pixels,
        "Gather keeps the custom shape and the app buffer waits for Done")
    check_facing(screen,desk.lens)
    for side in ["Left","Above"]:
        if not await add_neighbour(side): return
        var draft = desk.screens[desk.layout.pending]
        var offset: Vector3 = screen.to_local(draft.global_position)
        if side == "Left":
            check(draft.global_basis.z.dot(screen.global_basis.x) > 0. and draft.global_basis.z.y < 0.,
                "Left panel turns right and tilts down")
        check((offset.x < -screen.aperture.x if side == "Left" else offset.y > screen.aperture.y)
            and draft.scale.is_equal_approx(scale) and draft.aperture.is_equal_approx(screen.aperture),
            "Matching frame " + side.to_lower())
        var point: Vector3 = draft.to_global(Vector3(draft.aperture.x * .32,0.,0.))
        await hit(desk.lens.unproject_position(point))
        await pause(.35)
        check(desk.mode == desk.Mode.PICK and desk.selected == draft.id, "Click anywhere on the new frame")
        await keyboard(KEY_ESCAPE)
        await pause(.4)
        check(desk.mode == desk.Mode.EDIT and desk.selected == web and not draft.visible
            and screen.scale.is_equal_approx(scale), "Esc removes the preview and keeps the browser")
    if not await add_neighbour("Right"): return
    await shot("preview")
    if not await tap_named(ui,"ChooseScreenApp"): return
    var next: int = desk.selected
    check(next != web and desk.mode == desk.Mode.PICK,"Choose the new screen’s client")
    await shot("chooser")
    if not await tap_named(ui,"LaunchCalculator"): return
    for _i in 120:
        if feeds.info(next).get("state") == "live" and feeds.texture(next): break
        await pause(.05)
    await pause(.4)
    var other = desk.screens[next]
    check(other.global_basis.z.dot(screen.global_basis.x) < 0. and other.global_basis.z.y < 0.,
        "Right panel turns left and tilts down after app assignment")
    check(desk.mode == desk.Mode.EDIT and feeds.info(next).get("kind") == "calculator" and other.visible
        and other.pixels.x > 0 and feeds.info(web).token == token, "Two independent live apps in Arrange")
    check(other.aperture.is_equal_approx(screen.aperture) and other.scale.is_equal_approx(scale)
        and screen.to_local(other.global_position).x > screen.aperture.x, "Matching frame placed to the right")
    await shot("pair")
    if not await tap_named(ui,"DoneLayout"): return
    var target: Vector2i = screen.frame_pixels()
    check(await wait_for_frame(screen) and screen.pixels != pixels and screen.content == custom,
        "Firefox reflows to the resized VR frame after Done")
    screen.set_frame(Vector2.ZERO)
    space.places.bind(web)
    check(screen.aperture == custom and screen.content == custom and screen.frame_pixels() == target,
        "The app's saved placement restores the custom size and pixel density")
    var saved: Transform3D = other.global_transform
    var original: Vector2 = other.aperture
    check(desk.mode == desk.Mode.WALK and desk.screens[web].visible and other.visible, "Done returns to the island")
    var other_token: String = feeds.info(next).token
    desk.remove_screen(next)
    check(space.attach(other_token), "Reattach the same running app")
    await pause(.55)
    var restored = desk.screens[desk.selected]
    check(restored.global_transform.is_equal_approx(saved) and restored.aperture.is_equal_approx(original),
        "The matching size and position follow the app through reattachment")
    desk.focus_screen(web)
    await pause(.25)
    await keyboard(KEY_F8)
    if not await tap_named(ui,"ArrangeScreens"): return
    await pause(.25)
    if not await add_neighbour("Left"): return
    if not await tap_named(ui,"ChooseScreenApp"): return
    var row: Button
    for child in desk.controls.list.get_children():
        if child.get_meta("window_token","") == other_token: row = child
    if not row:
        check(false,"The running Calculator is in the chooser")
        return
    await click(row)
    await pause(.45)
    check(desk.mode == desk.Mode.EDIT and desk.selected == restored.id
        and screen.to_local(restored.global_position).x < -screen.aperture.x
        and feeds.info(restored.id).token == other_token and space.ids(space.computer).size() == 2,
        "Choose an open app to move its existing session into the matching frame")
    if not await tap_named(ui,"DoneLayout"): return
    game.stage.orbit = -1.8
    game.stage.snap_view()
    desk.focus_screen(web)
    await pause(.25)
    check(game.stage.player.visor_equipped,"Headset is on for a second recall")
    if not await window_action(web,"ShowInWorld"): return
    await pause(.4)
    center = camera.unproject_position(screen.global_position)
    check_facing(screen,camera)
    check(screen.scale.is_equal_approx(scale) and absf(center.x-root.get_visible_rect().get_center().x) < 4.
        and desk.ray_at(center).get("id",-1) == web, "3D recalls the edited size after a second turn")
    # Leave the camera pointing south as the character turns east.
    game.stage.orbit = .0
    game.stage.snap_view()
    db.heading = PI*.5
    await pause(.25)
    await keyboard(KEY_F8)
    if not await tap_named(ui,"ArrangeScreens"): return
    if not await tap_named(ui,"GatherHere"): return
    await pause(.2)
    check_facing(screen,desk.lens)
    if not await add_neighbour("Right"): return
    if not await tap_named(ui,"ChooseScreenApp"): return
    var third: int = desk.selected
    if not await tap_named(ui,"LaunchEditor"): return
    for _i in 140:
        if feeds.info(third).get("state") == "live" and feeds.texture(third): break
        await pause(.05)
    await pause(.4)
    var right = desk.screens[third]
    check(right.visible and feeds.info(third).get("kind") == "editor" and right.scale.is_equal_approx(scale),
        "The editor opens in a matching third frame")
    await hit(desk.lens.unproject_position(screen.global_position))
    if not await tap_named(ui,"GatherHere"): return
    await pause(.22)
    check(restored.global_basis.z.dot(screen.global_basis.x) > 0. and right.global_basis.z.dot(screen.global_basis.x) < 0.
        and restored.global_basis.z.y < 0. and right.global_basis.z.y < 0., "Both sides of the arc angle inward and down")
    check(not ui.find_child("AddLeft",true,false).visible and not ui.find_child("AddRight",true,false).visible,
        "Occupied neighbors have no duplicate add control")
    await shot("curved")
    if not await tap_named(ui,"DoneLayout"): return
    check_facing(screen,camera)
    for panel in [restored,screen,right]:
        var at := camera.unproject_position(panel.global_position)
        check(root.get_visible_rect().has_point(at) and desk.ray_at(at).get("id",-1)==panel.id,
            "A screen stays visible and interactive after Done")
    await shot("gathered")
    # Select each member of the arc in turn. A layout choice explicitly
    # returns to the full desk, with the original number of panes.
    var panels := [right,restored,screen]
    var layouts := ["TileWindows","DwindleWindows","FloatWindows"]
    for i in panels.size():
        var panel = panels[i]
        var id: int = panel.id
        var previous: Vector2 = space.views[id].bounds.size if space.views.has(id) else Vector2.ZERO
        await hit(camera.unproject_position(panel.global_position))
        await pause(.32)
        var visible: Array = space.stack.get_children().filter(func(view): return view.visible)
        check(visible.size() == 1 and visible[0].id == id and feeds.active == id
            and visible[0].bounds.get_center().distance_to(space.room().get_center()) <= 1.,
            "Only the selected panel opens in the center in " + space.layout_name)
        if space.tiled:
            check(desk.flat.bounds.size == previous, "Keep the selected pane size in " + space.layout_name)
        if not await choose_layout(layouts[i]): return
        await pause(.35)
        check(panels.all(func(p): return space.views[p.id].visible), "Choosing a layout restores all three apps")
        await keyboard(KEY_ESCAPE)
        await pause(.2)
    await check_walking_resize(screen)
