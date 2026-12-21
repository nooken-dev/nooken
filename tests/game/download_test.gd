extends "res://qa/apps_test.gd"

func wait_until(condition:Callable,timeout:=4600)->bool:
    var deadline=Time.get_ticks_msec()+timeout
    while Time.get_ticks_msec()<deadline:
        if condition.call():return true
        await create_timer(.085).timeout
    return false

func transfer()->Dictionary:
    var list=browser.state.get("downloads",[])
    return list.front() if list else {}

func start_transfer()->String:
    browser.navigate(url+"/stream",true)
    var started=await wait_until(func():return transfer().get("bytes",0)>0)
    check(started,"Live transfer receiving data")
    if not started:return ""
    var id:String=transfer().id
    await keyboard(KEY_J,true)
    await create_timer(.32).timeout
    check(browser.side=="downloads" and browser.downloads.jobs.has(id),"Ctrl + J opens the transfer")
    return id if browser.downloads.jobs.has(id) else ""

func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    if args[0]=="downloads-again":
        check(db.profiles.deliveries.size()==1,"Restart keeps only the completed download")
        if db.profiles.deliveries:
            var saved=db.profiles.deliveries.front()
            check(db.parent(saved.id)=="pocket_usb","Download still points to the moved USB copy")
            game.open("browser")
            await create_timer(.47).timeout
            browser.perform("downloads")
            await create_timer(.26).timeout
            check(browser.downloads.results.has(saved.id),"Click target restored after restart")
        await done()
        return
    db.projects.studio.inbox="sort_machine"
    game.open("browser",{"url":url+"/start"})
    check(await page("Open a tool"),"Open the original project")
    var job=await start_transfer()
    if not job:
        await done()
        return
    check(browser.state.tabs.size()==1 and browser.active_tab().url==url+"/start","Return to the source page while receiving")
    var d=transfer()
    check(d.workspace=="studio" and d.title=="Sea log.txt" and d.host=="127.0.0.1","Show original project, suggested filename and host")
    check(d.total==3145728 and d.bytes>0 and d.bytes<d.total,"Accurate progress and file size")
    check(game.modules.options.has_pending_work(),"Closing the island warns about the transfer")
    var ctrl=browser.downloads.jobs[job]
    await click(ctrl.toggle)
    check(await wait_until(func():return transfer().get("paused",false),1600),"Pause by clicking the transfer control")
    if transfer():
        var point=transfer().bytes
        await create_timer(.65).timeout
        check(transfer().get("bytes",-1)==point and ctrl.toggle.tooltip_text=="Resume","Transfer remains paused")
        await preload("res://qa/native_shot.gd").save(game,browser,"browser.png",OUT+"downloads_game.png")
        await click(ctrl.toggle)
        check(await wait_until(func():return transfer().get("bytes",-1)>point and not transfer().get("paused",true),2300),"Resume from the same row")
    browser.panel("")
    await keyboard(KEY_2,true,true)
    await create_timer(.24).timeout
    check(db.active=="paper","Switch to a second corner before the download finishes")
    var success=await wait_until(func():return not db.profiles.deliveries.is_empty() and db.objects.has(db.profiles.deliveries[0].id),14500)
    check(success,"Completed transfer produces a real prop")
    if success:
        var row=db.profiles.deliveries[0]
        var o=db.objects[row.id]
        check(row.workspace=="studio" and o.holder=="chalk","Origin project sorts a document to the right shelf")
        var path=db.root.path_join("Objects").path_join(o.asset).path_join("content").path_join(o.filename)
        check(FileAccess.get_file_as_bytes(path).size()==3145728 and FileAccess.get_sha256(path)=="5982d32812712264de89aeaff865ea4f572d61917034b76257bc4056f2a720f1","The resumed object has the expected bytes")
        check(db.transfer(row.id,"pocket_usb")=="","Move the prop to a USB drive")
        browser.panel("downloads")
        await create_timer(.4).timeout
        var btn=browser.downloads.results.get(row.id)
        if not is_instance_valid(btn):printerr("State ",game.mode," ",browser.side," count ",browser.downloads.results.size()," data ",browser.downloads.data.deliveries.size()," objects ",db.objects.has(row.id))
        await capture("delivered")
        check(is_instance_valid(btn),"Downloads points to the physical file")
        if is_instance_valid(btn):
            await click(btn)
            await create_timer(.24).timeout
            check(game.mode=="item","Open moved file from Downloads without making another copy")
            game.back()
            await create_timer(.27).timeout
        if browser.side:browser.panel("")
    browser.navigate(url+"/materials")
    check(await page("Download a log"),"Open a page with a normal attachment link")
    browser.command("qa_click")
    check(await wait_until(func():return transfer().get("bytes",0)>0),"Clicking an inline link starts a download")
    var cancel=transfer().get("id","")
    check(browser.state.tabs.size()==1 and browser.active_tab().url==url+"/materials","The page that contains the link stays active")
    if cancel:
        browser.close_tab(int(browser.state.current))
        var received=transfer().get("bytes",0)
        check(await wait_until(func():return transfer().get("bytes",0)>received,2100),"Download continues after closing its source tab")
        browser.perform("downloads")
        await create_timer(.32).timeout
    if cancel:
        await click(browser.downloads.jobs[cancel].cancel)
        check(await wait_until(func():return transfer().is_empty(),2200),"Cancel stops receiving bytes")
        await create_timer(.7).timeout
        check(not game.modules.options.has_pending_work(),"Quit warning clears")
        check(db.profiles.deliveries.size()==1 and browser.downloads.jobs.is_empty(),"Cancelled transfer never becomes a new file")
    await done()

