extends "res://qa/ui_test.gd"
## Run against a private Sway instance with exactly two headless outputs.


func exercise() -> void:
    var expected := ["HEADLESS-1", "HEADLESS-2"]
    var outputs: Variant = _sway(["-t", "get_outputs"])
    if not outputs is Array or outputs.map(func(output): return output.name).any(func(id): return id not in expected) \
            or outputs.size() != expected.size() or OS.get_environment("PUFFIN_DISPLAYS_QA") != "1":
        check(false, "Display QA needs a private two-output headless Sway session")
        quit(1)
        return

    var profile := profile_root().path_join("displays-%d" % Time.get_ticks_usec())
    root.title = "Puffin Bay Display QA"
    await boot(profile)
    root.mode = Window.MODE_FULLSCREEN
    await create_timer(.5).timeout
    var first: Dictionary = await game.displays.read()
    if first.get("outputs", []).size() != 2:
        check(false, "Read both compositor outputs through the native job: " + str(first))
        await done()
        return
    check(first.game in expected, "The compositor identifies the fullscreen game window")
    var app_launch: Dictionary = await game.displays.open_apps(first.game)
    check(app_launch.get("error") == "Select another display to open native apps.",
        "Native apps open on a separate output from the fullscreen game")
    var left: Dictionary = first.outputs[0]
    var right: Dictionary = first.outputs[1]
    var before := _positions(first)
    var overlap := before.duplicate()
    overlap[right.name] = overlap[left.name]
    var rejected: Dictionary = await game.displays.arrange(before, overlap)
    check(rejected.get("error") == "Display positions overlap." and _positions(await game.displays.read()) == before,
        "Reject overlapping outputs without changing the compositor")
    var gap := before.duplicate()
    gap[right.name] = [left.rect.x + left.rect.width + 128, left.rect.y]
    rejected = await game.displays.arrange(before, gap)
    check(rejected.has("error"), "Reject an arrangement that strands the pointer")

    var arranged := {left.name: [0, 0], right.name: [-int(right.rect.width), 0]}
    var applied: Dictionary = await game.displays.arrange(before, arranged)
    check(_positions(applied) == arranged, "Apply a negative X coordinate to the second display: " + str(applied))
    rejected = await game.displays.arrange(before, before)
    check(rejected.has("error"), "Reject a stale arrangement after the compositor layout changes")
    var moved: Dictionary = await game.displays.move_to(right.name)
    await create_timer(.5).timeout
    check(moved.get("game") == right.name and root.mode == Window.MODE_FULLSCREEN and
        root.size == Vector2i(right.rect.width, right.rect.height), "Move the live fullscreen game to the second output: " + str(moved))
    _sway(["move container to output " + str(left.name)])
    await game.displays.restore()
    var restored: Dictionary = await game.displays.read()
    check(restored.get("game") == right.name and _positions(restored) == arranged, "Restore the saved game display and positions")

    if game.displays.has_companions():
        _sway(["output " + str(right.name) + " power off"])
        await create_timer(1.).timeout
        var powered: Dictionary = await game.displays.read()
        check(powered.get("game") == left.name and powered.get("outputs", []).size() == 1 and
            root.size == Vector2i(left.rect.width, left.rect.height), "Powering off the game display moves it to a visible workspace")
        _sway(["output " + str(right.name) + " power on"])
        await create_timer(.75).timeout
        powered = await game.displays.read()
        check(powered.get("game") == left.name and _positions(powered) == arranged, "Waking a display restores its position")
        await game.displays.move_to(right.name)

    _sway(["output " + str(right.name) + " disable"])
    await create_timer(.5).timeout
    var unplugged: Dictionary = await game.displays.read()
    check(unplugged.get("game") == left.name and unplugged.get("outputs", []).size() == 1,
        "Disconnecting the game display keeps the game on the remaining output: " + str(unplugged))
    if "--measure-displays" in OS.get_cmdline_user_args():
        game.world_rendering.stop()
        db.settings.quality = 0
        db.settings.frame_limit = 60
        game.stage.apply_graphics()
        game.configure_battery_saver()
        await _measure("one output")
    _sway(["output " + str(right.name) + " enable"])
    await create_timer(.5).timeout
    restored = await game.displays.read()
    check(_positions(restored) == arranged and restored.get("game") == left.name,
        "Reconnected display recovers its position without moving the active game")
    if game.displays.has_companions():
        await game.displays.set_background(right.name, "camera", "#123031")
        await create_timer(1.5).timeout
        var frame_path := OS.get_environment("PUFFIN_OUTPUTS_STATE").path_join("dock-%s.frame" % right.name)
        var frame := FileAccess.open(frame_path, FileAccess.READ)
        var dock: Variant = JSON.parse_string(frame.get_line()) if frame else null
        check(dock is Dictionary and dock.buttons.any(func(button: Dictionary) -> bool: return button.argument == "apps") and
            dock.buttons.any(func(button: Dictionary) -> bool: return button.command == "move-here"),
            "Puffin Bay paints a companion dock with launcher and window movement controls")
        if frame and dock is Dictionary:
            var width := int(dock.width)
            var height := int(dock.height)
            var pixels := frame.get_buffer(width * height * 4)
            var rim := pixels.size() == width * height * 4
            for x in width:
                if not rim: break
                rim = pixels[x * 4 + 3] == 0 and pixels[((height - 1) * width + x) * 4 + 3] == 0
            check(rim, "The dock frame leaves transparent space above and below its shadow")
        var camera = game.companions._cameras.get(right.name)
        var connected: Dictionary = restored.outputs.filter(func(output: Dictionary) -> bool: return output.name == right.name).front()
        check(is_instance_valid(camera) and not camera.is_embedded() and camera.world_3d == root.find_world_3d() and
            camera.output_rect == connected.rect, "Place the live camera on its own native output using the existing island")
        var windows: Variant = _sway(["-t", "get_tree"])
        var target: Array = windows.nodes.filter(func(output: Dictionary) -> bool: return output.name == right.name)
        check(str(target).contains("Puffin Bay camera · " + str(right.name)), "Sway places the camera window on the selected output")
        var started := Time.get_ticks_msec()
        var handed_off: Dictionary = await game.displays.move_to(right.name)
        check(handed_off.get("game") == right.name and Time.get_ticks_msec() - started >= 500,
            "Play on the companion output waits for the live camera glide")
        await game.displays.move_to(left.name)
        await create_timer(.75).timeout
        camera = game.companions._cameras.get(right.name)
        var solid: Dictionary = await game.displays.set_background(right.name, "solid", "#123031")
        await create_timer(.75).timeout
        check(solid.get("backgrounds", {}).get(right.name) == {"mode": "solid", "color": "#123031"} and
            not is_instance_valid(camera), "Solid mode persists the color and releases the live viewport")
    if "--measure-displays" in OS.get_cmdline_user_args(): await _measure("two outputs")
    await done()


func _positions(status: Dictionary) -> Dictionary:
    var positions := {}
    for output: Dictionary in status.get("outputs", []):
        positions[output.name] = [int(output.rect.x), int(output.rect.y)]
    return positions


func _sway(args: PackedStringArray) -> Variant:
    var reply := []
    if OS.execute("swaymsg", args, reply, false) != 0 or reply.is_empty(): return null
    return JSON.parse_string(reply[0])


func _measure(label: String) -> void:
    await create_timer(2.).timeout
    await RenderingServer.frame_post_draw
    var start := Time.get_ticks_usec()
    var previous := start
    var intervals: Array[int] = []
    while previous - start < 4000000:
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        intervals.append(now - previous)
        previous = now
    intervals.sort()
    print("Display pacing %s %s: %.1f FPS, %.1f ms p95" % [label, root.size,
        intervals.size() * 1000000. / (previous - start), intervals[floori((intervals.size() - 1) * .95)] * .001])
