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
    browser.perform("pin")
    browser.perform("favorites")
    check(browser.rail.visible,"Open Favorites beside the current page")
    browser.panel("")
    check(await Native.save(game,browser,"browser.png",OUT+"webdoc.png"),"Capture live documentation in browser")
    game.close_all()
    check(not browser.state.visible,"Back to the island without a lingering child window")
    await done()
