extends "res://qa/workflow_test.gd"
func second(label:String)->bool:
    var deadline=Time.get_ticks_msec()+13000
    while Time.get_ticks_msec()<deadline:
        browser.command("status")
        var c=browser.compare
        var index=c.index(c.target)
        if index==-1:return false
        var tab=browser.state.tabs[index]
        if label in tab.url and tab.title!="Opening…" and not tab.loading:return true
        await create_timer(.13).timeout
    return false

func exercise():
    await boot()
    browser=game.modules.browser
    desk=game.modules.editor
    var right=browser.compare
    var first="https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Math/cos"
    var next="https://threejs.org/docs/#api/en/math/Vector3"
    var visit="https://example.org/"
    var host_one="developer.mozilla.org"
    var host_two="threejs.org"
    var host_three="example.org"
    # Accept the browser fixture arguments for offline reproduction.
    var args=OS.get_cmdline_user_args()
    if args and args[0]=="compare":
        if args.size()!=3 or not args[2].begins_with("http://127.0.0.1:"):
            check(false,"Supply an isolated local comparison fixture")
            await done()
            return
        host_one="/doc/1"
        host_two="/doc/2"
        host_three="/doc/3"
        first=args[2]+host_one
        next=args[2]+host_two
        visit=args[2]+host_three
    game.open("browser",{"url":first})
    if not await page(host_one):
        check(false,"Load first page")
        await done()
        return
    var a=int(browser.active_tab().id)
    browser.navigate(next,true)
    check(await page(host_two),"Load second page")
    var main=int(browser.active_tab().id)
    await keyboard(KEY_S,true,true)
    await create_timer(.79).timeout
    check(right.active() and right.target==a and browser.state.get("reference",{}).id==a,"Compare the last two live tabs")
    check(browser.last_bounds.end.x<right.last_bounds.position.x and right.last_bounds.end==root.size,"Native pages fit without overlapping")
    check(await Native.save(game,browser,"browser.png",OUT+"compare.png"),"Capture both web pages")
    browser._move_split(.54)
    await create_timer(.42).timeout
    check(browser.last_bounds.size.x>root.size.x*.51 and not browser.last_bounds.intersects(right.last_bounds),"Resizing pages")
    right.key("address")
    await keyboard(KEY_L,true)
    check(right.address.has_focus(),"Ctrl+L stays in the right address bar")
    right.key("address")
    await keyboard(KEY_M,true)
    check(browser.state.tabs[right.index(a)].muted and not browser.active_tab().muted,"The right address bar mutes only its own page")
    await keyboard(KEY_M,true)
    right.navigate(visit)
    check(await second(host_three),"Separate address box navigates the right page")
    check(int(browser.active_tab().id)==main and browser.active_tab().url.contains(host_two),"Main tab stays put")
    right.key("address")
    var back=InputEventKey.new()
    back.keycode=KEY_LEFT
    back.alt_pressed=true
    back.pressed=true
    browser.shortcut(back)
    check(await second(host_one),"Alt+Left in the right address bar goes back independently")
    await create_timer(.2).timeout
    check(not right.address.has_focus() and host_one in right.address.text,"History navigation restores focus and the actual reference address")
    right.swap()
    await create_timer(.46).timeout
    check(int(browser.active_tab().id)==a and right.target==main and int(browser.state.reference.id)==main,"Swap without reloading")
    browser.tab_tools.move(1,0)
    await create_timer(.32).timeout
    check(right.target==main and db.project().resume.reference==0,"Pinned reference survives tab movement")
    browser.panel("favorites")
    check(not browser.state.reference and not right.top.visible,"Reference yields space to Favorites")
    browser.panel("")
    check(browser.state.reference and right.target==main,"Recover reference")
    browser.perform("theater")
    check(not browser.state.reference and browser.last_bounds.size==root.size,"One page in theater")
    browser.perform("hide")
    check(browser.state.reference!=null,"Exit theater back to comparison")
    game.open("codex")
    check(browser.state.reference==null and not browser.state.visible,"Hide both web pages for Codex")
    game.back()
    await create_timer(.36).timeout
    check(right.target==main and browser.state.reference!=null,"Back to the same comparison")
    game.close_all()
    await keyboard(KEY_SPACE,true)
    await create_timer(.34).timeout
    check(right.target==main and browser.state.reference!=null and browser.state.tabs.size()==2,"Work corner resumes at the comparison")
    browser.toggle_split()
    check(not right.active() and not browser.state.reference and desk.paired,"Switch reference to code editor")
    right.start()
    check(not desk.paired and right.active() and not browser.paired,"Switch editor to reference")
    var kept=int(browser.active_tab().id)
    right.key("address")
    await keyboard(KEY_W,true)
    await create_timer(.4).timeout
    check(int(browser.active_tab().get("id",-1))==kept,"Ctrl+W in the reference address leaves the main document intact")
    check(browser.state.tabs.size()==1 and not right.active() and browser.state.reference==null and browser.last_bounds.end==root.size,"Closing one side expands the other")
    browser.close_tab(right.index(right.target))
    check(browser.active_tab().get("id")==kept,"A second close for a vanished reference never falls back to the active page")
    await done()
