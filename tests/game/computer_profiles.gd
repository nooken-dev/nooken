extends "res://qa/managed_windows.gd"
## Real private Wayland clients. The --test-profiles launcher creates an empty
## island and disposable app data. No desktop input or agent prompts.
const FIRST := "studio/海"
const SECOND := "studio_海"
const LINK_SERVER := """from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import sys
class Page(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        login = self.path == "/seed"
        seen = "profile=shared" in self.headers.get("Cookie", "")
        title = "Saved session" if login else ("Kept session" if seen else "Empty session")
        if self.path == "/clear":
            title = "Cleared session"
        if self.path == "/island":
            title = "Island " + title
        self.send_response(200)
        if login:
            self.send_header("Set-Cookie", "profile=shared; Path=/; Max-Age=600")
        elif self.path == "/clear":
            self.send_header("Set-Cookie", "profile=; Path=/; Max-Age=0")
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(f"<!doctype html><title>{title}</title>".encode())
with HTTPServer(("127.0.0.1", 0), Page) as server:
    Path(sys.argv[1]).write_text(str(server.server_port))
    server.serve_forever()
"""
const FIXTURE := """<!doctype html><title>Opening local fixture</title>
<style>body{margin:0}input{width:100vw;height:96vh;border:none}</style>
<input autocomplete="off">
<script>
const field = document.querySelector("input");
const read = () => localStorage.getItem("computer") || "empty";
// Firefox may paint an inactive document before the seat hands it the
// keyboard. Acknowledge both initial layout and activation before the click.
function ready() {
    requestAnimationFrame(() => requestAnimationFrame(() => {
        if (field.value || document.activeElement === field) return;
        document.title = "Profile " + read() + (document.hasFocus() ? " active" : "");
    }));
}
window.addEventListener("focus", ready);
ready();
field.onfocus = () => {
    if (!field.value) document.title = "Editing " + read();
};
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
        printerr("Use scripts/launch/linux.sh --test-profiles with a fresh workspace.")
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
    desk = game.monitors
    if "--computer-only" in OS.get_cmdline_user_args():
        await _physical_computers(profile)
        await _close_all()
        await done()
        return
    await _browsers()
    await _close_all()
    if await _start(0, "t3", FIRST, 0, "T3 Code") and await _start(1, "t3", SECOND, 0, "T3 Code"):
        check(feeds.info(0).pid != feeds.info(1).pid and feeds.windows().size() == 2,
                "Two Linux T3 Code processes paint independently")
        _reuse(1, "t3", SECOND)
        await _t3_windows()
    await _close_all()
    await _physical_computers(profile)
    await _close_all()
    await done()

func _open_computer(id: String) -> void:
    if desk.is_focused(): desk.leave()
    game.open("computer",{"id":id})
    await pause(.3)

func _physical_computers(profile: String) -> void:
    space = desk.workspace
    await _open_computer("shore")
    var source := computer_profile("shore")
    var destination := computer_profile("cove")
    check(source and destination and source != destination and game.mode == "computer"
        and game.ui.overlay.find_child("ComputerDesktop",true,false) and not game.ui.overlay.find_child("MenuBook",true,false),
        "Each physical computer has a profile and opens a standalone window")
    if not source or not destination: return
    space.set_browser(source,"firefox")
    space.set_browser(destination,"firefox")
    game.redraw()
    if not await tap_named(game.ui,"OpenMonitors"): return
    check(game.mode == "app_library" and game.modules.app_library._owner == source,"All apps starts in the physical profile")
    await keyboard(KEY_ESCAPE)
    if not await tap_named(game.ui,"DeskBrowser"): return
    var original := await ready_slot("firefox",source)
    if original < 0: return
    check(await title_has(original,"Profile empty") and await _type(original,KEY_A,"a"),"Firefox saves data on the source computer")
    var token: String = feeds.info(original).token
    await _open_computer("cove")
    if not await tap_named(game.ui,"DeskBrowser"): return
    var other := await ready_slot("firefox",destination)
    if other < 0: return
    check(await title_has(other,"Profile empty") and await _type(other,KEY_B,"b"),"The other computer starts with independent browser data")
    await _open_computer("shore")
    _check_resume("1 open window")
    if not await tap_named(game.ui,"ResumeComputerWindows"): return
    check(feeds.info(desk.selected).get("token") == token and await title_has(original," a"),"Returning to the first computer resumes its exact live window")
    space.set_layout("floating")
    space.pages.place(original,3,source)
    space.sessions.name_app(feeds.info(original),"Tide tabs")

    var port := output.path_join("computer-copy.port")
    var server := OS.create_process("/usr/bin/python3",["-I","-c",LINK_SERVER,port])
    for attempt in 40:
        if FileAccess.file_exists(port): break
        await pause(.05)
    var number := FileAccess.get_file_as_string(port).strip_edges()
    if number.is_valid_int(): await _copy_and_reload(profile,source,destination,"http://127.0.0.1:"+number,original,other)
    else: check(false,"Start the local profile copy fixture")
    if server > 0: OS.kill(server)

func _copy_and_reload(profile: String, source: String, destination: String, url: String, original: int, other: int) -> void:
    game.open("browser",{"owner":source,"url":url+"/seed"})
    check(await title_has(original,"Saved session"),"Source browser keeps its signed-in tab")
    game.open("browser",{"owner":source,"url":url+"/read"})
    check(await title_has(original,"Kept session"),"The signed-in tab is the active page before saving")
    game.open("browser",{"owner":destination,"url":url+"/read"})
    check(await title_has(other,"Empty session"),"Browser cookies are scoped to the physical computer")
    await _open_computer("cove")
    if not await tap_named(game.ui,"SaveComputerWindows"): return
    await _wait_parked(destination)
    await _open_computer("shore")
    if not await tap_named(game.ui,"SaveComputerWindows"): return
    await _wait_parked(source)
    check(space.sessions.saved_windows(source).size() == 1,"Save and close retains the source's window list")
    if not await tap_named(game.ui,"CopyComputerProfile"): return
    var selector := game.ui.overlay.find_child("ComputerProfileDestination",true,false) as OptionButton
    var confirm := game.ui.overlay.find_child("ConfirmComputerProfileCopy",true,false) as Button
    check(selector and confirm and confirm.disabled,"Profile copy requires a destination")
    if not selector or not confirm: return
    var choice := 0
    for index in range(1,selector.item_count):
        if selector.get_item_text(index).begins_with(space.title(destination)): choice = index
    check(choice > 0,"The second computer is available as a copy destination")
    if not choice: return
    selector.grab_focus()
    await keyboard(KEY_SPACE)
    for index in choice: await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    check(selector.selected == choice and not confirm.disabled,"The destination can be chosen from the keyboard")
    if confirm.disabled or not await tap_named(game.ui,"ConfirmComputerProfileCopy"): return
    for attempt in 100:
        if computer_profile("cove") != destination: break
        await pause(.1)
    var copied := computer_profile("cove")
    check(copied != destination and copied != source and computer_profile("shore") == source
        and space.layout_for(copied) == "floating","Copy replaces only the destination's active profile and layout")
    if copied == destination: return

    await _reload_island(profile)
    check(computer_profile("shore") == source and computer_profile("cove") == copied and space.all_windows().is_empty(),
        "Computer identities and copy survive game restart")
    await _open_computer("cove")
    _check_resume("1 saved window")
    if not await tap_named(game.ui,"ResumeComputerWindows"): return
    var restored := await ready_slot("firefox",copied)
    if restored < 0: return
    check(await title_has(restored,"Kept session"),"Resume restores the copied browser tab and cookie")
    check(space.pages.number(restored) == 3,"Resume restores the copied workspace assignment")
    check(space.sessions.nickname(feeds.info(restored)) == "Tide tabs","Resume restores the copied window name")
    game.open("browser",{"owner":copied,"url":url+"/clear"})
    check(await title_has(restored,"Cleared session"),"Destination can change its copy of the browser state")
    await _open_computer("shore")
    if not await tap_named(game.ui,"ResumeComputerWindows"): return
    var first := await ready_slot("firefox",source)
    if first < 0: return
    check(await title_has(first,"Kept session") and feeds.info(first).pid != feeds.info(restored).pid,
        "The source restores its own tab and sign-in after the copied profile changes")
    await _reload_island(profile)
    await _open_computer("shore")
    _check_resume("1 saved window")
    if not await tap_named(game.ui,"ResumeComputerWindows"): return
    first = await ready_slot("firefox",source)
    if first < 0: return
    check(await title_has(first,"Kept session") and space.pages.number(first) == 3,
        "A normal shutdown with live apps preserves the window and its workspace")

func _check_resume(status: String) -> void:
    var resume := game.ui.overlay.find_child("ResumeComputerWindows",true,false) as Button
    var label := game.ui.overlay.find_child("ComputerWindowStatus",true,false) as Label
    check(resume and resume.has_focus() and label and label.text == status,
        "Resume is the focused action for " + status)

func _reload_island(profile: String) -> void:
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await process_frame
    await boot(profile)
    feeds = game.feeds
    desk = game.monitors
    space = desk.workspace

func _wait_parked(owner: String) -> void:
    for attempt in 70:
        if space.windows_at(owner).is_empty(): break
        await pause(.1)
    await pause(.6)
    check(space.windows_at(owner).is_empty(),"The computer's apps close gracefully")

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
    if not await title_has(slot, "Profile empty active", 4.):
        printerr("Firefox did not acknowledge keyboard focus on screen ", slot + 1)
        return false
    var info: Dictionary = feeds.info(slot)
    var center := Vector2i(int(info.width) / 2, int(info.height) / 2)
    for down in [true, false]:
        var click_event := InputEventMouseButton.new()
        click_event.button_index = MOUSE_BUTTON_LEFT
        click_event.pressed = down
        if not feeds.pointer(slot, click_event, center): return false
    if not await title_has(slot, "Editing empty", 3.):
        printerr("The Firefox input did not receive focus on screen ", slot + 1, " at ", center)
        return false
    for down in [true, false]:
        var event := InputEventKey.new()
        event.pressed = down
        event.keycode = key
        if not feeds.key(slot, event): return false
    var saved: bool = await title_has(slot, "Saved " + expected, 3.)
    if not saved: printerr("The focused Firefox input did not receive its key on screen ", slot + 1)
    return saved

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
