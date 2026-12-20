extends "res://qa/ui_test.gd"
const Native=preload("res://qa/native_shot.gd")
var browser
func page(host:String,timeout:=18000)->bool:
    var deadline=Time.get_ticks_msec()+timeout
    while Time.get_ticks_msec()<deadline:
        var active=browser.active_tab()
        if active and host in active.url and active.title!="Opening…" and not active.loading:
            print("Loaded ",active.title.left(84))
            return true
        await create_timer(.16).timeout
    return false

func exercise():
    await boot()
    browser=game.modules.browser
    var url="https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Math/cos"
    game.open("browser",{"url":url})
    check(await page("developer.mozilla.org"),"Web documentation loaded")
    var chat=game.modules.studio.prompt.desk
    await click(browser.agent)
    await create_timer(.35).timeout
    var right := preload("res://ui/paint.gd").pixel_rect(chat.panel)
    check(chat.active("browser") and not browser.last_bounds.intersects(right),"Chat fits beside a live site")
    await click(chat.quote)
    await create_timer(.33).timeout
    var prompt=game.modules.studio.prompt
    check(prompt.files.chips.has("@web") and not game.service.running_id,"Review a source before sending anything")
    await click(chat.shut)
    browser.perform("pin")
    browser.perform("favorites")
    check(browser.rail.visible,"Open Favorites beside the current page")
    browser.panel("")
    browser._page_prompt()
    await create_timer(.3).timeout
    check(game.mode=="codex" and prompt.files.expand("studio").extra.contains("developer.mozilla.org"),"Research is available in the prompt draft")
    check(not browser.state.visible,"The browser hides while chat is open")
    game.back()
    await create_timer(.48).timeout
    check(browser.state.tabs.size()==1 and browser.active_tab().url==url,"Back returns to the same tab")
    check(await Native.save(game,browser,"browser.png",OUT+"webdoc.png"),"Capture live documentation in browser")
    game.close_all()
    check(not browser.state.visible,"Back to the island without a lingering child window")
    await done()
