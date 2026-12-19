extends "res://qa/ui_test.gd"
## Real client integration, separate island and GTK profile, no desktop input.
var desk
var feeds
var output: String
var samples: Array = []
var comparison: Dictionary = {}

func compare_windows(image: Image):
    var path := OS.get_environment("PUFFIN_WINDOWS_REFERENCE")
    if image.get_size() != Vector2i(1600, 960) or not FileAccess.file_exists(path):
        return
    var reference := Image.load_from_file(path)
    if not reference or reference.get_size() != image.get_size():
        check(false, "Windows reference loads at the same resolution")
        return
    # Both scenes share these world materials. Keep the roof, blossoms,
    # canopy, rock, TV, desk, ground and player's jacket in the comparison.
    # Avoid the dock, visor, app content and the path of the roaming puffin.
    var error := Vector3.ZERO
    var count := 0
    for area in [Rect2i(190,694,445,114), Rect2i(150,98,435,53), Rect2i(1040,104,165,45),
                 Rect2i(705,683,335,130), Rect2i(1511,132,75,257), Rect2i(1140,795,155,108),
                 Rect2i(178,543,124,119), Rect2i(305,532,119,132), Rect2i(776,572,56,71),
                 Rect2i(924,439,118,85)]:
        for y in range(area.position.y, area.end.y):
            for x in range(area.position.x, area.end.x):
                var diff := reference.get_pixel(x,y) - image.get_pixel(x,y)
                error += Vector3(diff.r, diff.g, diff.b).abs() * 255.
        count += area.get_area()
    var mean := error / count
    comparison = {"pixels":count, "mean_absolute_rgb_8bit":[mean.x,mean.y,mean.z]}
    print("WINDOWS ", comparison)
    check(mean[mean.max_axis_index()] < 9., "Scene colors close to Windows High")

func pause(seconds: float):
    await create_timer(seconds).timeout

func shot(label: String):
    await RenderingServer.frame_post_draw
    var path := output.path_join(label + ".png")
    var image := root.get_texture().get_image()
    check(image.save_png(path) == OK, "Render " + label)
    if label == "calculator":
        var at := Vector2i(title_point(desk.flat) * desk.flat.density)
        var tone := image.get_pixelv(at)
        var ink: Color = desk.flat._ink
        check(absf(tone.r-ink.r)+absf(tone.g-ink.g)+absf(tone.b-ink.b) < .08
            and desk.flat._caption.visible,"The calculator title bar is painted")
    if label == "world" and OS.get_environment("PUFFIN_DOZEN") == "1":
        # In the fixed QA scene this patch is bare grass. Incorrect AO layer
        # selection darkens every other column on every other row.
        var means := [0., 0., 0., 0.]
        var origin := Vector2i(Vector2(image.get_size()) * Vector2(.65, .73))
        for y in 40:
            for x in 60:
                means[x%2 + 2*(y%2)] += image.get_pixelv(origin + Vector2i(x, y)).g / 600.
        var spread: float = (means.max() - means.min()) * 255.
        print("AO parity spread ", spread)
        check(spread < 5., "Smooth ambient occlusion across adjacent pixels")
        compare_windows(image)
        comparison["ao_parity_spread"] = spread

func open_app(slot: int, kind: String) -> bool:
    desk.pick_window(slot)
    await pause(.35)
    var tile: Button = desk.controls.root.find_child("Launch" + kind.capitalize(), true, false)
    if not tile: return false
    await click(tile)
    var deadline := Time.get_ticks_msec() + 20000
    while Time.get_ticks_msec() < deadline:
        var info: Dictionary = feeds.info(slot)
        # GTK can open Fishbowl as a second top-level over its demo chooser.
        if kind == "animation" and feeds.active >= 0 and info.has("token") and feeds.info(feeds.active).get("opener") == info.token:
            slot = feeds.active
            info = feeds.info(slot)
        if desk.flat.id == slot and info.get("state") == "live" and feeds.active == slot and feeds.texture(slot):
            print("WAYLAND ", kind, " ", info.exe, " ", info.width, "x", info.height, " ", info.path)
            await pause(.45)
            return true
        if info.get("state") in ["error", "closed"]: break
        await pause(.04)
    printerr("Cannot launch ", kind, " ", desk.controls._message, " ", feeds.info(slot).get("state"), " ", feeds.info(slot).get("error",""))
    return false

