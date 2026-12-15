extends "res://qa/site_test.gd"
## The HTTP fixture is local. Its artificial private query string and red
## corner marker must never appear in the exported photo data.
var photo
const NAME="Walk to the pier.png"
func photos()->Array:
    return db.objects.values().filter(func(o):return o.get("filename","")==NAME)

func drag_area(start:Vector2,finish:Vector2):
    for i in 7:
        var p=start.lerp(finish,clampf((i-1)*.25,0.,1.))
        if i==1 or i==6:
            var b=InputEventMouseButton.new()
            b.position=p
            b.global_position=p
            b.button_index=MOUSE_BUTTON_LEFT
            b.pressed=i==1
            b.button_mask=MOUSE_BUTTON_MASK_LEFT if b.pressed else 0
            root.push_input(b,true)
        else:
            var m=InputEventMouseMotion.new()
            m.position=p
            m.global_position=p
            m.button_mask=MOUSE_BUTTON_MASK_LEFT if i>=2 else 0
            root.push_input(m,true)
        await process_frame

func menu_shot()->bool:
    browser.panel("menu",true)
    await pause()
    var button:Button
    for row in browser.rail.find_children("MenuTitle","Label",true,false):
        if row.text=="Take a page photo":button=row.get_parent().get_parent()
    check(is_instance_valid(button) and not button.disabled,"Page photo is available in the browser menu")
    if not button:return false
    await click(button)
    return await until(func():return game.mode=="web_photo",5800)

func control(label:String)->Control:
    return game.ui.overlay.find_child(label,true,false)

func board_has(id:String)->bool:
    var cards:Array=db.projects.studio.get("board",{}).get("cards",[])
    return cards.any(func(c):return c.get("item","")==id)

func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    photo=game.modules.web_photo
    if args[0]=="photo-again":
        check(photos().size()==1,"One saved photo after closing the game")
        if photos():
            var saved:Dictionary=photos()[0]
            check(saved.holder=="daylight" and board_has(saved.id),"Board follows the same image into the frame on restart")
            game.use("daylight")
            check(game.mode=="photo","The framed print opens from the actual world")
            await capture("web_photo_framed")
        await done()
        return
    var original=db.objects.size()
    game.open("browser",{"url":url+"/storybook?internal-query=discard-me"})
    check(await page("South pier"),"In-game fixture has loaded")
    await pause(.5)
    var first:Dictionary=browser.active_tab()
    var wrong=JSON.parse_string(db.native.web_photo("paper",int(first.id),first.url))
    check(wrong.has("error"),"Reject a request from a different workspace")
    var bad=JSON.parse_string(db.native.web_photo("studio",int(first.id),url+"/different"))
    check(bad.has("error"),"Reject a stale link")
    if not await menu_shot():
        check(false,"Open photo from the menu. Current page "+game.mode)
        await done()
        return
    await pause()
    check(not browser.focused and not browser.state.visible,"The child view is parked behind the crop")
    var c=photo.sheet
    var whole:=Vector2i(c.source)
    check(c.area()==Rect2i(Vector2i.ZERO,whole),"Start with the entire visible page")
    var red=photo.source.get_pixel(whole.x-10,whole.y-6)
    check(red.r>.65 and red.g<.45,"Captured actual pixels from the page")
    var r:Rect2=c.frame()
    var origin:Vector2=c.global_position+r.position
    await drag_area(origin+r.size*Vector2(.37,.11),origin+r.size*Vector2(.965,.89))
    var bounds:Rect2i=c.area()
    print("Source ",whole," and chosen crop ",bounds)
    check(bounds.position.x>whole.x*.35 and bounds.end.x<whole.x*.99 and bounds.size.y>whole.y*.73,"Draw a precise region on the website")
    await click(control("Shape2"))
    check(absf(c.selected.size.x/c.selected.size.y-1.5)<.001,"Set a photographic aspect ratio")
    check(c.area().size.x*2==c.area().size.y*3,"Rounded dimensions keep the requested ratio")
    var before=c.area()
    await drag_area(c.global_position+c.screen().get_center(),c.global_position+c.screen().get_center()+Vector2(-13.,7.))
    check(before.position!=c.area().position and before.size==c.area().size,"Move without stretching")
    var x=c.area().position.x
    await keyboard(KEY_RIGHT)
    check(c.area().position.x==x+1,"One-pixel adjustment")
    before=c.area()
    c.magnify(1.78)
    check(c.area()==before and c.zoom>1.,"Magnification preserves image coordinates")
    c.home()
    await keyboard(KEY_ESCAPE)
    check(game.mode=="browser" and photo.source==null and original==db.objects.size(),"Discard without saving and return to work")
    check(browser.state.tabs.size()==1 and browser.active_tab().id==first.id,"Back keeps the same live tab")
    await pause()
    browser.focus_address()
    await keyboard(KEY_X,true,true)
    check(await until(func():return game.mode=="web_photo"),"Ctrl Shift X captures the active tab")
    if game.mode!="web_photo":await done();return
    c=photo.sheet
    await pause()
    r=c.frame()
    origin=c.global_position+r.position
    await drag_area(origin+r.size*Vector2(.35,.065),origin+r.size*Vector2(.987,.930))
    await click(control("Shape2"))
    photo.filename.text="../Outside"
    await click(control("SavePhoto"))
    check(not photo.saving and game.mode=="web_photo" and photos().is_empty(),"A filename cannot designate an external path")
    photo.filename.text=NAME.trim_suffix(".png")
    if is_instance_valid(game.ui.toast_node):game.ui.toast_node.hide()
    await capture("web_photo_selection")
    var area:Rect2i=c.area()
    var expected:Image=photo.source.get_region(area)
    expected.clear_mipmaps()
    await click(control("SavePin"))
    check(await until(func():return not photo.saving and photos().size()==1,9000),"Keep the crop as one real photograph")
    if not photos():await done();return
    check(game.mode=="browser" and browser.active_tab().id==first.id,"Return to the same website after printing")
    var item:Dictionary=photos()[0]
    check(item.kind=="photo" and item.holder=="bag" and board_has(item.id),"Board references a real item in Pockets")
    var path:String=directory.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)
    var actual=Image.load_from_file(path)
    if actual:actual.convert(Image.FORMAT_RGB8)
    check(actual and actual.get_size()==area.size and actual.get_data()==expected.get_data(),"Original file is pixel-exact and contains only the crop")
    check(not JSON.stringify(item).contains("discard-me") and not JSON.stringify(db.project().board).contains("discard-me"),"Saved object and board omit the private URL")
    await more(first,original)
    game.close_all()
    game.open("board")
    await capture("web_photo_board")
    game.close_all()
    game.equip(item.id)
    game.use("daylight")
    check(db.objects[item.id].holder=="daylight" and db.objects.gift_picture.holder=="bag","Put the clip into a physical picture frame")
    game.close_all()
    await done()


