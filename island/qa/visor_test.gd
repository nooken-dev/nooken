extends "res://qa/managed_windows.gd"
## Exercise the bundled headset with a real client on the private compositor.
const VISOR := "puffin.visor"


func run_desks() -> void:
    game.open("computer", {"id": "shore"})
    var browser: Button = game.ui.overlay.find_child("DeskBrowser", true, false)
    check(browser != null, "The desk offers its browser")
    if not browser: return
    browser.pressed.emit()
    var slot := await ready_slot("firefox", "shore")
    if slot < 0: return
    var token: String = feeds.info(slot).token
    var owner: String = space.computer
    var window = space.views[slot]
    var screen = desk.screens[slot]
    check(window._world.visible and not desk.wearing_visor(), "A flat browser offers the enabled headset")
    check(desk.show_in_world(slot), "Move the live browser onto the island")
    await pause(.3)
    var pose: Transform3D = screen.global_transform
    var point := root.get_camera_3d().unproject_position(pose.origin)
    check(desk.wearing_visor() and screen.visible and desk.ray_at(point).get("id", -1) == slot,
        "The headset displays and picks the real browser screen")
    desk.focus_screen(slot)
    await pause(.25)
    check(game.plugins.set_enabled(VISOR, false).is_empty(), "Disable the headset with the flat browser open")
    check(space.showing and feeds.active == slot and feeds.info(slot).token == token and not window._world.visible,
        "The flat browser keeps its live session and focus")
    await keyboard(KEY_ESCAPE)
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
