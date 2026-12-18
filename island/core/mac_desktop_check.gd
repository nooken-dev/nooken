extends RefCounted
## Exercise the actual menu, F8, search and launcher without selecting a
## personal app. The fixture is installed temporarily by macos/qa/check.sh.
const FIXTURE := "local.puffinbay.windowfixture"
const NAME := "Puffin Bay Window Check"
var test
var desk
var controls
var feeds

func wait_for(condition: Callable, seconds := 6.) -> bool:
    var end := Time.get_ticks_msec()+roundi(seconds*1000)
    while Time.get_ticks_msec() < end:
        if condition.call(): return true
        await test.get_tree().create_timer(.1).timeout
    return false

func pressed_f8():
    for pressed in [true,false]:
        var key := InputEventKey.new()
        key.keycode = KEY_F8
        key.physical_keycode = KEY_F8
        key.pressed = pressed
        test.get_viewport().push_input(key,true)
        await test.get_tree().process_frame

func find_fixture(launch: bool) -> Button:
    if not is_instance_valid(controls.search): return null
    for item: Dictionary in controls.available:
        if item.get("bundle") != FIXTURE or item.get("launch",false) != launch: continue
        if launch and item.title != NAME: continue
        for button in controls.list.get_children():
            if button.get_meta("window_token","") == item.token: return button
    return null

func front() -> bool:
    return feeds._call("native_check").get("front","") == FIXTURE

func click_button(button: Control):
    await test._mac_click(button.get_global_rect().get_center())

