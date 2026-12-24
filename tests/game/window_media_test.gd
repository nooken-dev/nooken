extends "res://qa/ui_test.gd"
const Layout=preload("res://runtime/window_layout.gd")


func rect(win: Window) -> Rect2i:
    return Rect2i(win.position, win.size)


func accessible(win: Window) -> bool:
    var work:=DisplayServer.screen_get_usable_rect(win.current_screen)
    return work.encloses(Rect2i(win.get_position_with_decorations(), win.get_size_with_decorations()))


func exercise():
    var args := OS.get_cmdline_user_args()
    var again := args.size()==2 and args[0]=="--restore"
    await boot(args[1] if again else "")
    var media=game.modules.media
    var profile: String = db.root.path_join("checks.save")
    var expected: Dictionary={}
    if again:
        var old:=FileAccess.open(profile, FileAccess.READ)
        if old:
            expected=old.get_var(false)
            old.close()
        check(expected.has("windows") and db.settings.has("window_layout") and db.settings.window_layout.keys().size()==3,"Cold boot reads the positions in an older save")
        if failures:await done();return
    else:
        var screen := root.current_screen
        db.settings.window_layout={Layout.MAIN:[screen,.98,.94,1034,676,false],
            Layout.FILM:[screen,.99,.96,490,307,false], "web":[screen,.86,.92,565,328,false]}
    game.windows.setup(root,db.settings,false)
    await create_timer(.29).timeout
    check(accessible(root) and root.size.x<=1034 and root.size.y<=676,"Main window fits the current display")
    if again:check(expected.windows==rect(root),"Reopen at the saved work area")
    else:
        root.position-=Vector2i(21,12)
        await process_frame
        expected.windows=rect(root)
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
    check(Layout.valid(db.prefs("settings").window_layout[Layout.FILM]), "Local playback placement persists to the isolated save")
    print("WINDOW_MEDIA_PROFILE ", db.root)
    await done()
