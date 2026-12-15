extends "res://qa/apps_test.gd"
## This server is bound only to loopback. No global cursor or clipboard operations.
func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    var tray=browser.tray
    check(db.transfer("gift_snap","pocket_usb")=="","Store a photo on a USB drive")
    game.open("browser",{"url":url+"/drop"})
    check(await page("Field notes"),"Load the local upload fixture")
    await keyboard(KEY_U,true,true)
    await settle()
    check(browser.side=="tray" and tray.visible() and tray.search.has_focus(),"Ctrl + Shift + U opens searchable file tray")
    if not tray.visible():
        await done()
        return
    check(tray.grip.disabled and tray.copy_btn.disabled and tray.path_btn.disabled,"No implicit file selection")
    check(tray.buttons.size()==7,"Includes photos in frames, files in pockets, USB and shelving")
    tray.search.text="pier"
    tray.search.text_changed.emit(tray.search.text)
    await settle()
    check(tray.buttons.size()==1 and tray.buttons.has("gift_snap"),"Filter by filename")
    await click(tray.buttons.gift_snap.button)
    check(tray.chosen==["gift_snap"] and not tray.copy_btn.disabled,"Click selects the real USB file")
    tray.search.text=db.title("daylight")
    tray.search.text_changed.emit(tray.search.text)
    await settle()
    check(tray.buttons.has("gift_picture"),"Find second photo by frame location")
    if tray.buttons.has("gift_picture"):await click(tray.buttons.gift_picture.button)
    await settle()
    check(tray.chosen==["gift_snap","gift_picture"],"Multiple selection survives filtered views")
    await click(tray.tally)
    await settle()
    check(tray.buttons.size()==2 and tray.only,"Review the exact pair before sharing")
    check(tray.grip.get_global_rect().size.x>230 and tray.hint.get_global_rect().end.y<=browser.sheet.size.y+1,"Action controls inside the viewport")
    check(browser.active_tab().title=="Field notes","Selection and review do not send any files")
    var encoded=JSON.stringify(tray.assets())
    var actual=JSON.parse_string(db.native.handoff("probe",encoded))
    check(actual.get("files",[]).size()==2,"The native shell object exposes two files")
    var path=JSON.parse_string(db.native.handoff("path",encoded))
    check(path.get("path","").ends_with('North Point.jpg"') and 'South pier.jpg" "' in path.path,"File chooser receives individually quoted paths")
    check(JSON.parse_string(db.native.handoff("path",'["../../bad"]')).has("error"),"A path is not an asset ID")
    var sent=browser.command("qa_drop",encoded)
    check(not sent.has("error"),"Feed the Windows file list to the loopback Chromium renderer")
    if sent.has("error"):printerr(sent.error)
    else:
        check(await page("Filed South pier.jpg, North Point.jpg",4500),"Both image files arrived byte-for-byte in order")
        await settle()
        check(await preload("res://qa/native_shot.gd").save(game,browser,"browser.png",OUT+("tray_small.png" if root.size.x<1200 else "tray.png")),"Capture the live upload receipt with the tray")
    check(db.parent("gift_snap")=="pocket_usb" and db.parent("gift_picture")=="daylight","An upload leaves both physical locations intact")
    await click(tray.clear_btn)
    await settle()
    check(tray.chosen.is_empty() and tray.buttons.size()==7 and not tray.only,"Clear selection and return to the full tray")
    game.open("item",{"id":"gift_letter"})
    await settle()
    var website:Button
    for btn in game.ui.overlay.find_children("*","Button",true,false):
        if btn.text=="Use on a website":website=btn
    check(is_instance_valid(website),"File detail offers Use on a website")
    if website:
        var p=website.get_parent()
        while p and not (p is ScrollContainer):p=p.get_parent()
        if p:p.ensure_control_visible(website)
        await settle()
        await click(website)
        await settle()
        check(game.mode=="browser" and tray.visible() and tray.chosen==["gift_letter"],"Open a site with only the chosen file ready")
    game.close_all()
    db.active="paper"
    game.open("browser",{"panel":"tray"})
    await settle()
    check(tray.visible() and tray.chosen.is_empty(),"A different work corner never inherits a pending selection")
    await done()

func settle():
    await create_timer(.18).timeout
    await RenderingServer.frame_post_draw

