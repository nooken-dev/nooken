extends "res://qa/linux_desktop.gd"
## The three clients and test input are confined to the game's displays.
## This check never exports a desktop image or prints the window contents.

func title_has(slot: int, match_text: String, seconds: float = 10.) -> bool:
    var until := Time.get_ticks_msec() + int(seconds * 1000.)
    while Time.get_ticks_msec() < until:
        if str(feeds.info(slot).get("title","")).contains(match_text):
            return true
        await pause(.1)
    return false

func exercise():
    output = OS.get_environment("PUFFIN_WORKSPACE_QA")
    if not output.is_absolute_path() or not preload("res://desktop/platform.gd").wayland() or not OS.is_debug_build():
        quit(2)
        return
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    desk.prepare_screens()
    var shell := await open_app(2, "terminal")
    check(shell, "Open a private terminal")
    var live := OS.get_environment("PUFFIN_VERIFY_AGENTS") == "1"
    if shell and live:
        await hit(desk.point_for(2, Vector2(155,145)))
        for letter in "PUFFINCHECK".to_ascii_buffer():
            await keyboard(letter)
        await keyboard(KEY_ENTER)
        await pause(1.)
        check(DirAccess.dir_exists_absolute(output.path_join("started")), "Wayland keys start the agent checks")
    await keyboard(KEY_ESCAPE)
    game.open("t3")
    var t3 := await title_has(0, "T3 Code", 25.)
    await pause(2.5)
    check(t3 and feeds.texture(0) and desk.flat.id == 0, "Native T3 Code on a free monitor")
    if t3 and feeds.active == 0:
        var n := int(feeds.info(0).frames)
        var ctrl := InputEventKey.new()
        ctrl.pressed = true
        ctrl.keycode = KEY_CTRL
        root.push_input(ctrl, true)
        await process_frame
        await keyboard(KEY_COMMA, true)
        ctrl.pressed = false
        root.push_input(ctrl, true)
        await pause(1.)
        check(int(feeds.info(0).frames) > n, "T3 redraws after Ctrl and comma")
    await keyboard(KEY_ESCAPE)
    game.open("browser")
    var firefox := await title_has(1,"Puffin ready",20.)
    check(firefox and feeds.texture(1) and desk.flat.id == 1, "Firefox loaded a local page inside the game")
    if firefox:
        var size: Vector2i = desk.screens[1].pixels
        await hit(desk.point_for(1, Vector2(size) * .5))
        await keyboard(KEY_P)
        await keyboard(KEY_B)
        check(await title_has(1, "Puffin input pb", 2.), "Typing reaches the real web page")
        await keyboard(KEY_ENTER)
        check(await title_has(1, "Puffin second", 3.), "Firefox navigates")
        # Exercise a full-size, changing client next to the real IDE and
        # terminal. No browser profile, page content or input from the user.
        await hit(desk.point_for(1,Vector2(size)*.5),MOUSE_BUTTON_WHEEL_DOWN)
        check(await title_has(1,"Puffin scrolled",3.),"Wheel scrolls the real Firefox page")
        await keyboard(KEY_S)
        var moving := await title_has(1,"Puffin moving",2.)
        check(moving,"Keyboard starts the scrolling test page")
        if moving:
            feeds.toggle_stats()
            feeds.stats.hide()
            await measure("firefox_scrolling")
            var frames := 0
            for surface in samples.back().monitors:
                if surface.monitor==2: frames = int(surface.presented)
            check(frames>10,"New Firefox textures reach the focused window")
            feeds.toggle_stats()
            await keyboard(KEY_S)
            check(await title_has(1,"Puffin stopped",2.),"Keyboard stops the scroll")
    await keyboard(KEY_ESCAPE)
    game.open("t3")
    await pause(.6)
    check(desk.flat.id == 0 and feeds.windows().size()==3, "T3 resumes without displacing Firefox")
    var t3_token:String=feeds.info(0).get("token","")
    game.open("quick_find",{"filter":"Chats","query":"t3code"})
    await pause(.26)
    var matches:Array=game.modules.quick_find.results
    check(matches and matches[0].get("token")==t3_token and matches[0].tag=="Open","Chats finds the live T3 Code window before the launcher")
    check(game.modules.quick_find.index.find("agents","Chats").any(func(row):return row.get("token")==t3_token),"Agents finds T3 Code by its role")
    if matches:await keyboard(KEY_ENTER)
    await pause(.35)
    check(feeds.active==0 and feeds.windows().size()==3,"Enter on T3 returns to the same agent window")
    await keyboard(KEY_F8, true)
    check(desk.flat.id == 1 and feeds.active == 1, "Cycle to Firefox")
    await keyboard(KEY_F8, true, true)
    check(desk.flat.id == 0 and feeds.active == 0, "Cycle back to T3")
    await keyboard(KEY_ESCAPE)
    feeds.toggle_stats()
    feeds.stats.hide()
    await measure("workspace")
    if OS.get_environment("PUFFIN_DOZEN") == "1":
        game.set_vsync(false)
        await measure("workspace_mailbox")
        game.set_vsync(true)
        await measure("workspace_repeat")
    feeds.toggle_stats()
    if live and DirAccess.dir_exists_absolute(output.path_join("started")):
        var until := Time.get_ticks_msec() + 150000
        while not FileAccess.file_exists(output.path_join("completed")) and Time.get_ticks_msec() < until:
            await pause(.4)
        check(FileAccess.file_exists(output.path_join("codex.ok")), "Live Codex response from terminal")
        check(FileAccess.file_exists(output.path_join("opencode.ok")), "Live Xiaomi MiMo response via OpenCode")
    for id in [1,0,2]:
        if feeds.info(id): feeds.close_app(id)
    await pause(1.5)
    await done()
