extends "res://qa/ui_test.gd"
var browser
var url
var directory
func page(label:String,timeout:=12000):
    var deadline=Time.get_ticks_msec()+timeout
    while Time.get_ticks_msec()<deadline:
        var state=browser.command("status")
        var t=browser.active_tab()
        if t and label in t.title and not t.loading:return true
        await create_timer(.066).timeout
    printerr("Didn't load ",label," current state ",browser.active_tab())
    return false
func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    if args[0]=="ui":
        await first()
    else:
        await restored()
    await done()

func first():
    game.open("browser")
    await capture("startpage")
    check(browser.empty,"Browser opens start page")
    browser.navigate(url+"/start")
    check(await page("Open a tool"),"Loaded native search and popup fixture")
    browser.perform("find")
    browser.find_text.text="sunset"
    browser._run_find()
    await create_timer(.4).timeout
    check(browser.state.find[1]==2,"Native find on page reports both text occurrences   "+str(browser.state.find))
    browser._case_find()
    await create_timer(.31).timeout
    check(browser.state.find[1]==1,"Case-sensitive search")
    browser.perform("hide")
    check(game.mode=="browser" and not browser.find_bar.visible,"Esc closes Find without leaving the browser")
    browser.perform("theater")
    check(browser.last_bounds.position==Vector2i.ZERO and browser.last_bounds.size==root.size,"Web theater uses full client area")
    browser.perform("hide")
    check(browser.last_bounds.position.y>0 and game.mode=="browser","Leave theater")
    browser.command("qa_click")
    check(await page("Child window",3200),"User-initiated popup opens a linked tab")
    check(await page("Callback returned",3700),"Child passes message to the opener and closes")
    if browser.state.tabs.size()>1:browser.close_tab(int(browser.state.current))
    browser.address.text=url+"/cookie"
    browser.address.text_submitted.emit(browser.address.text)
    check(await page("Signed in"),"Omnibox navigation in game")
    print("Browser area ",browser.last_bounds,", window ",root.size)
    var scale:Vector2=Vector2(root.size)/root.get_visible_rect().size
    var web_top=roundi(browser.bar.get_global_rect().end.y*scale.y)
    check(web_top==roundi(108.*scale.y) and browser.last_bounds.position==Vector2i(0,web_top) and browser.last_bounds.end==root.size,"Website fills the viewport below browser controls")
    browser.perform("pin")
    check(db.profiles.stars.size()==1,"Save favorite")
    browser.panel("favorites")
    browser._rename_favorite(0)
    browser.edit_favorite.text="Shore ledger"
    browser.bookmarks.edit_collection.text="Research / Tides"
    browser._rename_save()
    browser.panel("")
    check(db.profiles.stars[0].title=="Shore ledger","Rename a favorite")
    browser.focus_address()
    browser.address.text="shore"
    browser.address.text_changed.emit("shore")
    await process_frame
    check(browser.hints.showing() and browser.hints.results.size()==1,"Address suggestions find a saved page by name")
    await keyboard(KEY_DOWN)
    check(browser.address.text==url+"/cookie","Keyboard highlights a matched address")
    await keyboard(KEY_ESCAPE)
    check(browser.address.text=="shore" and game.mode=="browser","Escape returns to query text")
    browser.panel("prefs")
    browser._provider("Bing")
    browser._toggle_hints()
    check(db.profiles.provider=="Bing" and not db.profiles.suggestions,"Set default search and private suggestions preference")
    browser._toggle_hints()
    browser.panel("")
    browser.address.release_focus()
    await keyboard(KEY_B,true,true)
    var strip_bottom=roundi(browser.bookmarks.strip.get_global_rect().end.y*scale.y)
    check(browser.bookmarks.strip.visible and strip_bottom>web_top and browser.last_bounds.position.y==strip_bottom,"Favorites bar reserves space above WebView")
    browser.perform("larger")
    await create_timer(.36).timeout
    check(is_equal_approx(browser.active_tab().zoom,1.1) and db.profiles.zooms.size()==1,"Zoom remembered by origin")
    browser.perform("new")
    browser.navigate(url+"/movie")
    check(await page("main"),"New tab plays video")
    check(is_equal_approx(browser.active_tab().zoom,1.1),"Second tab at the same origin inherits the preferred text size")
    var movie=int(browser.active_tab().id)
    browser.tab_tools.move(1,0)
    check(int(browser.state.tabs[0].id)==movie and int(browser.active_tab().id)==movie,"Reorder retains the playing view")
    browser.tab_tools.pin(1)
    check(browser.state.tabs[0].pinned and int(browser.state.tabs[1].id)==movie,"Pin to the left of playing content")
    browser.perform("tabs")
    await process_frame
    browser.tab_tools._matches("signed")
    var match_list:Array=browser.tab_tools.matches
    check(match_list.size()==1 and match_list[0].index==0 and match_list[0].id==int(browser.state.tabs[0].id) and match_list[0].corner==db.active,"Search the current corner's tabs")
    browser.panel("favorites")
    await create_timer(.45).timeout
    check(browser.tab_tools.icons.size()>0,"WebView favicon delivered to tab strip")
    check(await preload("res://qa/native_shot.gd").save(game,browser,"browser.png",OUT+"browser_chrome.png"),"Native website matches the browser viewport")
    var first_chip_id:int=browser.tabs_ui.back().button.get_instance_id()
    await create_timer(.35).timeout
    check(first_chip_id==browser.tabs_ui.back().button.get_instance_id(),"Changing page titles preserve the tab buttons")
    var rail_left=roundi(browser.rail.get_global_rect().position.x*scale.x)
    check(browser.state.tabs.size()==2 and browser.rail.visible and browser.last_bounds.end.x==rail_left and rail_left==roundi((root.get_visible_rect().size.x-389.)*scale.x),"Favorites panel reflows native page")
    browser.panel("")
    game.modules.screens.send_to_desks("browser")
    for i in 80:
        if not game.modules.screens.pending:break
        await create_timer(.05).timeout
    check(game.stage.screen_source.has("shore") and game.stage.screen_source.has("cove") and not game.stage.screen_source.has("writing"),"User requested still only on computers assigned to this project")
    browser.popout()
    check(browser.has_popout() and browser.state.tabs.size()==1,"Live PiP from browser UI")
    game.close_all()
    game.stage.arrive("bay",Vector2(2.25,4.03),PI,false)
    game.stage.zoom=3.45;game.stage.pitch=21.
    await capture("desk_still")
    game.modules.screens.clear("studio")
    check(not game.stage.screen_source.has("shore") and game.stage.nodes.shore.get_node("Screen").material_override==null,"Erase shared still")
    db.active="paper"
    game.open("browser",{"url":url+"/other"})
    check(await page("Other corner"),"Second corner opens different workspace")
    await create_timer(.45).timeout
    var first_time:String=browser.command("status").pip.title
    await create_timer(.60).timeout
    var second_time:String=browser.command("status").pip.title
    check("pip" in first_time and second_time.get_slice(" ",3).to_float()>first_time.get_slice(" ",3).to_float(),"Browser PiP still playing across projects")
    browser.restore_popup()
    game.close_all()
    db.active="studio"
    game.open("browser")
    check(await page("main") and browser.state.tabs.size()==2,"Restored the right workspace and reattached playing tab")
    browser.pin_to_island()
    var found=""
    for item in db.inside("bag"):
        if item.get("url","")==url+"/movie":found=item.id
    check(not found.is_empty(),"Save the page as a physical link")
    browser.navigate(url+"/download",true)
    await create_timer(1.5).timeout
    var downloaded=false
    for o in db.inside("bag"):
        if o.name=="Postcard.txt":downloaded=true
    check(downloaded,"Browser download arrives as a document")
    check(browser.state.tabs.size()==2 and browser.active_tab().url==url+"/movie","Attachment tab closes itself and returns to the playing page")
    browser.perform("close")
    check(browser.state.tabs.size()==1,"Close movie tab")
    game.close_all()
    db.remember()
    check(db.profiles.sessions.studio.urls.size()==1,"Active session written to disk")
