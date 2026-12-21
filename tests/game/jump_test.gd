extends "res://qa/apps_test.gd"
var palette

func look_for(phrase:String):
    browser.perform("quick_find")
    await create_timer(.32).timeout
    check(game.mode=="quick_find" and palette.query.has_focus(),"Native shortcut opens Quick find above WebView")
    palette.query.text=phrase
    palette.query.text_changed.emit(phrase)
    await create_timer(.11).timeout
    check(palette.results.size()==1 and palette.results[0].type in ["star","tab"],"Unique web result for "+phrase)

func select():
    await keyboard(KEY_ENTER)
    await create_timer(.27).timeout
    check(game.mode=="browser" and not browser.empty,"Return directly to browsing")

func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    palette=game.modules.quick_find
    db.profiles.stars=[{"title":"Lighthouse bulletin","url":url+"/doc/90","folder":"Coast"}]
    db.profiles.sessions.paper={"urls":[url+"/doc/10",url+"/doc/20",url+"/doc/30"],
        "titles":["Dormant songbook","Dormant shells","Dormant tidechart"],"current":0,"pins":1}
    game.open("browser",{"url":url+"/doc/5"})
    check(await page("Document 5 · Request 1"),"Start in a live project")
    browser.new_home()
    await look_for("Dormant tidechart")
    await keyboard(KEY_ESCAPE)
    await create_timer(.32).timeout
    check(game.mode=="browser" and browser.empty and browser.state.tabs.size()==1,"Esc returns to the new tab without showing the page under it")
    await look_for("Dormant tidechart")
    await select()
    check(db.active=="paper" and await page("Document 30 · Request 2",4200),"Restore exactly the requested tab across work corners")
    check(browser.state.tabs.size()==3 and browser.state.tabs[0].pending and browser.state.tabs[1].pending,"A previous selection sleeps through the jump")
    await look_for("document /doc/5 seaside")
    await select()
    check(db.active=="studio" and await page("Document 5 · Request 1",2600),"Return to an already live tab without a new request")
    await look_for("coast bulletin")
    await select()
    check(db.active=="studio" and await page("Document 90 · Request 3",3500),"Favorites open in the current corner")
    check(browser.state.tabs.size()==2,"Keep the original page when opening a favorite")
    await look_for("document /doc/5 seaside")
    await click(palette.buttons[0])
    await create_timer(.24).timeout
    check(game.mode=="browser" and await page("Document 5 · Request 1",2100),"Click a result to switch to a tab by identity")
    await look_for("dormant shells")
    await select()
    check(db.active=="paper" and await page("Document 20 · Request 4",3100),"Open a different sleeping tab in a live corner")
    check(browser.state.tabs[0].pending and browser.state.tabs[0].pinned,"Keep pin and sleep state for the unused tab")
    await look_for("document /doc/90 seaside")
    await keyboard(KEY_ESCAPE)
    await create_timer(.26).timeout
    check(game.mode=="browser" and db.active=="paper" and await page("Document 20 · Request 4",2100),"Cancel in a live website leaves its document untouched")
    await done()

