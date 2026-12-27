extends "res://qa/managed_windows.gd"
## Only disposable desktop entries, browser profiles and local HTML.
const Apps = preload("res://desktop/linux_apps.gd")
const Picker = preload("res://qa/picker_controls.gd")
var library
var desktops: String

func finished_scan() -> bool:
    var deadline := Time.get_ticks_msec() + 10000
    while library.pending and Time.get_ticks_msec() < deadline: await pause(.05)
    await pause(.13)
    check(not library.pending and not library.problem, "Linux application list refreshed")
    return not library.pending and not library.problem

func fixture(file: String, label: String, command: String, extra := "") -> void:
    var handle := FileAccess.open(desktops.path_join(file+".desktop"),FileAccess.WRITE)
    handle.store_string("[Desktop Entry]\nType=Application\nIcon=galculator\nName="+label+"\nExec="+command+"\n"+extra)
    handle.close()

func type_word(word: String) -> void:
    for c in word:
        for pressed in [true,false]:
            var key := InputEventKey.new()
            key.keycode = c.to_upper().unicode_at(0)
            key.physical_keycode = key.keycode
            key.unicode = c.unicode_at(0)
            key.pressed = pressed
            root.push_input(key,true)
            await process_frame

func launch_letter() -> bool:
    fixture("letter-calculator","Letter Calculator","/usr/bin/galculator")
    library.refresh()
    if not await finished_scan(): return false
    var entry := Apps.matches("letter calculator")
    if entry.size() != 1:
        check(false,"The test calculator is available for a launch letter")
        return false
    var kind: String = entry[0][0]
    await type_word("letter")
    await keyboard(KEY_F10,false,true)
    var field: LineEdit = game.ui.overlay.find_child("AppShortcutLetter",true,false)
    if not field:
        check(false,"Shift + F10 opens the shortcut editor for an installed app")
        return false
    field.text = "P"
    field.text_changed.emit(field.text)
    await keyboard(KEY_ENTER)
    await pause(.3)
    check(game.mode == "app_library" and library._query.text == "letter","Saving the app letter preserves the search")
    await type_word("p")
    check(game.mode == "app_library" and library._query.text == "letterp","Assigned letters still type in search")
    space.app_keys.edit(kind)
    await pause(.3)
    var chord: LineEdit = game.ui.overlay.find_child("AppShortcutLetter",true,false)
    chord.text = "Ctrl + Z"
    chord.text_changed.emit(chord.text)
    if not await tap_named(game.ui,"SaveAppShortcut"): return false
    game.close_all()
    var owner: String = space.launch_owner()
    await keyboard(KEY_Z,true)
    var id := await ready_slot(kind,owner)
    if id < 0: return false
    var task := space.dock.find_child("Window"+str(id),true,false) as Button
    check(task and task.get_meta("app_key","") == "Ctrl + Z" and "Ctrl + Z" in task.accessibility_name
        and "Ctrl + Z" in task.tooltip_text, "The dock exposes the reassigned launch shortcut to the pointer and screen readers")
    feeds.close_app(id)
    DirAccess.remove_absolute(desktops.path_join("letter-calculator.desktop"))
    await pause(.45)
    game.open("app_library",{"owner":computer_profile("shore")})
    return await finished_scan()