func measure(label: String):
    await pause(.6)
    feeds.refresh()
    feeds.stats.begin_measurement(feeds.clients)
    var until := Time.get_ticks_msec() + 5000
    while Time.get_ticks_msec() < until:
        await process_frame
    feeds.refresh()
    var results: Dictionary = feeds.stats.finish_measurement(feeds.clients)
    results.case_name = label
    results.vsync = DisplayServer.window_get_vsync_mode()
    samples.append(results)
    print("MEASURE ",label," fps=",results.game_fps," p95=",results.frame_ms.p95," processing=",results.processing_ms.mean," app updates=",results.presented)
    var report := FileAccess.open(output.path_join("metrics.json"), FileAccess.WRITE)
    report.store_string(JSON.stringify({
        "driver": DisplayServer.get_name(), "renderer": RenderingServer.get_video_adapter_name(),
        "method": RenderingServer.get_current_rendering_method(), "quality": game.stage.light.quality,
        "comparison": comparison, "msaa": root.msaa_3d,
        "size": [root.size.x, root.size.y], "samples": samples
    }, "  "))
    report.close()

func move_pointer(at: Vector2) -> void:
    var event := InputEventMouseMotion.new()
    event.position = at
    event.global_position = at
    root.push_input(event,true)
    await process_frame

func title_point(view) -> Vector2:
    return Vector2(view.bounds.get_center().x,view.bounds.position.y + view._border + view._header * .5) / view.density

func window_action(id: int, action: String) -> bool:
    var dock = desk.workspace.dock
    var until := Time.get_ticks_msec() + 1800
    while (not is_instance_valid(dock.bar) or dock.bar.phase > 0.) and Time.get_ticks_msec() < until:
        await process_frame
    if not is_instance_valid(dock.bar):
        check(false, "Dock is visible")
        return false
    var task: Control = dock.bar.find_child("Window%d" % id, true, false)
    if not is_instance_valid(task):
        check(false, "Dock contains window %d" % id)
        return false
    await hit(task.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT, true)
    await pause(.12)
    var item: Control = dock.menu.find_child(action,true,false) if is_instance_valid(dock.menu) else null
    var offered := item != null and item.is_visible_in_tree() and item.size.x > 0.
    check(offered, "Dock menu offers " + action)
    if not offered: return false
    await click(item)
    var invoked := not is_instance_valid(dock.menu)
    check(invoked, "Dock menu invokes " + action)
    return invoked

func drag(at: Vector2, to: Vector2, with_super := false, button := MOUSE_BUTTON_LEFT, with_ctrl_alt := false):
    for down in [true, false]:
        var press := InputEventMouseButton.new()
        press.pressed = down
        press.button_index = button
        press.meta_pressed = with_super and down
        press.ctrl_pressed = with_ctrl_alt and down
        press.alt_pressed = with_ctrl_alt and down
        press.position = at if down else to
        press.global_position = press.position
        root.push_input(press, true)
        await process_frame
        if down:
            var move := InputEventMouseMotion.new()
            move.position = to
            move.global_position = to
            move.button_mask = 1 << (button - 1)
            move.meta_pressed = with_super
            move.ctrl_pressed = with_ctrl_alt
            move.alt_pressed = with_ctrl_alt
            root.push_input(move, true)
            await process_frame

