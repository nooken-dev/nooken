extends "res://qa/ui_test.gd"
const Native=preload("res://qa/native_shot.gd")
var browser
var reader

func exercise():
    await boot()
    prepare_pockets()
    browser=game.modules.browser
    reader=game.modules.reader
    # No prior website in this disposable browser profile.
    game.open("browser")
    browser._clear_data()
    var until=Time.get_ticks_msec()+5500
    while browser.state.get("clearing",false) and Time.get_ticks_msec()<until:
        await create_timer(.13).timeout
    check(not browser.state.get("clearing",true),"Clear cookies from a fresh empty tab")
    var address="https://example.org/"
    browser.navigate(address)
    until=Time.get_ticks_msec()+11000
    while Time.get_ticks_msec()<until:
        var active=browser.active_tab()
        if active and "Example Domain" in active.title and not active.loading:break
        await create_timer(.12).timeout
    check("Example Domain" in browser.active_tab().get("title",""),"Loaded a live page in browser")
    browser.panel("menu")
    await create_timer(.21).timeout
    browser.perform("save_pdf")
    var found:Dictionary={}
    until=Time.get_ticks_msec()+9000
    while Time.get_ticks_msec()<until:
        await create_timer(.1).timeout
        for item in db.inside("bag"):
            if item.kind=="pdf":found=item
        if found:break
    check(not found.is_empty(),"Browser print creates a real PDF prop")
    if found.is_empty():await done();return
    var name=found.id
    check(FileAccess.file_exists(browser.data.deliveries.front().path),"PDF source remains in downloads")
    game.open("bag")
    await capture("withpdf")
    game.open("item",{"id":name})
    game.use(name)
    await create_timer(1.3).timeout
    check(game.mode=="reader" and reader.state.get("ready",false),"Dedicated reader finished loading")
    check(reader.state.get("visible",false) and not browser.state.visible,"Single active native surface")
    check(await Native.save(game,reader,"library.png",OUT+"report.png"),"Reader in rendered window")
    reader._toggle()
    reader.note.text="A pinned source for our article.\n\nWrite the abstract in Field Notes. Check the reference with a colleague."
    reader._record()
    await create_timer(.7).timeout
    check(db.prefs("journal").get("reports",{}).get(found.asset,"")==reader.note.text,"Notes autosaved for this report")
    check(await Native.save(game,reader,"library.png",OUT+"report_notes.png"),"Resized report beside notes")
    reader._make_card()
    await create_timer(.6).timeout
    var md:Dictionary={}
    for item in db.inside("bag"):
        if item.get("filename","").ends_with("notes.md"):md=item
    check(md.get("text",false),"Notes made into a text file")
    game.back()
    check(game.mode=="item" and not reader.reading and not reader.state.visible,"Return to item details")
    game.close_all()
    db.transfer(name,"pocket_usb")
    game.use(name)
    await create_timer(.26).timeout
    reader._toggle()
    check(reader.note.text.contains("Field Notes"),"Moving a PDF does not detach notes")
    game.close_all()
    check(not root.disable_3d,"Island visible on return from reading mode")
    await done()
