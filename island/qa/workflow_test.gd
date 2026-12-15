extends "res://qa/ui_test.gd"
const Native=preload("res://qa/native_shot.gd")
var browser
var desk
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
    desk=game.modules.editor
    game.use("gift_code")
    await create_timer(1.4).timeout
    var url="https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Math/cos"
    game.open("browser",{"url":url,"paired":true})
    check(await page("developer.mozilla.org"),"Web documentation loaded")
    await create_timer(.9).timeout
    check(desk.paired and browser.paired and desk.state.visible,"Research side by side with editor")
    print("Left ",browser.last_bounds," right ",desk.last_bounds)
    check(browser.last_bounds.end.x<desk.last_bounds.position.x and desk.last_bounds.end==root.size,"Side-by-side native controls do not overlap")
    check(await Native.save(game,browser,"browser.png",OUT+"research.png"),"Capture both native child controls")
    var original_size:Vector2i=root.size
    if original_size.x>=1600:
        var chat=game.modules.studio.prompt.desk
        await click(browser.agent)
        await create_timer(.35).timeout
        check(chat.active("browser") and desk.paired and chat.code_quote.visible,"Three panes for research with a live website")
        await click(chat.quote)
        await create_timer(.33).timeout
        await click(chat.code_quote)
        await create_timer(.33).timeout
        var prompt=game.modules.studio.prompt
        check(prompt.files.chips.has("@web") and prompt.files.chips.has("editor") and not game.service.running_id,"Review both sources locally")
        prompt.field.text="How can I make the tide move more slowly?"
        root.size=Vector2i(1000,654)
        await create_timer(.53).timeout
        check(chat.active("browser") and not desk.paired and browser.paired and not chat.code_quote.visible,"Narrow window parks the editor and remembers the split")
        root.size=Vector2i(2440,1270)
        await create_timer(.72).timeout
        check(chat.active("browser") and desk.paired and not desk.last_bounds.intersects(browser.last_bounds) and chat.code_quote.visible,"Automatic wide layout restores both native views")
        check(await Native.save(game,browser,"browser.png",OUT+"research_team.png"),"Capture all three work surfaces")
        root.size=original_size
        await create_timer(.55).timeout
        check(desk.paired and chat.active("browser") and prompt.field.text.ends_with("slowly?"),"Draft stays in place across multi-step resize")
        await click(chat.shut)
        await create_timer(.35).timeout
        check(desk.showing and browser.paired and not chat.active(),"Closing Codex preserves the workbench")
    browser._move_split(.56)
    await create_timer(.38).timeout
    check(browser.last_bounds.size.x>root.size.x*.52 and not browser.last_bounds.intersects(desk.last_bounds),"Resize work surfaces")
    browser.perform("pin")
    browser.perform("favorites")
    check(not desk.showing and browser.rail.visible,"Favorites temporarily replaces side editor")
    browser.panel("")
    check(desk.showing and not browser.rail.visible,"Side editor reattached")
    browser._page_prompt()
    await create_timer(.3).timeout
    check(game.mode=="codex" and game.modules.studio.prompt.files.expand("studio").extra.contains("developer.mozilla.org"),"Research copied to a prompt draft")
    check(not desk.showing and not browser.state.visible,"No hidden native pane covers Codex")
    game.back()
    await create_timer(.48).timeout
    check(browser.paired and desk.showing and browser.state.tabs.size()==1,"Back to same tabs and split arrangement")
    browser.new_home()
    await create_timer(.45).timeout
    check(desk.showing and browser.empty,"Open start page next to editor")
    check(await Native.save(game,desk,"workbench.png",OUT+"halfhome.png"),"Split new-tab composition")
    browser.toggle_split()
    browser._tab(0)
    await create_timer(.41).timeout
    check(not desk.showing and browser.last_bounds.size.x==root.size.x,"Expand browser to full width")
    check(await Native.save(game,browser,"browser.png",OUT+"webdoc.png"),"Capture live documentation in browser")
    game.close_all()
    check(not browser.state.visible and not desk.showing,"Back to island without residual windows")
    await done()

