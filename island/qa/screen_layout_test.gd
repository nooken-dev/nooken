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

func run_desks() -> void:
    space.set_layout("floating")
    check(space.launch("firefox",space.computer), "Launch a private Firefox")
    var web := await ready_slot("firefox",space.computer)
    if web < 0: return
    var screen = desk.screens[web]
    var ui = desk.controls.root
    var token: String = feeds.info(web).token
    var pixels: Vector2i = screen.pixels
    screen.global_position += Vector3(33.,0.,-31.)
    game.stage.orbit = 2.2
    game.stage.snap_view()
    await pause(.25)
    await click(space.views[web]._world)
    await pause(.4)
    var camera: Camera3D = game.stage.camera
    var center := camera.unproject_position(screen.global_position)
    check(camera.current and screen.visible and desk.ray_at(center).get("id",-1) == web,
        "VR brings the original client into view after turning")
    check(absf(center.x-root.get_visible_rect().get_center().x) < 4., "Screen lines up with the player")
    check(not game.ui.info.visible or not desk.ray_at(game.ui.info.get_rect().get_center()),
        "Island interaction hints stay off the app")
    await shot("world-view")
    await keyboard(KEY_F8)
    if not await tap_named(ui,"ArrangeScreens"): return
    await pause(.2)
    check(desk.screens.values().filter(func(s):return s.visible).size()==1,"Only the running browser is visible")
    await shot("single")
    await hit(desk.lens.unproject_position(screen.global_position),MOUSE_BUTTON_WHEEL_DOWN)
    var scale: Vector3 = screen.scale
    if not await tap_named(ui,"GatherHere"): return
    await pause(.2)
    check(scale.is_equal_approx(screen.scale) and screen.pixels == pixels, "Gather keeps the frame and client dimensions")
    for side in ["Left","Above"]:
        if not await add_neighbour(side): return
        var draft = desk.screens[desk.layout.pending]
        var offset: Vector3 = screen.to_local(draft.global_position)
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
    check(desk.mode == desk.Mode.EDIT and feeds.info(next).get("kind") == "calculator" and other.visible
        and other.pixels.x > 0 and feeds.info(web).token == token, "Two independent live apps in Arrange")
    check(other.aperture.is_equal_approx(screen.aperture) and other.scale.is_equal_approx(scale)
        and screen.to_local(other.global_position).x > screen.aperture.x, "Matching frame placed to the right")
    await shot("pair")
    if not await tap_named(ui,"DoneLayout"): return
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
    check(space.views[web]._world.text == "3D","Headset is on for a second recall")
    await click(space.views[web]._world)
    await pause(.4)
    center = camera.unproject_position(screen.global_position)
    check(screen.scale.is_equal_approx(scale) and center.distance_to(root.get_visible_rect().get_center()) < root.size.y * .06
        and desk.ray_at(center).get("id",-1) == web, "3D recalls the edited size after a second turn")
