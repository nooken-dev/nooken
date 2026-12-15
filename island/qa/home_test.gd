extends "res://qa/ui_test.gd"
## Start pages are private to their corner. No external URLs are visited.
var web
var home
var suffix:=""

func settle():
    await create_timer(.16).timeout
    await RenderingServer.frame_post_draw

func tap(button:Control):
    var p=button.get_parent()
    while p:
        if p is ScrollContainer:p.ensure_control_visible(button)
        p=p.get_parent()
    await settle()
    await click(button)
    await settle()

func fits(button:Control,parent:Control)->bool:
    return parent.get_global_rect().grow(1.1).encloses(button.get_global_rect())

func exercise():
    var previous=OUT+"home-dir.txt"
    var restore="--restore" in OS.get_cmdline_user_args()
    await boot(FileAccess.get_file_as_string(previous) if restore else "")
    web=game.modules.browser
    home=web.landing
    suffix="_small" if root.size.x<1200 else ""
    if restore:
        game.open("browser")
        await settle()
        check(db.active=="studio" and home.view_id=="gift_snap" and home.image.texture!=null,"Restore the original photograph after restarting")
        check(home.links()[0].title=="Encyclopedia" and home.links()[0].icon=="work","Shortcut order, name and icon restored")
        check(web.data.stars.size()==1 and not home.favorites and not web.state.tabs,"Keep favorite private on this start page without opening a site")
        await done()
        return
    var file=FileAccess.open(previous,FileAccess.WRITE)
    file.store_string(db.root)
    file.close()
    web.data.stars.append({"url":"https://example.invalid/pier","title":"Island history"})
    web._needs_save=true
    web._save()
    game.open("browser")
    await settle()
    check(home.links().size()==5 and home.view_id=="pier" and home.image.texture!=null,"Stock scenery and starter shortcuts ready")
    check(web.search.has_focus() and fits(home.configure,web.dock) and fits(home.add,web.dock),"Keyboard ready and all primary controls visible")
    await tap(home.configure)
    check(web.side=="personalize" and home.edit_rows.size()==5,"Open per-corner personalization")
    if web.side!="personalize":await done();return
    await tap(home.picks.plain)
    check(not home.image.texture and home.view_id=="plain","A plain surface is available")
    await tap(home.picks.garden)
    check(home.image.texture and home.view_id=="garden","Choose Spring artwork")
    await capture("home_options"+suffix)
    await tap(home.favorite_toggle)
    check(not home.favorites and web.data.stars.size()==1,"Hide favorites here while keeping them saved")
    await tap(home.edit_rows[1].up)
    check(home.links()[0].title=="Wikipedia","Move a shortcut to the front")
    await tap(home.edit_rows[0].button)
    check(web.side=="shortcut" and home.edit_url.text=="https://en.wikipedia.org/","Edit a personal shortcut")
    if web.side!="shortcut":await done();return
    check(fits(home.icon_buttons.link,web.rail),"Icon rows fit inside settings")
    await tap(home.icon_buttons.work)
    home.edit_name.text="Encyclopedia"
    await tap(home.save)
    check(home.links()[0].title=="Encyclopedia" and home.links()[0].icon=="work","Keep the chosen label and glyph")
    await tap(home.user_photo)
    check(web.side=="home_photo" and home.photo_controls.has("gift_snap"),"Show real photographs stored in the world")
    if not home.photo_controls.has("gift_snap"):await done();return
    home.photo_find.text="no-such-photo"
    home.photo_find.text_changed.emit(home.photo_find.text)
    check(home.photo_controls.is_empty(),"Photo search filters results")
    home.photo_find.clear()
    home.photo_find.text_changed.emit("")
    await tap(home.photo_controls.gift_snap)
    check(home.view_id=="gift_snap" and home.image.texture!=null,"Use the island image without opening it in a website")
    web.panel("")
    await tap(home.add)
    check(web.side=="shortcut" and home.slot==-1,"Create a shortcut from the start page")
    for bad in ["file:///C:/data.txt","javascript:alert(1)","https://name:password@host.invalid","http://site:66666/","http://","C:\\Local disk\\file.js"]:
        home.edit_url.text=bad
        home.save.pressed.emit()
        check(home.error.visible and web.side=="shortcut" and home.links().size()==5,"Reject unsafe or malformed address")
    home.edit_name.text="Harbour preview"
    home.edit_url.text="localhost:5173/forecast?day=1#stage"
    home.edit_url.text_changed.emit(home.edit_url.text)
    check(not home.error.visible,"Editing a rejected address dismisses the message")
    await tap(home.icon_buttons.terminal)
    await capture("home_link"+suffix)
    await tap(home.save)
    check(home.links().size()==6 and home.links().back().url=="http://localhost:5173/forecast?day=1#stage","Normalize an explicit local development server")
    web.panel("")
    await settle()
    await hit(home.shortcuts.get_child(5).get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
    await settle()
    check(web.side=="shortcut" and home.slot==5 and home.edit_name.text=="Harbour preview","Right click edits a shortcut instead of loading it")
    if web.side!="shortcut":await done();return
    await tap(home.erase)
    check(home.links().size()==5 and web.data.stars.size()==1,"Remove shortcut without touching favorites")
    web.panel("")
    web.toggle_split()
    await settle()
    check(fits(home.content,web.dock) and home.shortcuts.columns<3 if web.dock.size.x<780. else fits(home.content,web.dock),"Start page fits next to the editor")
    game.close_all()
    var photo_path:String=db.image_path(db.objects.gift_snap,false)
    check(not db.transfer("gift_snap","pocket_usb"),"Move the background photo into a drive")
    game.modules.studio.activate("paper","browser")
    await settle()
    check(home.view_id=="pier" and home.links()[0].title=="DuckDuckGo" and home.favorites,"Other corner retains its defaults and favorites")
    await tap(home.configure)
    await tap(home.edit_rows[0].down)
    await tap(home.reset)
    check(web.side=="home_reset" and home.links()[0].title=="Wikipedia","Confirm before replacing a custom layout")
    if web.side=="home_reset":
        var yes=home.browser.rail.find_children("*","Button",true,false).filter(func(b):return b.text=="Restore original links")
        if yes:await tap(yes[0])
    check(home.links()[0].title=="DuckDuckGo","Defaults restored only here")
    game.modules.studio.activate("studio","browser")
    await settle()
    check(db.image_path(db.objects.gift_snap,false)==photo_path and home.view_id=="gift_snap" and home.image.texture,"Photograph continues to work from inside a USB drive")
    check(home.links()[0].title=="Encyclopedia" and not home.favorites,"Original project kept its preferences")
    check(web.state.tabs.is_empty() and not web.data.visits,"Editing shortcuts and backgrounds loads no external web content")
    await capture("home_custom"+suffix)
    await done()

