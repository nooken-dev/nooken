extends "res://qa/managed_windows.gd"
## Exercise the bundled headset with a real client on the private compositor.
const VISOR := "nooken.visor"


func _pointer(point: Vector2, pressed: bool) -> void:
    var event := InputEventMouseButton.new()
    event.position = point
    event.global_position = point
    event.button_index = MOUSE_BUTTON_LEFT
    event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
    event.pressed = pressed
    root.push_input(event, true)


func _open_and_click(slot: int, screen) -> void:
    var uv := Vector2(.7, .4)
    var offset: Vector2 = (uv - Vector2(.5, .5)) * screen.content
    var point := root.get_camera_3d().unproject_position(screen.panel.to_global(Vector3(offset.x, -offset.y, 0.)))
    var started := Time.get_ticks_usec()
    desk.open_panel(slot)
    var opening := Time.get_ticks_usec() - started
    var transition = desk.panel_transition
    check(transition.visible and feeds.active == slot, "The headset panel starts moving with the browser focused")
    var region: Rect2i = desk.flat.source
    var expected := region.position + Vector2i((Vector2(region.size) * uv).floor())
    var pressed_at := Time.get_ticks_usec()
    _pointer(point, true)
    var dispatch := Time.get_ticks_usec() - pressed_at
    var delivered: bool = (desk._held & MOUSE_BUTTON_MASK_LEFT) != 0
    check(delivered and desk._last_pixel.distance_to(expected) <= 1.,
        "The moving browser accepts a click at the projected client pixel")
    var held_at: float = transition._flatness
    await process_frame
    check(transition.visible and transition._flatness == held_at,
        "The moving browser holds its click target until the pointer is released")
    _pointer(point, false)
    check(not desk._held, "The projected click also releases the native button")
    var focused := await title_has(slot, "Nooked focused", 1.)
    check(focused, "Firefox acknowledges the click from the opening headset panel")
    print("VISOR_INPUT ", JSON.stringify({
        "delivered_during_open": delivered,
        "open_ms": opening * .001,
        "pointer_dispatch_ms": dispatch * .001 if delivered else null,
        "browser_acknowledged": focused
    }))


func run_desks() -> void:
    game.open("computer", {"id": "shore"})
    var browser: Button = game.ui.overlay.find_child("DeskBrowser", true, false)
    check(browser != null, "The desk offers its browser")
    if not browser: return
    if not await tap_named(game.ui, "DeskBrowser"): return
    var slot := await ready_slot("firefox", computer_profile("shore"))
    if slot < 0: return
    var token: String = feeds.info(slot).token
    var owner: String = space.computer
    var window = space.views[slot]
    var screen = desk.screens[slot]
    check(not desk.wearing_visor() and (window._header == 0. or window._world.visible),
        "When enabled, a flat browser's title bar offers the headset")
    if not await window_action(slot,"ShowInWorld"): return
    await pause(.3)
    var pose: Transform3D = screen.global_transform
    var point := root.get_camera_3d().unproject_position(pose.origin)
    check(desk.wearing_visor() and screen.visible and desk.ray_at(point).get("id", -1) == slot,
        "The headset displays and picks the real browser screen")
    await _open_and_click(slot, screen)
    await pause(.25)
    check(game.plugins.set_enabled(VISOR, false).is_empty(), "Disable the headset with the flat browser open")
    check(space.showing and feeds.active == slot and feeds.info(slot).token == token and not window._world.visible,
        "The flat browser keeps its live session and focus")
    await hit(space.dock._tasks[slot].get_global_rect().get_center(),MOUSE_BUTTON_RIGHT,true)
    check(space.dock.menu and not space.dock.menu.find_child("ShowInWorld",true,false),
        "The disabled headset is absent from the dock's window menu")
    await keyboard(KEY_ESCAPE)
    await leave_hosted_app()
    await keyboard(KEY_V)
    check(not desk.wearing_visor() and not screen.visible and not desk.show_in_world(slot) and desk.ray_at(point).is_empty(),
        "A disabled headset hides 3D input and rejects attempts to show a screen")
    space.pick(owner)
    check(desk.mode == desk.Mode.PICK and not desk.controls._arrange.visible and desk.controls.switcher.visible,
        "The picker keeps its flat action while the headset is disabled")
    desk.cancel_picker()
    check(game.plugins.set_enabled(VISOR, true).is_empty() and desk.wearing_visor(), "Re-enable the headset with its saved wear choice")
    check(screen.visible and feeds.info(slot).token == token and screen.global_transform.is_equal_approx(pose),
        "The same browser returns at its saved 3D placement")
    desk.edit()
    await pause(.12)
    check(desk.mode == desk.Mode.EDIT and desk.lens.current, "Enter the 3D screen arrangement")
    check(game.plugins.set_enabled(VISOR, false).is_empty() and not desk.is_focused() and game.stage.camera.current
        and not desk.wearing_visor(), "Disabling during arrangement releases the layout camera and restores island input")
    check(feeds.info(slot).token == token and feeds.texture(slot) != null, "Disabling leaves the app running")
