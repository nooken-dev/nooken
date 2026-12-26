extends "res://qa/ui_test.gd"
## Drive the island's normal settings and frame loop with a queued power source.
const ORIGINAL_CAP := 144
const STOCK_CAP := 60
const CUSTOM_CAP := 75
# Test power policy independently of the idle polling cap that applies after two seconds.
const ACTIVE_RENDERING := "[world.rendering]\nroom_idle_fps = 0\noutdoor_idle_fps = 0\n"


class PowerProbe:
    var pending := Callable()
    var requests := 0
    var invalid := false

    func request(job: String, args: Dictionary, callback: Callable) -> int:
        invalid = invalid or pending.is_valid() or job != "controls" or args != {"action":"power_source"}
        pending = callback
        requests += 1
        return requests

    func waiting() -> bool:
        return pending.is_valid()

    func reply(source: String) -> void:
        var callback := pending
        pending = Callable()
        callback.call({"source":source})


func exercise() -> void:
    var profile := profile_root().path_join("battery-saver-%d" % Time.get_ticks_usec())
    var patch := profile.path_join("battery-test.toml")
    OS.set_environment("PUFFIN_GAME_CONFIG", patch)
    DirAccess.make_dir_recursive_absolute(profile)
    var initial := FileAccess.open(patch, FileAccess.WRITE)
    check(initial != null, "Set up a private active viewport before testing battery limits")
    if not initial:
        quit(1)
        return
    initial.store_string(ACTIVE_RENDERING)
    initial.close()
    await boot(profile)
    game.open("settings",{"category":"graphics"})
    check(not game.modules.options._switches.has("battery_saver"), "Settings hides Battery saver until a power source is supported")
    game.close_all()

    Engine.max_fps = ORIGINAL_CAP
    var physics := Engine.physics_ticks_per_second
    var vsync := DisplayServer.window_get_vsync_mode()
    var probe := PowerProbe.new()
    var saver = game.battery_saver
    saver.setup(probe.request)
    check(await _until(probe.waiting), "The running island polls the power source")
    if not probe.waiting():
        await done()
        return
    check(Engine.max_fps == ORIGINAL_CAP, "An unanswered power poll preserves the existing frame cap")
    var next_poll: int = saver._next_poll
    saver._next_poll = 0
    saver.poll()
    saver._next_poll = next_poll
    check(probe.requests == 1 and not probe.invalid, "A due poll waits for the outstanding power reply")
    probe.reply("battery")
    check(Engine.max_fps == STOCK_CAP and Engine.physics_ticks_per_second == physics
        and DisplayServer.window_get_vsync_mode() == vsync, "Battery power caps the island while keeping physics and VSync settings")

    if OS.get_name() == "Linux": _desktop_cases()
    var file := FileAccess.open(patch, FileAccess.WRITE)
    check(file != null, "Write a private frame cap override")
    if file:
        file.store_string(ACTIVE_RENDERING + "[display.window]\nbattery_frame_cap = %d\n" % CUSTOM_CAP)
        file.close()
        check(await _until(func(): return Engine.max_fps == CUSTOM_CAP), "Reload the frame cap while the island runs on battery")

    check(await _until(probe.waiting), "Periodic power polling continues after the battery cap is applied")
    if probe.waiting(): probe.reply("external")
    check(Engine.max_fps == ORIGINAL_CAP, "Plugging in restores the preexisting frame cap")

    Engine.max_fps = 0
    _reply_now(probe, "battery")
    check(Engine.max_fps == CUSTOM_CAP, "Battery saver also caps an unlimited game")
    _reply_now(probe, "unknown")
    check(Engine.max_fps == 0, "An unknown power source restores unlimited rendering")
    _reply_now(probe, "battery")
    var toggle := _switch()
    if not toggle:
        await done()
        return
    check(toggle.text == "On" and not toggle.disabled and Engine.max_fps == CUSTOM_CAP, "Battery saver defaults to On in Settings")
    toggle.pressed.emit()
    check(toggle.text == "Off" and not db.settings.get("battery_saver", true) and Engine.max_fps == 0,
        "Turning Battery saver off restores unlimited rendering immediately")

    await game.shutdown()
    game.queue_free()
    # The fixture also retains the database, which owns the native save lock.
    db = null
    await process_frame
    await process_frame
    await boot(profile)
    Engine.max_fps = 30
    probe = PowerProbe.new()
    game.battery_saver.setup(probe.request)
    toggle = _switch()
    if toggle:
        check(toggle.text == "Off" and not db.settings.get("battery_saver", true), "The same island remembers Battery saver is Off")
        game.battery_saver.poll()
        check(probe.requests == 0, "The disabled setting leaves power polling idle")
        toggle.pressed.emit()
        _reply_now(probe, "battery")
        check(toggle.text == "On" and db.settings.get("battery_saver", false) and Engine.max_fps == 30,
            "Turning Battery saver on never raises a stricter existing frame cap")
    await done()


func _desktop_cases() -> void:
    var desk = game.monitors
    var space = desk.workspace
    check(space != null, "The Linux desktop is available for Focus and fullscreen checks")
    if not space: return
    space.set_focus(true)
    check(game.work_focus.active and root.disable_3d and Engine.max_fps == ORIGINAL_CAP,
        "Work Focus restores the desktop frame cap when it pauses the island")
    space.set_focus(false)
    game.close_all()
    check(not root.disable_3d and Engine.max_fps == STOCK_CAP, "Leaving Work Focus restores the island battery cap")

    # A deterministic frame exercises the real desktop layout with no app process.
    desk.prepare_screens()
    var size := Vector2i(320, 240)
    var client := {"token":"qa-battery-window", "kind":"chrome", "state":"live", "computer":space.computer,
        "title":"QA window", "width":size.x, "height":size.y}
    var image := ImageTexture.create_from_image(Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8))
    game.feeds.clients[0] = client
    game.feeds.images[0] = image
    desk.screens[0].present(client, image)
    space.pages.bind(0, space.computer)
    space.open_view(0)
    check(space.showing and not root.disable_3d and Engine.max_fps == STOCK_CAP,
        "A window beside the island keeps the battery cap while 3D remains visible")
    space.toggle_fullscreen(0)
    var view = space.views[0]
    if view.in_transition():
        check(not root.disable_3d and Engine.max_fps == STOCK_CAP, "The island retains its cap while it is still visible")
        # Settle before the next poll replaces this synthetic client.
        view._finish_settle()
    check(space.fullscreen_id == 0 and root.disable_3d and Engine.max_fps == ORIGINAL_CAP,
        "A fullscreen app restores the desktop frame cap when it covers the island")
    space.toggle_fullscreen(0)
    check(not root.disable_3d and Engine.max_fps == STOCK_CAP, "Leaving app fullscreen restores the island battery cap")
    desk.leave()
    space.forget(0)
    game.feeds.clients.erase(0)
    game.feeds.images.erase(0)


func _reply_now(probe: PowerProbe, source: String) -> void:
    # The real interval is covered above. Advance the deadline for subsequent replies.
    game.battery_saver._next_poll = 0
    game.battery_saver.poll()
    check(probe.waiting() and not probe.invalid, "Request one power reading for the %s transition" % source)
    if probe.waiting(): probe.reply(source)


func _until(ready: Callable) -> bool:
    var deadline := Time.get_ticks_msec() + 4500
    while not ready.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    return ready.call()


func _switch() -> Button:
    game.open("settings",{"category":"graphics"})
    var toggle: Button = game.modules.options._switches.get("battery_saver")
    check(toggle != null, "Settings shows Battery saver on supported platforms")
    return toggle