func more(first:Dictionary,original:int):
    var source_id=int(first.id)
    browser.navigate(url+"/other",true)
    check(await page("Other corner"),"Second page opens")
    var top=int(browser.active_tab().id)
    var hidden:Dictionary=JSON.parse_string(db.native.web_photo("studio",source_id,first.url))
    check(hidden.has("error"),"Refuse a previous or hidden page")
    browser.compare.start(0)
    await pause(.53)
    check(browser.compare.target==source_id,"Photo page on the right")
    browser._event({"cmd":"photograph","source":source_id,"workspace":"studio","reference":true})
    var captured=await until(func():return game.mode=="web_photo",4600)
    check(captured,"Photograph the reference pane by its stable ID")
    if not captured:return
    var w=photo.source.get_width()
    var h=photo.source.get_height()
    var corner=photo.source.get_pixel(w-9,h-5)
    check(w<root.size.x*.7 and corner.r>.65 and corner.g<.45,"Collect only the visible right pane, with the page’s identifying corner")
    var c=photo.sheet
    await pause()
    await click(control("Shape3"))
    check(c.area().size.x*9==c.area().size.y*16,"16:9 preset is pixel exact")
    var edge:Vector2=c.global_position+c.screen().end
    var size:Vector2i=c.area().size
    await drag_area(edge,edge-Vector2(63.,49.))
    check(c.area().size.x<size.x and c.area().size.x*9==c.area().size.y*16,"Corner drag keeps the chosen format")
    await click(control("Shape0"))
    var p:Vector2=c.global_position+Vector2(c.screen().end.x,c.screen().get_center().y)
    var box=c.area()
    await drag_area(p,p-Vector2(29,0))
    check(c.area().size.x<box.size.x and c.area().size.y==box.size.y,"Free side handle adjusts only width")
    await click(control("Discard"))
    await pause()
    check(game.mode=="browser" and browser.compare.target==source_id and int(browser.active_tab().id)==top,"Restore both live comparison panes in order")
    browser.compare.stop()
    browser.panel("menu")
    photo.take()
    browser._tab(0)
    await pause(.52)
    check(game.mode=="browser" and not photo.source and not photo._acquiring,"Changing tab during capture discards the result")
    browser.toggle_split()
    await pause(.64)
    check(browser.paired and game.modules.editor.showing,"Workbench shares the page")
    photo.take()
    captured=await until(func():return game.mode=="web_photo",4600)
    check(captured and photo.source.get_width()<root.size.x*.7,"A side editor is never in the picture")
    if not captured:return
    await keyboard(KEY_ESCAPE)
    check(game.mode=="browser" and browser.paired and game.modules.editor.showing,"Return to the split view")
    check(original+1==db.objects.size(),"All cancelled photographs leave the save alone")

