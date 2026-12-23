extends "res://qa/apps_test.gd"
## Only run through test-browser.mjs --windows. Activate the normal placement
## logic inside a private profile and use the loopback movie from the fixture.
const Layout=preload("res://runtime/window_layout.gd")


func rect(win: Window) -> Rect2i:
    return Rect2i(win.position, win.size)


func accessible(win: Window) -> bool:
    var work:=DisplayServer.screen_get_usable_rect(win.current_screen)
    return work.encloses(Rect2i(win.get_position_with_decorations(), win.get_size_with_decorations()))


func exercise():
    var params := OS.get_cmdline_user_args()
    if params.size()!=3 or not params[2].begins_with("http://127.0.0.1:"):
        printerr("FAIL Missing window fixture")
        quit(1)
        return
    var again := params[0]=="windows-again"
    directory=params[1]
    url=params[2]
    await boot(directory)
    browser=game.modules.browser
    var media=game.modules.media
    var profile:String=directory.path_join("checks.save")
    var expected: Dictionary={}
    if again:
        var old:=FileAccess.open(profile, FileAccess.READ)
        if old:
            expected=old.get_var(false)
            old.close()
        check(expected.has("windows") and db.settings.has("window_layout") and db.settings.window_layout.keys().size()==3,"Cold boot reads all three positions")
        if failures:await done();return
    else:
        var screen := root.current_screen
        db.settings.window_layout={Layout.MAIN:[screen,.98,.94,1034,676,false],
            Layout.FILM:[screen,.99,.96,490,307,false], Layout.WEB:[screen,.86,.92,565,328,false]}
    game.windows.setup(root,db.settings,false)
    await create_timer(.29).timeout
    check(accessible(root) and root.size.x<=1034 and root.size.y<=676,"Main window fits the current display")
    if again:check(expected.windows==rect(root),"Reopen at the saved work area")
    else:
        root.position-=Vector2i(21,12)
        await process_frame
        expected.windows=rect(root)
    game.open("browser",{"url":url+"/movie"})
    check(await page("Beach movie main"),"Movie loaded in a WebView2 tab")
    if failures:await done();return
    # Exercise the address-field path, where F11 used to toggle the game.
    var was:=root.mode
    await keyboard(KEY_F11)
    check(browser.browser_full and root.mode==was and not db.settings.get("fullscreen", false),"Web F11 stays local to the browser")
    await keyboard(KEY_F11)
    check(not browser.browser_full and root.mode==was,"Leaving theater preserves island window state")
    browser.popout()
    await create_timer(.38).timeout
    check(browser.has_popout() and accessible(browser.pip),"Web movie floats inside the display")
    if failures:await done();return
    if again:
        check(rect(browser.pip)==expected.web,"Web video uses its last rectangle")
    else:
        check(browser.pip.size==Vector2i(565,328),"Read a saved web player size")
        browser.pip.size=Vector2i(531,302)
        browser.pip.position-=Vector2i(23,25)
        await create_timer(.27).timeout
        expected.web=rect(browser.pip)
    browser.restore_popup()
    game.close_all()
    if not again: prepare_pockets(["gift_tape"])
    game.equip("gift_tape")
    game.use("telly")
    var until := Time.get_ticks_msec()+7200
    while (media.frame_count<4 or not media.ready()) and Time.get_ticks_msec()<until:await process_frame
    if not media.ready():print("Movie state ",media.player.get("state","?")," in ",game.mode," at ", media.frame_count)
    check(media.frame_count>=4 and media.ready(),"Game TV plays its own movie")
    if failures:await done();return
    media._floating()
    await create_timer(.39).timeout
    check(media.pip_visible and accessible(media.pip_window),"Local film floats inside the display")
    if failures:await done();return
    if again:
        check(rect(media.pip_window)==expected.film,"Local player uses a separate restored rectangle")
    else:
        check(media.pip_window.size==Vector2i(490,307),"Read a saved local player size")
        media.pip_window.size=Vector2i(425,281)
        media.pip_window.position-=Vector2i(35,20)
        await create_timer(.23).timeout
        expected.film=rect(media.pip_window)
    media._close_pip()
    media._eject()
    game.save()
    if not again:
        var log:=FileAccess.open(profile, FileAccess.WRITE)
        log.store_var(expected, false)
        log.close()
    check(Layout.valid(db.prefs("settings").window_layout[Layout.WEB]) and Layout.valid(db.prefs("settings").window_layout[Layout.FILM]), "Both popouts persist to the isolated save")
    await done()