func restored():
    game.open("browser")
    check(db.profiles.stars.size()==1 and db.profiles.stars[0].url==url+"/cookie","Favorite remains after restart")
    check(db.profiles.stars[0].title=="Shore ledger" and db.profiles.provider=="Bing","Provider and renamed favorite persisted")
    check(await page("Signed in"),"Browser session resumes after restart")
    check(browser.state.tabs[0].pinned,"Pinned tab survives restart")
    check(browser.bookmarks.strip.visible and db.profiles.stars[0].folder=="Research / Tides","Favorite collection and bar survive restart")
    check(is_equal_approx(browser.active_tab().zoom,1.1),"Browser zoom survives restart")
    browser.navigate(url+"/return",false)
    check(await page("Welcome back"),"Persistent site profile")
    game.close_all()
    db.active="paper"
    game.open("browser")
    check(await page("Other corner"),"Second session resumes independently")
    browser.perform("history")
    check(db.profiles.visits.size()>0 and browser.side=="history","History query")
    browser._clear_data()
    for i in 90:
        if not browser.state.get("clearing",false):break
        await create_timer(.05).timeout
    browser.navigate(url+"/return")
    check(await page("No cookie"),"Clear site data signs out across corners")
    check(db.profiles.zooms.is_empty() and is_equal_approx(browser.active_tab().zoom,1.),"Clear data removes site zoom preferences")
    check(db.profiles.stars.size()==1 and not db.profiles.deliveries,"Clear keeps favorites and clears downloads list")
    game.close_all()