func manual_shortcut() -> bool:
    # Use the test computer's file picker and a real, already installed
    # program. A shortcut must only ever affect this scratch data home.
    if OS.get_data_dir()!=output.path_join("data"):
        check(false,"Refuse a persistent shortcut outside the disposable profile")
        return false
    game.open("settings",{"category":"desktop"})
    await pause(.3)
    if not await tap_named(game.ui,"OpenAppShortcuts"): return false
    if not await tap_named(game.ui,"SelectProgram"): return false
    if not await Picker.ready(self): return false
    check(Picker.request(self).options.current_folder == output.path_join("home"),"Program chooser starts in the private QA home")
    if not await Picker.respond(self,["/usr/bin/galculator"]): return false
    var shortcut = library.shortcuts
    var field: LineEdit = game.ui.overlay.find_child("ShortcutName",true,false)
    if game.mode != "app_shortcuts" or not is_instance_valid(field) or not is_instance_valid(shortcut.add):
        check(false,"Choosing a program returns to the shortcut editor")
        return false
    var selected: bool = shortcut.path == "/usr/bin/galculator" and not shortcut.add.disabled
    check(selected,"The live chooser supplied the selected executable")
    if not selected: return false
    field.text = "My pocket calculator"
    await pause(.2)
    await shot("shortcut")
    if not await tap_named(game.ui,"AddShortcut"): return false
    if not await finished_scan():return false
    check(game.mode == "settings" and game.args.category == "desktop","Add shortcut returns to Desktop")
    var custom := Apps.matches("my pocket calculator")
    if custom.size()!=1:
        check(false,"Manual shortcut joins All apps")
        return false
    var kind: String = custom[0][0]
    game.close_all()
    game.open("app_library",{"owner":computer_profile("shore")})
    await pause(.3)
    await type_word("pocket")
    await keyboard(KEY_ENTER)
    var id := await ready_slot(kind,computer_profile("shore"))
    if id<0:return false
    check(Apps.desktop_id(kind) and feeds.texture(id)!=null,"Chosen executable opens inside its own game display")
    feeds.close_app(id)
    await pause(.45)
    game.open("settings",{"category":"desktop"})
    await pause(.3)
    if not await tap_named(game.ui,"OpenAppShortcuts"): return false
    if not await tap_named(game.ui,"RemoveShortcut"): return false
    if not await tap_named(game.ui,"MenuBack"): return false
    check(game.mode == "settings" and game.args.category == "desktop","Back keeps Desktop selected")
    if not await finished_scan(): return false
    check(not Apps.available(kind) and FileAccess.file_exists("/usr/bin/galculator"),"Removing a private shortcut leaves the installed program intact")
    game.close_all()
    game.open("app_library",{"owner":computer_profile("shore")})
    await pause(.3)
    return true

