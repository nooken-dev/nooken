extends "res://qa/editor_test.gd"
## Editor contents are generated in the isolated work corner. The test site
## serves only this known file and a stock photo on a temporary loopback port.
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
    desk=game.modules.editor
    web=game.modules.browser
    base=args[2]
    tag="_small" if root.size.x<1200 else ""
    var source="""// Local preview   %s/field
// Field journals   ·   Puffin Bay

const entry = {
  title: "First light",
  notes: [
    "At sunrise a pair of puffins took flight",
    "from the mooring post at the end of the pier."
  ],
}

function publish(entry) {
  document.title = entry.title
  document.querySelector("h1").textContent = entry.title
  document.querySelector("p").textContent =
    entry.notes.join(" ")
}

publish(entry)
"""%base
    save("postcard.js",source)
    game.open("editor",{"relative":"postcard.js"})
    var ready=await until(READY+" && ed?.getValue().includes('publish(entry)') && !!$s('#web-link')",9500)
    check(ready==true,"Open real postcard.js in the project editor")
    if not ready:await done();return
    await js("(ed.setPosition({lineNumber:1,column:27}),$s('#web-link').click())")
    var approved=await until("$s('#link-review')?.open")
    check(approved==true,"Review the address under the cursor")
    if not approved:await done();return
    check(await js("$s('#link-address').textContent")==base+"/field","Shows the full canonical local URL")
    check(game.mode=="editor" and not web.state.tabs,"No browser load before confirmation")
    check(await Native.save(game,desk,"workbench.png",OUT+"link_review"+tag+".png"),"Capture the link review in the editor")
    await js("$s('#link-cancel').click()")
    await create_timer(.15).timeout
    check(game.mode=="editor" and not web.state.tabs and await js("!$s('#link-review').open"),"Cancel leaves the editor intact")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'l',code:'KeyL',ctrlKey:true,altKey:true,cancelable:true}))")
    var shortcut=await until("$s('#link-review')?.open",2100)
    check(shortcut==true,"Ctrl Alt L reopens the same review")
    if not shortcut:await done();return
    await js("$s('#link-paired').click()")
    var opened=await wait_for_site("First light")
    check(opened,"Open beside loads the active project's JavaScript on loopback")
    if not opened:await done();return
    check(web.paired and desk.paired and desk.showing and not web.last_bounds.intersects(desk.last_bounds),"Real WebViews fit side by side")
    check(web.active_tab().url==base+"/field" and web.state.tabs.size()==1,"Opened only one local tab")
    check(await until("ed.getValue().includes('First light')")==true,"Live editor still contains the first version")
    var file=db.project().path.path_join("postcard.js")
    await js("ed.executeEdits('user',[{range:ed.getModel().findMatches('First light',false,false,false,null,false)[0].range,text:'Seabird watch'}])")
    check(await until("ed.getValue().includes('Seabird watch')")==true and FileAccess.get_file_as_string(file)==source,"Typing alone keeps the on-disk file untouched")
    await js("$s('#save').click()")
    var deadline=Time.get_ticks_msec()+4500
    while Time.get_ticks_msec()<deadline and not "Seabird watch" in FileAccess.get_file_as_string(file):await process_frame
    check("Seabird watch" in FileAccess.get_file_as_string(file),"Save changes to the real JS file")
    web.perform("reload")
    check(await wait_for_site("Seabird watch"),"Reload runs the revised code in the original tab")
    await create_timer(.38).timeout
    check(await Native.save(game,web,"browser.png",OUT+"local_web"+tag+".png"),"Capture code beside the running local page")
    await js("(ed.setSelection({startLineNumber:1,startColumn:20,endLineNumber:1,endColumn:ed.getModel().getLineMaxColumn(1)}),$s('#web-link').click())")
    var again=await until("$s('#link-review')?.open")
    check(again==true,"Review a selected link with the split editor active")
    if not again:await done();return
    await js("$s('#link-full').click()")
    await create_timer(.35).timeout
    check(await wait_for_site("Seabird watch") and web.state.tabs.size()==2,"Open in browser uses a fresh tab")
    check(not web.paired and not desk.paired and not desk.showing,"Full view releases the editor rectangle")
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
        check(web.landing.shortcuts.get_child(5).text=="Local preview" and web.state.tabs.size()==2,"New tab shows saved shortcut without loading its page")
    game.open("editor")
    check(await until("ed?.getValue().includes('Seabird watch')")==true and db.active=="studio","Return to the updated document in the right corner")
    check(not game.service.running_id and not desk.has_shell(),"No background task or terminal created")
    await done()