func exercise():
    output = OS.get_environment("PUFFIN_WAYLAND_QA")
    if not output.is_absolute_path() or not preload("res://desktop/platform.gd").wayland() or not OS.is_debug_build():
        quit(2)
        return
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    desk.prepare_screens()
    # This scenario exercises manual placement. The shortcuts suite covers
    # Dwindle as the initial layout and tests the same clients in its panes.
    desk.workspace.set_layout("floating")
    if preload("res://desktop/platform.gd").hosted():
        check(DisplayServer.get_name()=="Windows" and feeds.nested, "Host renderer and private Linux app displays")
    else:
        check(DisplayServer.get_name().to_lower() == "wayland", "Native Wayland game display")
    check(feeds.windows().is_empty(), "No parent desktop apps in private displays")
    print("TEST DISPLAY ", DisplayServer.get_name(), " ", root.size, " ", RenderingServer.get_video_adapter_name())
    var ok := await open_app(0, "calculator")
    check(ok, "Launch galculator via picker")
    if not ok:
        await done()
        return
    var flat = desk.flat
    var origin: Vector2 = flat.bounds.position
    var at := title_point(flat)
    await drag(at, at - Vector2(86.,40.) / flat.density)
    check(flat.bounds.position != origin, "Move app by dragging the title bar")
    var saved: Vector2i = desk.screens[0].pixels
    var grip: Vector2 = (flat.bounds.end + Vector2(4.,4.)) / flat.density
    await drag(grip, grip + Vector2(80., 60.) / flat.density)
    await pause(.45)
    var px: Vector2i = desk.screens[0].pixels
    var saved_bounds:Rect2=flat.bounds
    print("RESIZE ",saved," to ",px)
    check(px != saved and Vector2(px) == flat.display_rect.size, "New client buffers after resize at 1 to 1")
    await shot("calculator")
    # Test the actual app result area, separate from the focused button.
    var readout := Rect2i(8, 34, px.x - 16, 47)
    var initial: PackedByteArray = feeds.texture(0).get_image().get_region(readout).get_data()
    await hit(desk.point_for(0, Vector2(50, 272))) # 7
    await pause(.3)
    check(feeds.texture(0).get_image().get_region(readout).get_data() != initial, "Pointer changes calculator readout")
    await hit(desk.point_for(0, Vector2(390, 114))) # AC
    await pause(.3)
    check(feeds.texture(0).get_image().get_region(readout).get_data() == initial, "Clear restores zero")
    var before := int(feeds.info(0).frames)
    for code in [KEY_KP_4, KEY_KP_2, KEY_KP_ADD, KEY_KP_8, KEY_KP_ENTER]:
        await keyboard(code)
        await pause(.12)
    await pause(.45)
    check(int(feeds.info(0).frames)>before, "Server received new calculator commits after keys")
    await shot("answer")
    if not await window_action(0,"ShowInWorld"):
        await done()
        return
    await pause(.25)
    check(game.stage.player.visor_equipped and not desk.is_focused() and desk.screens[0].visible, "VR wears the headset and reveals the calculator")
    var screen: Node3D = desk.screens[0]
    var loc: Vector3 = screen.global_position
    var center := root.get_camera_3d().unproject_position(loc)
    await drag(center, center + Vector2(55., 8.))
    check(screen.global_position.distance_to(loc) > .02, "Move monitor in world")
    var world_pose:Transform3D=screen.global_transform
    await hit(root.get_camera_3d().unproject_position(screen.global_position))
    check(flat.visible and feeds.active == 0, "World click reopens flat view")
    await keyboard(KEY_ESCAPE)
    feeds.toggle_stats()
    feeds.stats.hide()
    await measure("one_static")
    ok = await open_app(1,"animation")
    check(ok, "Launch animated GTK fishbowl")
    if not ok:
        await done()
        return
    await keyboard(KEY_ESCAPE)
    var demo_count: int = feeds.windows().filter(func(item): return item.get("kind") == "animation").size()
    var editor: int = desk.workspace._free(2)
    ok = await open_app(editor,"editor")
    check(ok, "Launch Mousepad")
    if not ok:
        await done()
        return
    await hit(desk.point_for(editor, Vector2(128, 160)))
    for code in [KEY_P,KEY_U,KEY_F,KEY_F,KEY_I,KEY_N,KEY_SPACE,KEY_B,KEY_A,KEY_Y]:
        await keyboard(code)
    await pause(.6)
    check(str(feeds.info(editor).title).contains("*"), "Typing changes Mousepad's native document")
    await shot("editor")
    # Undo the test keystrokes while our disposable document still has
    # focus so the client can quit cleanly without a save dialog.
    var ctrl := InputEventKey.new()
    ctrl.keycode = KEY_CTRL
    ctrl.pressed = true
    root.push_input(ctrl,true)
    for i in 4:
        await keyboard(KEY_Z,true)
    ctrl.pressed = false
    root.push_input(ctrl,true)
    await pause(.4)
    check(not str(feeds.info(editor).title).contains("*"),"Undo reaches the Linux editor")
    await keyboard(KEY_ESCAPE)
    await pause(.3)
    await shot("world")
    await measure("three_mixed")
    check(samples.back().presented > 5, "Animation advances in the world")
    if OS.get_environment("PUFFIN_DOZEN") == "1":
        game.set_vsync(false)
        await measure("three_mailbox")
        check(samples.back().vsync == DisplayServer.VSYNC_MAILBOX, "Low latency presentation")
        game.set_vsync(true)
        await pause(.35)
    desk.focus_screen(0, false)
    await pause(.25)
    await hit(desk.point_for(0, Vector2(390,114)))
    await pause(.3)
    check(feeds.texture(0).get_image().get_region(readout).get_data() == initial, "3D ray clears real calculator")
    await keyboard(KEY_ESCAPE)
    var saved_token: String = feeds.info(0).token
    feeds.release(0)
    await pause(.3)
    check(feeds.windows().size() == 2 + demo_count, "Hidden Linux clients stay alive")
    desk.bind_window(0, saved_token)
    await pause(.5)
    check(feeds.texture(0) != null and flat.visible, "Static app rebind repaints")
    check(flat.bounds.is_equal_approx(saved_bounds) and screen.global_transform.is_equal_approx(world_pose),"Reattaching preserves the manually moved flat and headset surfaces")
    await keyboard(KEY_ESCAPE)
    feeds.close_app(0)
    await pause(.6)
    check(feeds.info(0).get("state") == "closed", "Native close detected")
    feeds.toggle_stats()
    if await open_app(0,"calculator"):
        await pause(.6)
        check(feeds.info(0).token!=saved_token and flat.bounds.is_equal_approx(saved_bounds) and screen.pixels==px,"A new calculator process restores its own floating size and position")
        check(screen.global_transform.is_equal_approx(world_pose),"A new process restores its saved 3D placement")
        await keyboard(KEY_ESCAPE)
        feeds.close_app(0)
        await pause(.7)
    else:check(false,"Reopen a closed app into its saved placement")
    check(await open_app(0, "terminal"), "Launch isolated Xfce Terminal")
    check(not screen.global_transform.is_equal_approx(world_pose),"Terminal does not inherit Calculator's old position on the same screen")
    await close_demo_apps()
    await done()

func close_demo_apps() -> void:
    # Closing Fishbowl can reveal another GTK demo toplevel after an
    # unpredictable delay. Only this disposable demo gets further requests.
    var closed_titles := {}
    feeds.refresh()
    # Dismiss the child before its owner so GTK can finish the demo.
    for id in feeds.clients.keys():
        var child: Dictionary = feeds.info(id)
        if child.get("kind") == "animation" and child.has("opener"):
            feeds.close_app(id)
            await pause(.35)
    feeds.refresh()
    for id in feeds.clients.keys():
        var info: Dictionary = feeds.info(id)
        if info.get("kind") == "animation":
            closed_titles[id] = [info.get("title", "")]
        feeds.close_app(id)
    var deadline := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < deadline and feeds.windows():
        await pause(.1)
        feeds.refresh()
        for id in closed_titles:
            var info: Dictionary = feeds.info(id)
            if info.get("kind") != "animation" or info.get("state") != "live": continue
            var title: String = info.get("title", "")
            if title.is_empty() or title in closed_titles[id]: continue
            closed_titles[id].append(title)
            feeds.close_app(id)
    check(feeds.windows().is_empty(), "All test apps quit before the private display closes")