func check_picture(chrome: int, key: Key, document: bool, firefox := false) -> bool:
    if firefox:
        # Wayland consumes the physical modifier edges on its private seat.
        for step in [[KEY_CTRL,true],[KEY_SHIFT,true],[key,true],[key,false],[KEY_SHIFT,false],[KEY_CTRL,false]]:
            var event := InputEventKey.new()
            event.keycode = step[0]
            event.physical_keycode = step[0]
            event.pressed = step[1]
            root.push_input(event,true)
            await process_frame
    else: await keyboard(key)
    var pictures: Dictionary = space.native_windows.pictures
    var until := Time.get_ticks_msec() + 7500
    while Time.get_ticks_msec() < until:
        if pictures.size() == 1 and feeds.texture(pictures.keys().front()): break
        await pause(.06)
    var label := "Firefox PiP" if firefox else ("Document PiP" if document else "Video PiP")
    check(pictures.size() == 1, label + " opens in a dedicated floating window")
    if pictures.size() != 1: return false
    var slot: int = pictures.keys().front()
    var picture: Window = pictures[slot]
    check(picture.is_embedded() and picture.always_on_top and feeds.active == chrome,
        label + " opens above the game and leaves the browser focused")
    await RenderingServer.frame_post_draw
    var image := picture.get_texture().get_image()
    var middle := Rect2i(Vector2i.ZERO, image.get_size()).get_center()
    check(picture.borderless and image.get_pixel(0, 0).a < .1 and image.get_pixelv(middle).a > .9,
        label + " has transparent rounded corners and no window frame")
    check(not space.ids(computer_profile("shore")).has(slot), label + " does not occupy a workspace tile")
    await leave_hosted_app()
    await pause(.25)
    check(not space.showing and picture.visible, label + " stays visible on the island")
    var covered: Array[int] = space.covered_slots()
    check(slot not in covered and chrome in covered, label + " stays live while its browser is covered")
    if not document and not firefox:
        var original := Rect2i(picture.position, picture.size)
        await move_pointer(Vector2(original.position) + Vector2(18, 18))
        check(DisplayServer.cursor_get_shape() == DisplayServer.CURSOR_FDIAGSIZE, "Hovering a corner shows the resize cursor")
        var point := Vector2(original.position) + Vector2(original.size) * .25
        var alias: bool = space.keys.alternate()
        await drag(point, point - Vector2(62, 46), not alias, MOUSE_BUTTON_RIGHT, alias)
        check(picture.size == original.size + Vector2i(62, 46) and picture.position + picture.size == original.end,
            "The desktop resize shortcut grows an unfocused video from its interior")
    if not document: await shot("firefox-pip-island" if firefox else "video-pip-island")
    space.open_view(chrome)
    space.toggle_fullscreen(chrome)
    await pause(.3)
    check(picture.visible and picture.always_on_top, label + " stays on top of a fullscreen app")
    if not document:
        var previous: int = feeds.info(slot).frames
        await pause(.25)
        check(feeds.info(slot).frames > previous, "Video PiP continues to deliver frames outside app focus")
    if document:
        var original := picture.position
        picture.position = Vector2i(root.get_visible_rect().get_center()) - Vector2i(picture.size.x / 2, 180)
        var position := picture.position
        picture.unfocusable = false
        picture.grab_focus()
        for down in [true,false]:
            _event(KEY_K,down,KEY_MASK_CTRL | KEY_MASK_ALT)
            await process_frame
        await pause(.3)
        check(game.mode == "quick_find" and not picture.visible and game.modules.quick_find.query.has_focus(),
            "Launcher opens above even a focused floating browser window")
        if game.mode == "quick_find": await keyboard(KEY_ESCAPE)
        await pause(.25)
        check(picture.visible and picture.position == position and feeds.info(slot).state == "live"
            and feeds.active == chrome, "Dismissing the Launcher restores the same floating window and browser input")
        picture.position = original
    var center := Vector2(picture.position) + Vector2(picture.size) * .5
    var before := picture.position
    await drag(center, center - Vector2(80, 58))
    check(picture.position == before - Vector2i(80, 58) and feeds.active != slot,
        label + " moves by dragging the content")
    if document:
        await pause(.3)
        check(not feeds.info(chrome).title.contains("Puffin PiP clicked"), "Dragging does not click the floating document")
    center = Vector2(picture.position) + Vector2(picture.size) * .5
    await hit(center)
    if document:
        check(await title_has(chrome,"Puffin PiP clicked",2.), "A click reaches the floating document")
    elif not firefox:
        check(await title_has(chrome, "Puffin video paused", 2.), "A click pauses the video through Chrome's controls")
        await hit(center)
        check(await title_has(chrome, "Puffin video playing", 2.), "A click resumes the video through Chrome's controls")
    for edge: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
        var original := Rect2i(picture.position, picture.size)
        var inset := Vector2i(18 if edge.x < 0 else original.size.x - 18,
            18 if edge.y < 0 else original.size.y - 18)
        var corner := Vector2(original.position + inset)
        var shrink := Vector2i(24, 12)
        await drag(corner, corner - Vector2(edge * shrink))
        check(picture.size == original.size - shrink and picture.position == original.position + (-edge).max(Vector2i.ZERO) * shrink,
            "%s resizes from corner %s and keeps the opposite corner anchored" % [label, edge])
    await keyboard(KEY_ESCAPE)
    await pause(.35)
    check(pictures.is_empty() and feeds.info(chrome).state == "live", label + " closes independently of its browser")
    if space.fullscreen_id == chrome: space.toggle_fullscreen(chrome)
    space.open_view(chrome)
    return pictures.is_empty()

