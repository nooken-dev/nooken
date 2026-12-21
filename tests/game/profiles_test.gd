extends "res://qa/site_test.gd"
## Same host, two WebView2 profiles. Cookies are HttpOnly so the test page
## observes only the name the server saw on each request, and its own storage.
var studio
var img_tag:=""
var view:=""

func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1]
    url=args[2]
    view=url+"/profiles/view"
    img_tag="_small" if root.size.x<=1100 else ""
    await boot(directory)
    browser=game.modules.browser
    studio=game.work_corners()
    site=browser.site_info
    if args[0]=="profiles-again":await verify_again()
    else:await separate()
    await done()

func separate():
    game.open("browser",{"url":url+"/profiles/studio"})
    check(await page("studio · empty · empty"),"Fresh shared sign-in")
    browser.navigate(view)
    check(await page("view · studio · studio"),"Shared cookies and storage work")
    browser.perform("larger")
    await pause()
    browser.favorite()
    check(browser.state.profile=="" and db.profiles.zooms.size()==1 and browser.saved_index(view)>=0,"Favorite and larger text in shared account")
    if not await inspect():return
    check(site.cookie_count==1,"Only one session cookie on test site")
    await click(site.controls.microphone.block)
    check(await until(func():return not site.changing and site.states.get("microphone","")=="block"),"Set one shared site permission")
    browser.panel("")
    game.open("corner_form",{"key":"studio"})
    await pause()
    check(studio.site_locked and studio.site_options.find_child("SeparateSites",true,false).disabled,"Open tabs protect the current sign-in")
    game.open("corner_form",{"key":"paper"})
    await pause()
    check(not studio.site_locked,"An unopened project can start with its own account")
    await click(studio.site_options.find_child("SeparateSites",true,false))
    await pause()
    check(studio.own_sites,"Select separate website sign-ins")
    await capture("signins"+img_tag)
    await click(studio.save_btn)
    await pause()
    check(browser.profile_for("paper")=="paper" and browser.profile_for("studio")=="","Only the target corner changed")
    if not browser.profile_for("paper"):return
    game.open_project("paper","browser",{"url":view})
    check(await page("view · empty · empty"),"Same origin starts signed out in Field Notes")
    await pause()
    check(browser.state.profile=="paper" and is_equal_approx(browser.active_tab().zoom,1.) and browser.activity.zooms.is_empty(),"Independent site zoom")
    check(not browser.activity.visits.any(func(v):return v.url.ends_with("/studio")) and browser.saved_index(view)>=0,"Separate history with a shared favorite")
    if not await inspect():return
    check(site.cookie_count==0 and site.states.is_empty(),"Site settings are independent")
    browser.panel("")
    browser.navigate(url+"/profiles/paper")
    check(await page("paper · empty · empty"),"Set the second site's session")
    browser.navigate(view)
    check(await page("view · paper · paper"),"Field Notes is signed in independently")
    browser.perform("smaller")
    await pause()
    check(is_equal_approx(browser.active_tab().zoom,.9) and db.profiles.corners.paper.zooms.size()==1,"Save the second account's text size")
    var tid=browser.active_tab().id
    var tools=browser.tab_tools
    tools.choose_corner(browser.active_tab())
    await pause()
    await click(tools.target_buttons.studio)
    await pause()
    var address=browser.rail.find_child("CopyAddress",true,false)
    check(browser.side=="copy_link" and address and address.text==view and db.active=="paper","A cross-account tab transfer shows the complete address first")
    if not address:return
    check(await preload("res://qa/native_shot.gd").save(game,browser,"browser.png",OUT+"account_link"+img_tag+".png"),"Capture link review with a separate sign-in")
    await click(browser.rail.find_child("CancelCopy",true,false))
    await pause()
    check(browser.side=="move_tab" and browser.active_tab().id==tid,"Cancel returns to the choices and leaves the page untouched")
    if browser.side!="move_tab":return
    await click(tools.target_buttons.studio)
    await pause()
    await click(browser.rail.find_child("CopyToProfile",true,false))
    await pause()
    check(db.active=="studio" and await page("view · studio · studio"),"Confirmed link opens in the destination account")
    check(browser.state.tabs.size()==2 and browser.active_tab().id!=tid and is_equal_approx(browser.active_tab().zoom,1.1),"New tab inherits the destination zoom")
    game.open_project("paper","browser")
    check(await page("view · paper · paper") and browser.active_tab().id==tid,"The first tab lives on in the original corner")
    await pause()

func verify_again():
    check(browser.profile_for("paper")=="paper" and not browser.can_change_profile("paper"),"Restored settings protect unopened tabs")
    if not browser.profile_for("paper"):return
    game.open_project("studio","browser")
    check(await page("view · studio · studio") and is_equal_approx(browser.active_tab().zoom,1.1),"Retain shared session and zoom across restarts")
    game.open_project("paper","browser")
    check(await page("view · paper · paper") and is_equal_approx(browser.active_tab().zoom,.9),"Retain separate session and zoom across restarts")
    browser._clear_data()
    game.open_project("studio","browser")
    check(await until(func():return not browser.state.clearing,8000),"Finish clearing another profile while browsing")
    await pause()
    check(db.profiles.corners.paper.zooms.is_empty() and db.profiles.zooms.size()==1 and browser.saved_index(view)>=0,"Late completion clears records only for the correct account")
    browser.navigate(view,true)
    check(await page("view · studio · studio"),"Shared account stays signed in after clearing data elsewhere")
    if await inspect():check(site.states.get("microphone","")=="block" and site.cookie_count==1,"Keep shared permissions")
    browser.panel("")
    game.open_project("paper","browser")
    browser.navigate(view,true)
    check(await page("view · empty · empty"),"Only the separate profile lost its cookie and storage")
    check(is_equal_approx(browser.active_tab().zoom,1.),"Separate zoom reset")

