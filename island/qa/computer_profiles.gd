extends "res://qa/linux_workspace.gd"
## Real private Wayland clients. The --test-profiles launcher creates an empty
## island and disposable app data. No desktop input or agent prompts.
const FIRST := "studio/海"
const SECOND := "studio_海"
const FIXTURE := """<!doctype html><title>Opening local fixture</title>
<style>body{margin:0}input{width:100vw;height:96vh;border:none}</style>
<input autocomplete="off">
<script>
const field = document.querySelector("input");
const read = () => localStorage.getItem("computer") || "empty";
document.title = "Profile " + read();
field.onfocus = () => document.title = "Editing " + read();
field.oninput = () => {
    localStorage.setItem("computer", field.value);
    document.title = "Saved " + read();
};
</script>"""

func exercise():
    output = OS.get_environment("PUFFIN_WORKSPACE_QA").replace("\\", "/")
    var page := output.path_join("page.html")
    var profile := output.path_join("island")
    if not OS.is_debug_build() or not preload("res://desktop/platform.gd").wayland() \
            or not output.is_absolute_path() or not output.get_file().begins_with("workspace.") \
            or DirAccess.dir_exists_absolute(profile) or not FileAccess.file_exists(output.path_join("firefox/user.js")) \
            or not FileAccess.file_exists(page) or not FileAccess.get_file_as_string(page).contains("Puffin ready"):
        printerr("Use linux/run.sh --test-profiles with a fresh workspace.")
        quit(2)
        return
    var fixture := FileAccess.open(page, FileAccess.WRITE)
    if not fixture:
        quit(2)
        return
    fixture.store_string(FIXTURE)
    fixture.close()
    await boot(profile)
    feeds = game.feeds
    await _browsers()
    await _close_all()
    if await _start(0, "t3", FIRST, 0, "T3 Code") and await _start(1, "t3", SECOND, 0, "T3 Code"):
        check(feeds.info(0).pid != feeds.info(1).pid and feeds.windows().size() == 2,
                "Two Linux T3 Code processes paint independently")
        _reuse(1, "t3", SECOND)
        await _t3_windows()
    await _close_all()
    await done()

func _t3_windows():
    # Wait beyond Electron's initial blank frame and let each private
    # environment finish starting before requesting a normal client quit.
    await pause(5.)
    for id in [0,1]:
        var focus: bool = feeds.focus(id)
        await pause(.25)
        var frames := int(feeds.info(id).frames)
        var event := InputEventKey.new()
        for stroke in [[KEY_CTRL,true],[KEY_COMMA,true],[KEY_COMMA,false],[KEY_CTRL,false]]:
            event.keycode = stroke[0]
            event.pressed = stroke[1]
            event.ctrl_pressed = event.pressed or event.keycode == KEY_COMMA
            focus = focus and feeds.key(id,event)
            await process_frame
        await pause(.85)
        check(focus and feeds.active == id and int(feeds.info(id).frames) > frames, "Private T3 settings shortcut repaints screen "+str(id+1))
        if feeds.texture(id):
            feeds.texture(id).get_image().save_png(output.path_join("t3-check-"+str(id)+".png"))

func _start(slot: int, kind: String, computer: String, instance: int, title: String) -> bool:
    var launched: Dictionary = feeds.launch(kind, computer, instance)
    var label := "%s on screen %d" % [kind, slot + 1]
    if not launched.get("started", false) or not launched.get("token", ""):
        check(false, "Start a new client for " + label)
        return false
    var info: Dictionary = feeds.bind_window(slot, launched.token)
    if info.get("computer") != computer or info.get("instance") != instance:
        check(false, "Bind the requested profile for " + label)
        return false
    var ready := await title_has(slot, title, 25.)
    if ready:
        var deadline := Time.get_ticks_msec() + 3000
        while not feeds.texture(slot) and Time.get_ticks_msec() < deadline:
            await pause(.05)
    var live: bool = ready and feeds.texture(slot) != null and feeds.info(slot).state == "live"
    check(live, "Real " + label + " renders " + title)
    return live

func _reuse(slot: int, kind: String, computer: String):
    var again: Dictionary = feeds.launch(kind, computer, 0)
    check(again.get("started") == false and again.get("token") == feeds.info(slot).token,
            "Resume the same " + kind + " profile without duplicating it")

func _type(slot: int, key: Key, expected: String) -> bool:
    if not feeds.focus(slot): return false
    var info: Dictionary = feeds.info(slot)
    var center := Vector2i(int(info.width) / 2, int(info.height) / 2)
    for down in [true, false]:
        var click_event := InputEventMouseButton.new()
        click_event.button_index = MOUSE_BUTTON_LEFT
        click_event.pressed = down
        if not feeds.pointer(slot, click_event, center): return false
    if not await title_has(slot, "Editing empty", 3.): return false
    for down in [true, false]:
        var event := InputEventKey.new()
        event.pressed = down
        event.keycode = key
        if not feeds.key(slot, event): return false
    return await title_has(slot, "Saved " + expected, 3.)

func _browsers():
    # All Firefox instances open exactly the same local URL. Reopen the first
    # profile after a clean shutdown to distinguish persistence from tab state.
    if not await _start(0, "firefox", FIRST, 0, "Profile empty"): return
    check(await _type(0, KEY_A, "a"), "First computer writes local storage")
    _reuse(0, "firefox", FIRST)
    if not await _start(1, "firefox", SECOND, 0, "Profile empty"): return
    check(await _type(1, KEY_B, "b"), "Second computer writes its own local storage")
    check(feeds.active == 1 and feeds.info(1).pid != feeds.info(0).pid and await title_has(0, "Saved a", 1.),
            "Switching focus preserves the first browser and its input")
    if not await _start(2, "firefox", FIRST, 1, "Profile empty"): return
    check(feeds.windows().size() == 3, "An additional instance coexists on the same computer")
    var token: String = feeds.info(0).token
    feeds.release(0)
    await pause(.3)
    var rebound: Dictionary = feeds.bind_window(0, token)
    await pause(.5)
    check(rebound.get("computer") == FIRST and feeds.texture(0) and await title_has(0, "Saved a", 1.),
            "Rebinding the detached browser preserves its live document")
    await _close_all()
    if not await _start(0, "firefox", FIRST, 0, "Profile a"): return
    await _start(1, "firefox", SECOND, 0, "Profile b")

func _close_all():
    var slots: Array = feeds.clients.keys()
    for id in slots: feeds.close_app(id)
    var deadline := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < deadline and feeds.windows():
        await pause(.1)
    check(feeds.windows().is_empty(), "Private clients quit before the next profile check")
    for id in slots: feeds.release(id)
    await pause(.5)
