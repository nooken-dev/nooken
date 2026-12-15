extends "res://qa/apps_test.gd"
## Two loopback origins and an ephemeral WebView profile. Tests only blocking
## and resetting. No request for a physical device is ever made.
var site
func until(fn:Callable,ms:=3200)->bool:
    var end=Time.get_ticks_msec()+ms
    while Time.get_ticks_msec()<end:
        if fn.call():return true
        await create_timer(.074).timeout
    return false
func pause(t:=.22):
    await create_timer(t).timeout
    await RenderingServer.frame_post_draw
func inspect()->bool:
    if browser.side:browser.panel("")
    await click(browser.lock)
    await pause()
    var ok=await until(func():return site.visible() and site.ready and site.cookie_count>=0)
    check(ok,"WebView2 returns current site data")
    if not ok:printerr("Site state side=",browser.side," ready=",site.ready," count=",site.cookie_count," url=",site.address," current=",browser.active_tab())
    return ok
func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    site=browser.site_info
    var second=url.replace("127.0.0.1","localhost")
    if args[0]=="sites-again":
        check(not browser.data.history_on and not browser.data.visits and not browser.data.closed,"Paused visits and closes stay out of history after restart")
        game.open("browser",{"url":url+"/return"})
        check(await page("Welcome back"),"Session cookie persists after restart")
        if not await inspect():await done();return
        check(site.states.get("microphone","")=="block","Block setting persists in this native profile")
        await click(site.controls.microphone["default"])
        check(await until(func():return not site.changing and site.states.get("microphone","default")=="default"),"Restore normal browser behavior")
        await pause()
        check(site.cookie_count==1,"Resetting permissions leaves the login intact")
        await click(site.cookie_btn)
        await pause()
        check(site.confirming=="remove" and site.prompt.visible,"Cookie removal requires confirmation")
        if site.confirming!="remove":await done();return
        await click(site.cancel_btn)
        await pause()
        check(not site.confirming and site.cookie_count==1,"Cancel has no effect")
        await click(site.cookie_btn)
        await pause()
        await click(site.apply_btn)
        check(await until(func():return not site.changing and site.cookie_count==0),"Windows removed the matching HttpOnly cookie")
        await pause()
        if not site.reload.visible:await done();return
        await click(site.reload)
        check(await page("No cookie"),"Actual request has no login cookie")
        browser.navigate(second+"/return",true)
        check(await page("Welcome back",6000),"The second website stays signed in")
        if await inspect():check(site.cookie_count==1 and not site.states,"The second site is independent")
        browser.panel("")
        var source=browser.active_tab().id
        var kept=browser.state.tabs[0].id
        browser._event.call_deferred({"cmd":"close","workspace":db.active,"source":source})
        browser._tab(0)
        await pause()
        check(browser.active_tab().get("id")==kept and browser.tab_tools.find_tab({"id":source})>=0,"A delayed shortcut never closes a newly selected page")
        await done()
        return
    await keyboard(KEY_L,true)
    await pause()
    check(game.mode=="browser" and browser.address.has_focus(),"Ctrl+L on the island keeps the address field focused on an empty start page")
    if game.mode!="browser":await done();return
    browser.navigate(second+"/cookie")
    check(await page("Signed in"),"Set first site cookie")
    browser.perform("theater")
    await keyboard(KEY_A,true,true)
    await pause()
    check(not browser.browser_full and browser.rail.visible and browser.tab_tools.query.has_focus(),"Search tabs exits theater and focuses a visible panel")
    if browser.browser_full:browser.perform("theater")
    browser.panel("")
    browser.navigate(url+"/cookie",true)
    check(await page("Signed in"),"Set second site cookie")
    if not await inspect():await done();return
    check(site.cookie_count==1 and site.states.is_empty(),"Show aggregate count and default states without cookie values")
    check(site.controls.size()==6 and site.controls.camera.allow.disabled,"No persistent device grants on plain HTTP")
    check(not JSON.stringify(browser.state).contains("check="),"Cookie values are absent from browser IPC")
    await click(site.controls.microphone.block)
    var changed=await until(func():return not site.changing and site.states.get("microphone","")=="block")
    check(changed,"A real profile rule blocks microphone access")
    await pause()
    check(site.reload.visible,"Show the optional reload action")
    check(await preload("res://qa/native_shot.gd").save(game,browser,"browser.png",OUT+"site_access.png"),"Capture the native site settings")
    var request={"operation":"remove","ticket":site.ticket,"source":site.source,"url":site.address,"confirm":true}
    await click(site.cookie_btn)
    await pause()
    check(site.confirming=="remove","Open a pending site confirmation")
    browser._tab(0)
    await pause()
    check(not site.visible() and browser.active_tab().url.begins_with(second),"An unrelated tab dismisses the pending action")
    var status:Dictionary=JSON.parse_string(db.native.web(browser.host,"site_control",JSON.stringify(request),browser.last_bounds))
    check(status.has("error"),"Native process rejects stale operations after navigation")
    if await inspect():
        check(site.states.get("microphone","default")=="default" and site.cookie_count==1,"Permissions and cookies stay scoped to the chosen origin")
    browser.panel("")
    browser.compare.start()
    var reference=browser.compare.target
    browser.close_tab(int(browser.state.current))
    await pause()
    check(not browser.compare.active() and browser.active_tab().get("id")==reference,"Closing the main tab expands its reference without replacing it")
    browser._erase_history()
    # Older profiles can have only recently closed entries.
    browser.activity.closed.append(url+"/other")
    browser.panel("history",true)
    await pause()
    var clear_history=browser.rail.find_child("ClearHistory",true,false)
    if clear_history:await click(clear_history)
    check(not browser.activity.closed,"Clear history reaches closed tabs even with no visits")
    if browser.activity.closed:browser._erase_history()
    browser._history_toggle()
    browser.panel("")
    browser.navigate(url+"/other",true)
    check(await page("Other corner"),"Open a page while history is paused")
    await pause()
    browser.navigate(url+"/return")
    check(await page("Welcome back"),"Navigate within the same paused tab")
    browser.focus_address()
    browser.address.text="unfinished query"
    var back=InputEventKey.new()
    back.keycode=KEY_LEFT
    back.alt_pressed=true
    back.pressed=true
    browser.shortcut(back)
    check(await page("Other corner"),"Alt+Left navigates from a focused address bar")
    await pause()
    check(not browser.address.has_focus() and browser.address.text==url+"/other","The address bar shows the actual page after keyboard Back")
    browser.close_tab(int(browser.state.current))
    await pause()
    check(not browser.activity.visits and not browser.activity.closed,"Pause history covers visits and recently closed pages")
    await done()
