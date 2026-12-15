extends "res://qa/apps_test.gd"
func fill_set(base:int,index:int)->Dictionary:
    var data={"urls":[],"titles":[],"pins":7,"current":index}
    for i in 120:
        data.urls.append(url+"/doc/"+str(base+i))
        data.titles.append("Saved tab "+str(base+i))
    return data

func count_live()->int:
    var count:=0
    for t in browser.state.tabs:
        if not t.pending:count+=1
    return count

func sleep_short():
    await create_timer(.38).timeout

func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    if args[0]=="tabs-again":
        check(db.profiles.sessions.studio.urls.size()==119 and db.profiles.sessions.paper.urls.size()==120,"No unvisited tabs were lost when saving")
        game.open("browser")
        check(await page("Document 40 · Request 6"),"Only the selected document requested on restart")
        check(count_live()==1,"One active native view out of 119 tabs")
        check(browser.state.tabs[7].muted and browser.state.tabs[7].pending,"Background mute persisted without waking the site")
        check(browser.state.tabs[1].title=="Saved tab 1" and browser.state.tabs[1].pinned,"Restore saved title and pin without contacting site")
        check(not browser.state.tabs.any(func(t):return t.title=="Saved tab 16"),"Closed sleeping tab stays closed")
        browser.new_home()
        browser.close_tab(int(browser.state.current))
        await sleep_short()
        check(browser.empty and count_live()==0,"Closing the last live page from New Tab leaves all other tabs asleep")
        await done()
        return
    db.profiles.sessions={"studio":fill_set(0,44),"paper":fill_set(120,57)}
    game.open("browser")
    check(await page("Document 44 · Request 1"),"Restore 120 tabs with one HTTP request")
    check(browser.state.tabs.size()==120 and count_live()==1,"Only one WebView2 controller is attached")
    check(browser.state.tabs[6].pinned and not browser.state.tabs[7].pinned,"Pinned boundary preserved")
    await sleep_short()
    browser.perform("escape")
    check(game.mode=="browser" and not browser.side,"Native Escape belongs to the website")
    await keyboard(KEY_M,true)
    await sleep_short()
    check(browser.active_tab().muted and browser.tabs_ui[44].audio.visible,"Ctrl M mutes the current tab")
    var active:Dictionary=browser.tabs_ui[44]
    check(browser.strip.get_global_rect().grow(1.).encloses(active.button.get_global_rect()),"Active tab is fully visible after restoring and muting")
    print("Tab strip ",browser.strip.get_global_rect()," scroll=",browser.strip.scroll_horizontal," button=",active.button.get_global_rect()," audio=",active.audio.get_global_rect())
    await click(active.audio)
    await sleep_short()
    check(not browser.active_tab().muted and not browser.tabs_ui[44].audio.visible,"Unmute via the tab icon")
    browser.toggle_sound(int(browser.state.tabs[7].id))
    check(browser.state.tabs[7].muted and count_live()==1 and not browser.active_tab().muted,"Mute another tab without loading it or switching focus")
    browser._clip("notes")
    var before=db.inside("bag").size()
    for i in 85:
        await create_timer(.056).timeout
        if db.inside("bag").size()>before:break
    var last:Dictionary=db.inside("bag").back()
    check(last.get("filename","").begins_with("Research - "),"Save web selection in pockets")
    if last.get("asset",""):
        var text=FileAccess.get_file_as_string(db.root.path_join("Objects").path_join(last.asset).path_join("content").path_join(last.filename))
        check("07:29" in text and url+"/doc/44" in text and "Private margin" not in text,"Notes include selected passage and its source URL only")
    browser._clip("board")
    await sleep_short()
    var cards:Array=db.project().get("board",{}).get("cards",[])
    check(cards.size()==1,"Pin the selected passage to this corner's research board")
    if cards:
        var card=cards[0]
        check(card.url==url+"/doc/44" and card.title=="Document 44 · Request 1" and card.quote=="The selected tide is at 07:29.","Board gets the exact selection, page title and source")
    browser._page_prompt()
    await sleep_short()
    var selected=game.modules.studio.prompt.files.expand("studio")
    check(game.mode=="codex" and "07:29" in selected.extra and not game.service.running_id,"Selected text enters an unsent draft")
    game.back()
    await sleep_short()
    browser._tab(109)
    check(await page("Document 109 · Request 2"),"Select a tab beyond the old live-view limit")
    browser.compare.start(110)
    await create_timer(.76).timeout
    check(count_live()==3 and "Request 3 · visible" in browser.state.tabs[110].title,"Compare two previously unloaded documents")
    browser.close_tab(16)
    await sleep_short()
    check("Document 109" in browser.active_tab().title and "Request 3 · visible" in browser.state.tabs[109].title,"Closing an earlier tab leaves both native pages visible")
    browser.compare.toggle()
    await sleep_short()
    check("Request 3 · hidden" in browser.state.tabs[109].title,"Closing compare hides the right page")
    check(browser.state.tabs.size()==119 and count_live()==3,"Closing a sleeping tab does not wake it")
    await keyboard(KEY_2,true,true)
    check(await page("Document 177 · Request 4"),"Open a separate 120-tab work corner")
    check(count_live()==1 and browser.state.tabs.size()==120,"New corner only instantiates one additional site")
    await keyboard(KEY_1,true,true)
    await sleep_short()
    check(count_live()==3 and "Document 109" in browser.active_tab().title,"Return to live research with no reload")
    browser._tab(39)
    check(await page("Document 40 · Request 5"),"Choose shifted tab index after close")
    browser.perform("tabs")
    await sleep_short()
    browser.tab_tools.query.text="Saved tab 99"
    browser.tab_tools.query.emit_signal("text_changed","Saved tab 99")
    check(browser.tab_tools.matches.size()==1,"Find unvisited pages by title")
    browser.panel("")
    game.close_all()
    await done()

