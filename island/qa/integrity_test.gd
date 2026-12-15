extends "res://qa/site_test.gd"
## Switch work corners while a single-page site changes its floating URL.
## No account, external network, private files or user interaction needed.
func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    if args[0]=="integrity-again":
        check(db.profiles.sessions.studio.urls==[url+"/floating#chapter2"],"Save a floating site’s changed address across projects")
        game.modules.studio.activate("studio","browser")
        check(await page("Restored #chapter2") and browser.active_tab().muted,"Restore the exact location and mute state after restart")
        await done()
        return
    game.open("browser",{"url":url+"/doc/1"})
    check(await page("Document 1"),"Open one local site")
    for n in [2,3,4]:
        browser.navigate(url+"/doc/"+str(n),true)
        if not await page("Document "+str(n)):check(false,"Open test documents");await done();return
    await pause()
    browser.focus_address()
    var key=InputEventKey.new()
    key.keycode=KEY_2
    key.unicode=64
    key.ctrl_pressed=true
    key.alt_pressed=true
    key.pressed=true
    check(not browser.shortcut(key) and browser.state.current==3,"AltGr text input belongs to the field")
    browser.address.text="draft query"
    await keyboard(KEY_TAB,true)
    await pause()
    check(browser.state.current==0 and not browser.address.has_focus() and browser.address.text==url+"/doc/1","Ctrl+Tab wraps from the address field and shows the right address")
    browser.perform("find")
    await keyboard(KEY_TAB,true,true)
    await pause()
    check(browser.state.current==3 and not browser.find_bar.visible and browser.address.text==url+"/doc/4","Reverse switch clears stale find focus")
    var third=int(browser.state.tabs[2].id)
    var fourth=int(browser.state.tabs[3].id)
    await hit(browser.tabs_ui[2].button.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
    await pause()
    check(browser.side=="tab" and browser.tab_tools.menu_id==third,"Open a tab’s own menu")
    if browser.side!="tab":await done();return
    await hit(browser.tabs_ui[0].button.get_global_rect().get_center(),MOUSE_BUTTON_MIDDLE)
    await pause()
    check(browser.state.tabs.size()==3,"Middle-click closes a preceding tab")
    var closer=browser.rail.find_child("CloseMenuTab",true,false)
    if not closer:check(false,"Still in the same menu");await done();return
    closer.get_parent().get_parent().ensure_control_visible(closer)
    await pause()
    await click(closer)
    await pause()
    check(browser.tab_tools.find_tab({"id":third})<0 and browser.tab_tools.find_tab({"id":fourth})==1 and browser.state.tabs.size()==2,"Close still targets the intended page after the list shifts")
    var test_deck={"current":2,"tabs":[]}
    for address in [url+"/doc/1","about:blank",url+"/doc/2",url+"/doc/3"]:
        test_deck.tabs.append({"url":address,"title":address})
    browser._store_deck("studio",test_deck)
    check(db.profiles.sessions.studio.current==1,"An omitted popup leaves the intended page selected")
    browser._record()
    if failures:await done();return
    browser.close_tab(0)
    browser.navigate(url+"/floating")
    check(await page("Floating journal"),"Create one single-page app")
    await pause()
    browser.popout()
    await pause()
    check(browser.has_popout() and not browser.state.tabs,"Only page in this corner is floating")
    if not browser.has_popout():await done();return
    game.modules.studio.activate("paper","browser",{"url":url+"/depart"})
    check(await page("Working elsewhere"),"Move to another desk")
    browser.toggle_sound(fourth)
    check(await until(func():return browser.state.pip and browser.state.pip.url.ends_with("#chapter2"),5500),"Poll a floating page’s single-page navigation")
    check(browser.state.pip.muted,"Mute the floating page from its native control")
    await done()

