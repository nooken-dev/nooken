extends "res://qa/ui_test.gd"
const Native=preload("res://qa/native_shot.gd")
var stage
var island
var mirrors
var browser
var base
func pause(t:=.32):await create_timer(t).timeout
func wait_for(test:Callable,limit:=5200)->bool:
    var deadline=Time.get_ticks_msec()+limit
    while Time.get_ticks_msec()<deadline:
        if test.call():return true
        await pause(.074)
    return false
func fits(work)->bool:
    if not island.showing:return false
    var bounds=preload("res://ui/paint.gd").pixel_rect(island.panel)
    return bounds.size.x>=190 and bounds.end.y<=root.size.y and absi(bounds.end.x-work.last_bounds.position.x)<=1 and not bounds.intersects(work.last_bounds)
func loaded()->bool:
    return browser.active_tab().get("title","").begins_with("Document") and not browser.active_tab().get("loading",true)

func exercise():
    var args=OS.get_cmdline_user_args()
    base=args[2]
    await boot(args[1])
    stage=game.stage
    island=game.modules.island_view
    browser=game.modules.browser
    mirrors=game.modules.screens
    if args[0]=="seat-again":
        game.open("browser",{"url":base+"/doc/67"})
        await pause(.58)
        check(fits(browser),"Work corner remembers island view across restart")
        check(not mirrors.mirroring() and not stage.screen_source.has("shore"),"Never relaunch a private mirror")
        game.modules.studio.activate("paper","browser",{"url":base+"/doc/83"})
        await pause()
        check(not island.showing and browser.last_bounds.size==Vector2i(root.size.x,browser.last_bounds.size.y),"Preference is separate in another corner")
        await done()
        return
    var heading=stage.orbit
    var distance=stage.zoom
    game.open("browser",{"url":base+"/doc/67"})
    check(await wait_for(loaded),"Open a live web page")
    check(not island.showing,"The live island view is off by default")
    await click(island.toggle_button)
    await pause(.65)
    check(fits(browser),"Island fits alongside the browser")
    if not island.showing:await done();return
    check(island.view.world_3d==root.world_3d and island.view.size.x>200,"One continuous 3D world")
    check(island.active_desk=="shore" and island.seat=="shore_seat","Find the active workstation")
    await click(island.seat_button)
    await wait_for_walk()
    await pause(.68)
    check(stage.sit=="shore_seat" and stage.desk_keys=="shore_keys","Work from the seat with its desk keys")
    check(await Native.save(game,browser,"browser.png",OUT+"island_look.png"),"Capture the browser beside the island")
    browser.perform("favorites")
    await pause()
    check(browser.rail.visible and browser.last_bounds.size.x>620,"A panel leaves enough room for the website")
    browser.panel("")
    await pause()
    check(fits(browser),"Recover the view when panel closes")
    await click(island.mirror)
    check(await wait_for(func():return mirrors.frames>=1 and stage.screen_source.has("shore")),"Mirror the active web tab")
    browser.navigate(base+"/doc/83",true)
    await pause()
    check(not mirrors.mirroring() and not stage.screen_source.has("shore"),"Tab switch blanks mirror")
    await wait_for(loaded)
    browser.perform("compare")
    await pause()
    check(browser.compare.active() and not island.showing,"Use the full width to compare pages")
    browser.perform("compare")
    await pause()
    check(fits(browser),"Resume the island after comparison")
    browser.perform("theater")
    await pause()
    check(not island.showing and browser.last_bounds==Rect2i(Vector2i.ZERO,root.size),"Full screen covers the entire client area")
    browser.perform("theater")
    await pause()
    check(fits(browser),"Leaving full screen restores the world")
    if not island.showing:await done();return
    await click(island.toggle_button)
    await pause()
    check(not island.showing and browser.last_bounds.position.x==0 and browser.last_bounds.size.x==root.size.x,"Expand website back to full width")
    await click(island.toggle_button)
    await pause()
    if island.showing:await click(island.mirror)
    game.close_all()
    await pause(.45)
    check(not island.showing and not mirrors.mirroring() and not stage.screen_source.has("shore"),"Close during capture clears the last monitor texture")
    check(stage.work_view.is_empty() and is_equal_approx(heading,stage.orbit) and is_equal_approx(distance,stage.zoom),"Restore third-person framing after leaving the desk")
    await done()

