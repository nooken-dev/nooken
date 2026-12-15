extends "res://qa/apps_test.gd"
var tools
var image_tag:=""

func settle(seconds:=.29):
    await create_timer(seconds).timeout
    await RenderingServer.frame_post_draw

func seed_deck(first:int)->Dictionary:
    var data={"current":1,"pins":1,"urls":[],"titles":[]}
    for n in range(first,first+3):
        data.urls.append(url+"/doc/"+str(n))
        data.titles.append("Saved tab "+str(n))
    return data

func find_tab(text:String):
    if browser.side!="tabs":browser.panel("tabs")
    await settle()
    if not tools.all_corners:
        await click(tools.scope)
        await settle()
    tools.query.text=text
    tools.query.text_changed.emit(text)
    await settle(.19)

func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1]
    url=args[2]
    image_tag="_small" if root.size.x<=1100 else ""
    await boot(directory)
    browser=game.modules.browser
    tools=browser.tab_tools
    if args[0]=="transfer-again":
        check(db.active=="paper","Remember the receiving project")
        check(db.profiles.sessions.studio.urls.size()==3 and db.profiles.sessions.paper.urls.size()==4,"Save both projects across restart")
        check(url+"/draft" not in db.profiles.sessions.studio.urls,"No duplicate left behind")
        game.open("browser")
        check(await page("Pier notebook · 2"),"Reload just the moved page after restart")
        var tab:Dictionary=browser.active_tab()
        check(tab.muted and tab.pinned and browser.state.current==1,"Restored pin, mute and selection")
        check(browser.state.tabs[0].pending and browser.state.tabs[3].pending,"Neighbor tabs remain asleep")
        await done()
        return
    db.profiles.sessions={"studio":seed_deck(31),"paper":seed_deck(21)}
    game.open("browser")
    check(await page("Document 32 · Request 1"),"Open only the starting page in the first corner")
    await find_tab("Saved tab 22")
    check(tools.matches.size()==1 and tools.matches[0].corner=="paper" and not tools.matches[0].has("id"),"Search a corner that has never opened without making network requests")
    await click(tools.hits[0])
    await settle()
    check(db.active=="paper" and await page("Document 22 · Request 2"),"Follow one search result directly")
    await find_tab("Document 32")
    check(tools.matches.size()==1 and tools.matches[0].corner=="studio","Find a live tab in an inactive corner")
    tools.query.text_submitted.emit("Document 32")
    await settle()
    check(db.active=="studio" and "Document 32" in browser.active_tab().title,"Enter switches the workspace and focuses the right tab")
    browser.navigate(url+"/draft",true)
    check(await page("Pier notebook · 1"),"Open a real editable page")
    browser.command("qa_click")
    check(await page("Unsaved draft · 1"),"Leave a live, unsaved form value in the tab")
    var id:int=int(browser.active_tab().id)
    tools.pin(int(browser.state.current))
    browser.toggle_sound(id)
    await settle()
    check(browser.active_tab().muted and browser.active_tab().pinned,"Pin and mute before moving")
    await hit(browser.tabs_ui[int(browser.state.current)].button.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
    await settle()
    check(browser.side=="tab","Open the physical tab context menu")
    var transfer:Button
    for label in browser.rail.find_children("*","Label",true,false):
        if label.text=="Move to corner":transfer=label.get_parent().get_parent()
    check(is_instance_valid(transfer),"Find the project move action")
    if not transfer:
        await done()
        return
    transfer.get_parent().get_parent().ensure_control_visible(transfer)
    await settle()
    await click(transfer)
    await settle()
    check(browser.side=="move_tab" and tools.target_buttons.has("paper"),"Show the other work corner")
    check(await preload("res://qa/native_shot.gd").save(game,browser,"browser.png",OUT+"move_tab"+image_tag+".png"),"Capture tab move and real page")
    if not tools.target_buttons.has("paper"):
        await done()
        return
    await click(tools.target_buttons.paper)
    await settle()
    var moved:Dictionary=browser.active_tab()
    check(game.mode=="browser" and db.active=="paper" and browser.current_workspace=="paper","Follow the page to Field Notes")
    check(moved.id==id and moved.title=="Unsaved draft · 1","The same WebView stays alive")
    check(moved.muted and moved.pinned and int(browser.state.current)==1,"Use the new project’s pinned boundary")
    check(db.profiles.sessions.studio.urls.size()==3 and db.profiles.sessions.paper.urls.size()==4,"Persist the transfer in both projects")
    check(browser.state.tabs[2].title=="Document 22 · Request 2","Preserve the page that was already there")
    await find_tab("")
    check(tools.matches.size()==7 and tools.matches.filter(func(hit):return hit.url==url+"/draft").size()==1,"Moved page occurs once across all projects")
    check(await preload("res://qa/native_shot.gd").save(game,browser,"browser.png",OUT+"other_tabs"+image_tag+".png"),"Capture the cross-project tab finder")
    browser.panel("")
    await settle()
    browser.command("qa_click")
    check(await page("Sent from draft · 1"),"The receiving project can use the unsaved page state")
    var end=Time.get_ticks_msec()+6000
    while Time.get_ticks_msec()<end and (not db.profiles.deliveries or not db.objects.has(db.profiles.deliveries[0].id)):
        await settle(.08)
    var downloads:Array=db.profiles.deliveries
    check(downloads.size()==1 and downloads[0].workspace=="paper" and db.objects.has(downloads[0].id),"New downloads follow the tab to its receiving project")
    game.close_all()
    await done()

