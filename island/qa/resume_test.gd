extends "res://qa/editor_test.gd"

var browser
var studio

func exercise():
    var restored:bool="--restore" in OS.get_cmdline_user_args()
    var previous:=OUT+"resume-dir.txt"
    await boot(FileAccess.get_file_as_string(previous) if restored else "")
    if not restored:
        var saved=FileAccess.open(previous,FileAccess.WRITE)
        saved.store_string(db.root)
        saved.close()
    browser=game.modules.browser
    desk=game.modules.editor
    studio=game.modules.studio
    var studio_page="https://example.com/#studio"
    var paper_page="https://example.org/#field"
    if restored:
        check(db.active=="studio" and db.project().resume.get("paired",false),"Restore project and last surface from disk")
        await keyboard(KEY_SPACE,true)
        await create_timer(.7).timeout
        check(browser.paired and desk.paired and not browser.last_bounds.intersects(desk.last_bounds),"Restore split without overlapping panes")
        check(abs(browser.split_ratio-.56)<.001,"Restore project split ratio")
        check(browser.state.tabs.size()==1 and browser.active_tab().url==studio_page,"Restore the correct tab")
        check(await until("ed?.getValue().includes('one')",10000),"Restore last saved document and its text")
        browser.perform("corner2")
        await create_timer(.5).timeout
        check(db.active=="paper" and game.mode=="browser" and not browser.paired,"Independent full-width browser")
        check(browser.state.tabs.size()==1 and browser.active_tab().url==paper_page,"Restore second project tabs from disk")
        await done()
        return
    save("ocean.md","one")
    game.open("editor",{"relative":"ocean.md"})
    check(await until("ed?.getValue()==='one'",10000),"Open a real document")
    await js("ed.setValue('draft two')")
    game.open("browser",{"url":studio_page,"paired":true})
    browser._move_split(.56)
    db.persist("projects",db.projects)
    await create_timer(.8).timeout
    var first_id=browser.active_tab().get("id",-1)
    check(browser.paired and desk.paired and desk.dirty(),"Unsaved document still in split")
    browser.perform("corner2")
    await create_timer(.45).timeout
    check(db.active=="paper" and game.mode=="browser" and not browser.paired and browser.empty,"First visit to Field Notes")
    browser.navigate(paper_page)
    await create_timer(.65).timeout
    check(browser.state.tabs.size()==1 and browser.active_tab().url==paper_page,"A tab in Field Notes")
    browser._move_split(.41)
    db.persist("projects",db.projects)
    await keyboard(KEY_1,true,true)
    await create_timer(.45).timeout
    check(db.active=="studio" and browser.paired and desk.paired,"Keyboard resumes previous split")
    check(abs(browser.split_ratio-.56)<.001,"Keep both widths")
    check(browser.state.tabs.size()==1 and browser.active_tab().id==first_id,"Return to the live tab, don't reopen it")
    check(await until("ed?.getValue()==='draft two'"),"Keep unsaved changes when switching")
    browser._event({"cmd":"corner2","workspace":"paper","source":first_id+1})
    check(db.active=="studio","Ignore a delayed shortcut from a suspended deck")
    for i in 6:
        game.open("codex")
        game.open("browser",{"paired":true})
    check(game.trail.size()==1 and game.trail.back()[0]=="codex","The Back trail never loops")
    game.close_all()
    await keyboard(KEY_M)
    await capture("resume")
    check(is_instance_valid(studio.resume_btn),"Work corners presents the last activity")
    if is_instance_valid(studio.resume_btn):await click(studio.resume_btn)
    check(browser.paired and desk.paired and game.mode=="browser","Restore work from the project's card")
    game.close_all()
    game.use("shore")
    await capture("resume_desk")
    if is_instance_valid(studio.resume_btn):await click(studio.resume_btn)
    check(browser.paired and desk.paired and game.mode=="browser","Restore work at the actual desk")
    game.close_all()
    await keyboard(KEY_SPACE,true)
    check(browser.paired and desk.paired and game.mode=="browser","Island shortcut to resume")
    await create_timer(.4).timeout
    check(await until("ed?.getValue()==='draft two'"),"Still has the draft")
    await js("ed.setValue('one')")
    await create_timer(.45).timeout
    game.close_all()
    await done()

