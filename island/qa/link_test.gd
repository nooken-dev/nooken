extends "res://qa/ui_test.gd"
## Save the address of an explicitly opened development page using an isolated browser profile.
var web
var base:String
var tag:String

func wait_for_site(title:String)->bool:
    var deadline=Time.get_ticks_msec()+12000
    while Time.get_ticks_msec()<deadline:
        if game.mode=="browser":
            web.command("status")
            var tab:Dictionary=web.active_tab()
            if tab and tab.title==title and not tab.loading:return true
        await create_timer(.066).timeout
    print("Current surface ",game.mode," tab ",web.active_tab())
    return false

func exercise():
    var args=OS.get_cmdline_user_args()
    await boot(args[1])
    web=game.modules.browser
    base=args[2]
    tag="_small" if root.size.x<1200 else ""
    var source := 'document.title = "Seabird watch";'
    FileAccess.open(db.project().path.path_join("postcard.js"),FileAccess.WRITE).store_string(source)
    game.open("browser",{"url":base+"/field"})
    check(await wait_for_site("Seabird watch"),"Open a project development page on loopback")
    check(web.active_tab().url==base+"/field" and web.state.tabs.size()==1,"Open only the selected URL")
    web.panel("menu")
    await create_timer(.18).timeout
    await click(web.landing.source_add)
    await create_timer(.16).timeout
    check(web.side=="shortcut" and web.landing.edit_url.text==base+"/field","Add current site to start page without leaving the tab")
    if web.side=="shortcut":
        web.landing.edit_name.text="Local preview"
        await click(web.landing.save)
        await create_timer(.2).timeout
        check(web.landing.links().back().title=="Local preview" and not web.side,"Store project shortcut")
        web.new_home()
        await create_timer(.19).timeout
        check(web.landing.shortcuts.get_child(5).text=="Local preview" and web.state.tabs.size()==1,"New tab shows saved shortcut without loading its page")
    check(not game.service.running_id,"Browsing leaves Pip idle")
    await done()