func run_desks():
    library = game.modules.app_library
    desktops = output.path_join("data/applications")
    if OS.get_environment("XDG_DATA_HOME") != desktops.get_base_dir():
        check(false,"Refuse to edit anything outside the QA desktop")
        return
    DirAccess.make_dir_recursive_absolute(desktops)
    if not await finished_scan(): return
    if "--picture-only" in OS.get_cmdline_user_args():
        for kind in ["chrome", "firefox"]:
            space.launch(kind, computer_profile("shore"))
            var browser := await ready_slot(kind, computer_profile("shore"))
            if browser < 0: return
            check(await title_has(browser, "Puffin ready"), kind + " loads the local PiP fixture")
            await hit(desk.point_for(browser, Vector2(desk.screens[browser].pixels) * .5))
            await keyboard(KEY_ENTER)
            var navigated := await title_has(browser, "Puffin second")
            check(navigated, kind + " opens the local video page")
            if not navigated: return
            if kind == "firefox":
                await check_picture(browser, KEY_BRACKETRIGHT, false, true)
            elif await check_picture(browser, KEY_P, false):
                await check_picture(browser, KEY_D, true)
        return
    var icons_only: bool = "--native-icons-only" in OS.get_cmdline_user_args()
    if not icons_only:
        check(Apps.available("chrome") and Apps.native_icon("chrome") != null, "Linux Chrome with its desktop icon")
        check(Apps.available("firefox") and Apps.entries().filter(func(a):return a[0] == "chrome").size() == 1,"Both browsers, no duplicate Chrome")
    game.open("computer",{"id":"shore"})
    await pause(.32)
    var browser: String = space.browser(space.sessions.for_desk("shore"))
    for entry in [["DeskBrowser",browser],["DeskT3","t3"],["DeskCode","editor"],["DeskTerminal","terminal"],
            ["DeskCodex","codex"],["DeskOpenCode","opencode"],["DeskClaude","claude"]]:
        var item := Apps.choice(entry[1])
        var button: Node = game.ui.find_child(entry[0],true,false)
        if not Apps.available(entry[1]):
            check(button == null, "The computer hides the unavailable " + entry[1] + " shortcut")
            continue
        if not button:
            check(false, "The computer offers the installed " + entry[1] + " shortcut")
            continue
        var textures := button.find_children("*","TextureRect",true,false)
        var expected: Texture2D = game.ui.badge(item[2])
        check(not textures.is_empty() and textures[0].texture==expected
            and desk.controls.window_icon({"kind":entry[1]})==expected,
            entry[1]+" uses the same artwork in the corner and window picker")
    check(Apps.native_icon("firefox")!=null and Apps.native_icon("editor")!=null and Apps.native_icon("terminal")!=null,
        "Firefox, Mousepad and Terminal decode their installed artwork")
    if FileAccess.file_exists(desktops.path_join("com.t3tools.T3Code.desktop")):
        check(Apps.native_icon("t3")!=null,"T3 Code gets its own desktop launcher artwork")
    await shot("native-corner-icons")
    if icons_only: return
    if not await tap_named(game.ui,"OpenMonitors"):return
    if not await finished_scan():return
    check(game.mode == "app_library" and library._owner == computer_profile("shore"),"All apps belongs to the selected desk")
    await shot("apps")
    if not await launch_letter(): return
    if not await manual_shortcut(): return
    space.set_browser(computer_profile("shore"),"chrome")
    check(space.browser(computer_profile("shore")) == "chrome" and space.browser("") == "firefox","Browser preference stays with one desk")
    if not await tap_named(game.ui,"App_chrome"):return
    var chrome := await ready_slot("chrome",computer_profile("shore"))
    if chrome < 0:return
    check(await title_has(chrome,"Puffin ready"),"Game opens native Chrome on the local page")
    await shot("chrome")
    var center: Vector2 = Vector2(desk.screens[chrome].pixels)*.5
    await hit(desk.point_for(chrome,center))
    await keyboard(KEY_O)
    await keyboard(KEY_K)
    check(await title_has(chrome,"Puffin input ok",3.),"Mouse and text input reach Chrome's page")
    await keyboard(KEY_ENTER)
    check(await title_has(chrome,"Puffin second",3.),"Chrome navigates to the next local page")
    await hit(desk.point_for(chrome,center),MOUSE_BUTTON_WHEEL_DOWN)
    check(await title_has(chrome,"Puffin scrolled",3.),"Chrome scroll changes the underlying page")
    if not await check_picture(chrome, KEY_P, false): return
    if not await check_picture(chrome, KEY_D, true): return
    var token: String = feeds.info(chrome).token
    if not await tap_named(space,"Window"+str(chrome)):return
    check(space.hidden(chrome),"Chrome minimizes to the shelf")
    if not await tap_named(space,"Window"+str(chrome)):return
    check(desk.selected == chrome and feeds.active == chrome and feeds.info(chrome).token == token,"Dock resumes the same Chrome session")
    for down in [true,false]:
        var chord := InputEventKey.new()
        chord.keycode = KEY_A
        chord.physical_keycode = KEY_A
        chord.ctrl_pressed = true
        chord.alt_pressed = true
        chord.pressed = down
        root.push_input(chord,true)
        await process_frame
    if not await finished_scan(): return
    check(game.mode=="app_library" and library._owner==computer_profile("shore") and not library._extra,"Ctrl + Alt + A opens this desk's launcher from Chrome")
    await keyboard(KEY_ESCAPE)
    await pause(.22)
    check(feeds.active==chrome and feeds.info(chrome).token==token,"Esc from All apps restores Chrome's keyboard focus")
    await leave_hosted_app()
    await pause(.22)
    await keyboard(KEY_L,true)
    var shared := await ready_slot("firefox","")
    if shared < 0: return
    check(shared != chrome and feeds.info(chrome).token == token,
        "Ctrl + L uses the shared island browser without replacing the desk browser")
    space.close_app(shared)
    var deadline := Time.get_ticks_msec() + 6000
    while feeds.info(shared).get("state","closed") != "closed" and Time.get_ticks_msec() < deadline:
        await process_frame
    check(feeds.info(shared).get("state","closed") == "closed", "The shared browser closes independently")
    game.open("computer",{"id":"shore"})
    await pause(.3)
    if not await tap_named(game.ui,"DeskBrowser"): return
    var resumed := await ready_slot("chrome",computer_profile("shore"))
    check(resumed == chrome and feeds.info(chrome).token == token and space.all_windows().size() == 1,
        "The computer resumes exactly its own preferred browser")
    game.open("launcher")
    await process_frame
    await type_query("firefox")
    await keyboard(KEY_ENTER,false,true)
    var firefox := await ready_slot("firefox",computer_profile("shore"))
    if firefox < 0:return
    check(await title_has(firefox,"Puffin ready"),"Firefox is still a separate browser")
    await hit(desk.point_for(firefox, Vector2(desk.screens[firefox].pixels) * .5))
    await keyboard(KEY_ENTER)
    if not await title_has(firefox,"Puffin second"):
        check(false,"Firefox opens the local video page")
        return
    if not await check_picture(firefox, KEY_BRACKETRIGHT, false, true): return
    if not await choose_layout("TileWindows"):return
    await pause(.5)
    check(space.views[firefox].visible and space.views[chrome].visible,"The two browsers tile together")
    await shot("browsers")
    game.open("launcher")
    await process_frame
    # A background application scan can rebuild the dock while the launcher
    # is open. The active search must keep the same input field and focus.
    var finder = game.modules.quick_find
    var query: LineEdit = finder.query
    var previous_revision := Apps.revision
    fixture("qa-refresh","QA Refresh Calculator","/usr/bin/galculator")
    library.refresh()
    if not await finished_scan(): return
    space.dock.refresh()
    await pause(.12)
    check(Apps.revision > previous_revision and not Apps.matches("QA Refresh Calculator").is_empty(),
        "The application catalog changes while the launcher is open")
    check(game.mode=="quick_find" and finder.query==query and query.has_focus(),"A background scan leaves the Launcher focused")
    if not await tap_named(game.ui,"LaunchGrid"):
        await shot("missing-new-apps")
        return
    if not await finished_scan():return
    check(not library._extra and library._owner==computer_profile("shore"),"Launcher opens All apps on the current computer")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_ESCAPE)
    await pause(.2)
    check(feeds.active == firefox and desk.selected == firefox,"Escape returns to the exact app")
    await keyboard(KEY_F8,false,false,true)
    await pause(.32)
    if not await tap_named(desk.controls.root,"AllApps"):return
    if not await finished_scan():return
    check(library._extra,"F8 opens the full launcher")
    fixture("puffin-launcha","QA Tide Calculator","/usr/bin/galculator","Keywords=lobster;\n")
    fixture("puffin-launchb","QA Reef Calculator","/usr/bin/env GDK_BACKEND=x11 /usr/bin/galculator","Keywords=mussel;\n")
    fixture("puffin-hidden","QA Hidden","/usr/bin/galculator","Hidden=true\n")
    fixture("puffin-missing","QA Missing","/no/such/tool")
    for i in 12: fixture("item-"+str(i),"Another installed app %02d"%i,"/usr/bin/galculator")
    if not await tap_named(game.ui,"RefreshApps"):return
    if not await finished_scan():return
    check(Apps.matches("QA Hidden").is_empty() and Apps.matches("QA Missing").is_empty(),"Unavailable desktop entries are omitted")
    check(library._results.size()>library._page_size(),"New desktop entries appear while playing")
    if not await tap_named(game.ui,"NextApps"):return
    check(library._selected >= library._page_size() and library._cards.size() > 0,"Second page of installed apps")
    await shot("apps-many")
    await type_word("lobster")
    if library._results.size()!=1:
        check(false,"Keyword search selected one installed app")
        return
    var kind: String = library._results[0][0]
    check(Apps.desktop_id(kind) and Apps.native_icon(kind)!=null,"Real launcher icon and opaque desktop ID")
    await shot("apps-search")
    await keyboard(KEY_ENTER)
    var dynamic := await ready_slot(kind,computer_profile("shore"))
    if dynamic<0:return
    check(feeds.active==dynamic and feeds.texture(dynamic) != null,"Native app discovered after startup renders inside the game")
    await keyboard(KEY_7)
    await pause(.32)
    await shot("installed")
    game.open("quick_find",{"query":"tide calculator"})
    await pause(.35)
    var palette = game.modules.quick_find
    check(palette.results.any(func(row):return row.type=="window" and row.kind==kind) and palette.results.any(func(row):return row.type=="launcher" and row.kind==kind),"Quick find sees the launcher and live app")
    await keyboard(KEY_ESCAPE)
    await pause(.2)
    if not await tap_named(space,"Window"+str(dynamic)):return
    check(space.hidden(dynamic),"Discovered app can minimize")
    if not await tap_named(space,"Window"+str(dynamic)):return
    check(feeds.active==dynamic,"Discovered app restores from dock")
    await leave_hosted_app()
    game.open("app_library",{"computer":"shore"})
    if not await finished_scan():return
    await type_word("mussel")
    if library._results.size()!=1:
        check(false,"Second dynamic entry searchable")
        return
    var reef: String = library._results[0][0]
    await keyboard(KEY_ENTER)
    var x11 := await ready_slot(reef,computer_profile("shore"))
    if x11<0:return
    check(feeds.texture(x11)!=null and x11!=dynamic,"Legacy X11 and Wayland windows coexist")
    await keyboard(KEY_9)
    await pause(.4)
    await shot("x11")
    check(feeds.info(chrome).token==token and await title_has(chrome,"Puffin scrolled",2.),"The first browser session survived every switch")
    # Park real programs while they are still installed, then simulate a
    # removable volume going away between Save and close and Resume.
    var owner := computer_profile("shore")
    var parked: bool = await space.window_session.park([owner])
    check(parked and space.windows_at(owner).is_empty(), "Saving the computer closes its Wayland and X11 clients")
    if not parked: return
    check(space.window_session.saved_app(owner,kind,0), "The computer remembers the installed calculator")
    game.open("app_library",{"owner":owner})
    if not await finished_scan():return
    DirAccess.remove_absolute(desktops.path_join("puffin-launcha.desktop"))
    await keyboard(KEY_F5)
    if not await finished_scan():return
    check(not Apps.available(kind) and feeds.launch(kind,computer_profile("shore")).has("error"),"Refresh removes a deleted app and rejects a stale ID")
    check(feeds.launch("xdg-"+"a".repeat(32),computer_profile("shore")).has("error"),"No forged app ID")
    game.close_all()
    space.window_session.capture()
    check(space.window_session.saved_app(owner,kind,0), "Refreshing a saved session preserves a temporarily missing program")
    space.window_session.resume(owner)
    var until := Time.get_ticks_msec() + 16000
    while Time.get_ticks_msec() < until:
        var live: Array = space.windows_at(owner).filter(func(info): return info.state == "live")
        if live.any(func(info): return info.kind == reef): break
        await process_frame
    var restored: Array = space.windows_at(owner)
    check(restored.any(func(info): return info.kind == reef and info.state == "live")
        and not restored.any(func(info): return info.kind == kind),
        "Resume skips the missing program and reopens the installed X11 calculator")
    check(space.window_session.saved_app(owner,kind,0), "A successful resume preserves the missing entry for later")