func run(diagnostic):
    test = diagnostic
    desk = test.app.monitors
    controls = desk.controls
    feeds = test.app.feeds
    await test.get_tree().create_timer(.85).timeout
    if "--verify-claude-chat" in OS.get_cmdline_user_args():
        await preload("res://core/claude_chat_check.gd").new().run(test.app,test.verify,pressed_f8,click_button,test.app.db.root)
        return
    var initial: Dictionary = feeds._call("native_check")
    test.verify(initial.get("ready",false) and initial.get("menu",false),"Island and Mac menu-bar launcher ready")
    var original: Vector2i = test.get_window().size
    await test._mac_toggle()
    test.verify(test._mac_fills_screen(),"F11 hides the menu bar and Dock without a separate Space")
    await pressed_f8()
    await test.get_tree().create_timer(.45).timeout
    test.verify(desk.mode == desk.Mode.PICK and controls._native,"F8 starts on native Mac apps")
    if not is_instance_valid(controls.search): return
    var claude: Button = controls.root.find_child("LaunchClaude",true,false)
    test.verify(claude != null and claude.is_visible_in_tree(),"Claude shortcut available")
    if not claude: return
    await test._mac_click(claude.get_global_rect().get_center())
    await test.get_tree().create_timer(.25).timeout
    for id in ["ClaudeNew","ClaudeTerminal","ClaudeHistory","ClaudeBack"]:
        var option: Button = controls.root.find_child(id,true,false)
        test.verify(option != null and option.is_visible_in_tree(),"Claude picker shows "+id)
        if not option: return
    var open_chat: Button = controls.root.find_child("ClaudeNew",true,false)
    await test._mac_click(open_chat.get_global_rect().get_center())
    var composer = test.app.modules.studio.prompt
    await test.get_tree().create_timer(.35).timeout
    var embedded: bool = test.app.mode=="codex" and composer.claude and is_instance_valid(composer.field) \
        and composer.field.is_visible_in_tree() and feeds.clients.is_empty() and test.get_window().has_focus()
    test.verify(embedded,"Claude opens in the game without a terminal or screen capture")
    if not embedded: return
    test.app.close_all()
    await pressed_f8()
    await test.get_tree().create_timer(.45).timeout
    if not is_instance_valid(controls.search): return
    var request: Dictionary = JSON.parse_string(desk.mac_desktop.request("claude_resume",""))
    test.verify(request.kind=="claude" and request.resume and request.folder==test.app.db.project().path,
        "Resume opens the current project with the installed profile")
    controls.search.text = NAME
    controls.search.text_changed.emit(NAME)
    var launch := find_fixture(true)
    test.verify(launch != null,"Search finds the installed test app")
    if not launch: return
    await test.get_tree().create_timer(.35).timeout
    await RenderingServer.frame_post_draw
    # Only the isolated search result may appear in the diagnostic image.
    if controls.list.get_child_count() == 1:
        test.get_viewport().get_texture().get_image().save_png(test.app.db.root.path_join("launcher.png"))
    await test._mac_click(launch.get_global_rect().get_center())
    var active := await wait_for(front,12.)
    test.verify(active,"Real app owns foreground input after launch")
    if not active: return
    var info: Dictionary = feeds._call("native_check")
    test.verify(info.level < 0 and desk.mode == desk.Mode.WALK,"Island remains below normal Mac windows")
    test.verify(info.streams == 0 and feeds.clients.is_empty() and feeds.active == -1 and not desk.flat.visible,
        "No capture, duplicated window or forwarded input")
    var pid: int = int(info.front_pid)
    feeds._call("native_check",-1,"picker")
    var opened := await wait_for(func(): return desk.mode == desk.Mode.PICK and test.get_window().has_focus())
    if not opened:
        var state: Dictionary = feeds._call("native_check")
        print("Return to picker. Mode ",desk.mode,", game focus ",test.get_window().has_focus(),
            ", fixture front ",state.get("front") == FIXTURE,", game front ",state.get("front") == "local.puffinbay.macpreview",
            ", game layer ",state.get("level"))
    test.verify(opened,"Menu-bar button brings back the picker over the app")
    if not opened: return
    controls.search.text = NAME
    controls.search.text_changed.emit(NAME)
    var found := await wait_for(func(): return find_fixture(false) != null)
    if not found:
        for item: Dictionary in controls.available:
            if item.get("bundle") == FIXTURE:
                print("Test picker row ",item.get("title")," ",item.get("exe")," launch ",item.get("launch",false))
    test.verify(found,"App is listed for switching")
    if not found: return
    await test.get_tree().create_timer(.45).timeout
    var row := find_fixture(false)
    if not row: return
    await test._mac_click(row.get_global_rect().get_center())
    active = await wait_for(front)
    info = feeds._call("native_check")
    test.verify(active and info.front_pid == pid and info.streams == 0,"Switch returns to the same Mac process")
    feeds._call("native_check",-1,"picker")
    if not await wait_for(func(): return desk.mode == desk.Mode.PICK and test.get_window().has_focus()): return
    # The Mac screens route remains an explicit choice. Merely opening
    # that panel must never create a capture or ask for permission.
    await test.get_tree().create_timer(.4).timeout
    var toggle: Button = controls.root.find_child("MacPickerMode",true,false)
    if not toggle: return
    await test._mac_click(toggle.get_global_rect().get_center())
    test.verify(not controls._native and desk.mac_desktop.projecting and feeds.clients.is_empty(),
        "In-game app picker is separate and idle")
    await test.get_tree().create_timer(.4).timeout
    toggle = controls.root.find_child("MacPickerMode",true,false)
    if not toggle: return
    await test._mac_click(toggle.get_global_rect().get_center())
    test.verify(controls._native and not desk.mac_desktop.projecting and not feeds.last_problem and feeds.clients.is_empty(),
        "Return to the desktop picker without starting a stream or requiring screen access")
    if "--native-calculator" in OS.get_cmdline_user_args():
        await test.get_tree().create_timer(.4).timeout
        var calculator: Button = controls.root.find_child("LaunchCalculator",true,false)
        if not calculator: return
        await test._mac_click(calculator.get_global_rect().get_center())
        var switched := await wait_for(func(): return feeds._call("native_check").get("front") == "com.apple.calculator")
        test.verify(switched and feeds.clients.is_empty() and desk.mode == desk.Mode.WALK,
            "Calculator shortcut hands focus directly to Apple Calculator")
        feeds._call("native_check",-1,"picker")
        if not await wait_for(func(): return desk.mode == desk.Mode.PICK and test.get_window().has_focus()): return
    desk.leave()
    await test._mac_toggle()
    test.verify(test._mac_restored(original) and feeds._call("native_check").level == 0,
        "F11 restores the game window at normal level")
    test.verify(feeds.clients.is_empty() and feeds.active == -1,"Native Mac desktop complete")
