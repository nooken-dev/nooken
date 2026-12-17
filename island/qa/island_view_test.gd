extends "res://qa/editor_test.gd"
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
    desk=game.modules.editor
    if args[0]=="seat-again":
        game.open("editor")
        await pause(.58)
        check(fits(desk),"Work corner remembers island view across restart")
        check(not mirrors.mirroring() and not stage.screen_source.has("shore"),"Never relaunch a private mirror")
        game.modules.studio.activate("paper","editor")
        await pause()
        check(not island.showing and desk.last_bounds.size==Vector2i(root.size.x,desk.last_bounds.size.y),"Preference is separate in another corner")
        await done()
        return
    var heading=stage.orbit
    var distance=stage.zoom
    save("tidal-clock.ts","// Local tide clock · sample data\nconst period = 12.42\n\nexport function heightAt(hour: number) {\n  const radians = hour * 2 * Math.PI / period\n  return Math.round(100 * Math.cos(radians))\n}\n\nexport function tideChart() {\n  return Array.from({ length: 24 }, (_, hour) => ({\n    hour,\n    level: heightAt(hour)\n  }))\n}\n")
    save("watch.md","## Second file")
    game.open("editor",{"relative":"tidal-clock.ts"})
    check(await until(READY,8000)==true and await until("ed?.getValue().includes('const period')")==true,"Load a real file in Workbench")
    check(not island.showing and desk.last_bounds.position.x==0,"No GPU panel requested by default")
    await click(island.toggle_button)
    await pause(.65)
    check(fits(desk),"Island fits beside native editor")
    if not island.showing:await done();return
    check(island.view.world_3d==root.world_3d and island.view.size.x>200,"One continuous 3D world")
    await Native.save(game,desk,"workbench.png",OUT+"island_look.png")
    check(island.active_desk=="shore" and island.seat=="shore_seat","Closest workstation found for this corner")
    await click(island.seat_button)
    await wait_for_walk()
    await pause(.68)
    check(stage.sit=="shore_seat" and stage.desk_keys=="shore_keys","Work from the seat with actual keyboard")
    await click(island.mirror)
    var arrived=await wait_for(func():return mirrors.frames>=2 and stage.screen_source.has("shore"),10000)
    check(arrived,"Two fresh editor previews arrive on the active monitor")
    check(not stage.screen_source.has("inside_pc") and mirrors.shots.is_empty(),"No broad snapshot of other monitors")
    await pause()
    check(await Native.save(game,desk,"workbench.png",OUT+("island_compact.png" if root.size.x<1200 else "island_editor.png")),"Capture island and working editor")
    var camera=island.camera
    var pc=stage.boxes.shore.center
    var p=camera.unproject_position(pc)*island.picture.size/Vector2(island.view.size)
    check(island._pick(p)=="shore","Projection maps back to actual computer")
    await js("$s('#find-file').click()")
    await until("!!$s('dialog[open] #query')")
    await js("($s('#query').value='watch',$s('#query').dispatchEvent(new Event('input')))")
    var found=await until("!!$s('#choices .choice[title=\"watch.md\"]')")
    if found:await js("$s('#choices .choice[title=\"watch.md\"]').click()")
    check(found and await wait_for(func():return not mirrors.mirroring() and not stage.screen_source.has("shore")),"Switching files ends the live mirror")
    await click(desk.agent)
    await pause()
    check(game.modules.studio.prompt.desk.active("editor") and not island.showing,"Codex has priority at narrow widths")
    await click(game.modules.studio.prompt.desk.shut)
    await pause()
    check(fits(desk) and not mirrors.mirroring(),"Return to the island view without resuming capture")
    game.open("browser",{"url":base+"/doc/67"})
    check(await wait_for(loaded),"Open a live web page")
    check(fits(browser),"Island stays alongside the browser")
    if not island.showing:await done();return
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

