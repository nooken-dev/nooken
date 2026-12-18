extends "res://qa/ui_test.gd"
var history
var response
const REPORT="Station notes\n\nSunrise at the bay\nThe first boat leaves at 6 AM.\nThe second crosses at 8 AM.\n\nCrew\n• Nori\n• Sid\n"
const REVISED="Station notes\n\nSunrise at the bay\nThe first boat leaves at 7 AM.\nThe second crosses at 8 AM.\n\nCrew\n• Nori\n• Sid\n"

func job(operation:String,args:Dictionary)->Dictionary:
    response=null
    game.service.request(operation,args,func(reply):response=reply)
    for i in 80:
        if response!=null:return response
        await create_timer(.04).timeout
    return {"error":"Timeout"}

func save(id:String,words:String):
    var old=await job("read",{"asset":db.objects[id].asset})
    check(not old.has("error"),"Read live file before editing")
    if old.has("error"):return
    var result=await job("write",{"asset":db.objects[id].asset,"text":words,"hash":old.hash})
    check(not result.has("error"),"Write island file")

func wait_until(test:Callable):
    for i in 80:
        if test.call():return true
        await create_timer(.052).timeout
    return false

func exercise():
    await boot()
    prepare_pockets(["gift_letter"])
    history=game.modules.versions
    game.open("versions",{"id":"gift_letter"})
    check(await wait_until(func():return "Hello" in history.now.text),"A new file still shows current contents")
    check(history.restore.disabled and not history.rows,"No empty restore action")
    game.close_all()
    var id="gift_letter"
    await save(id,REPORT)
    await save(id,REVISED)
    check(db.transfer(id,"pocket_usb").is_empty(),"Versioned file moves to a thumb drive")
    game.open("item",{"id":id})
    game.open("versions",{"id":id})
    if not await wait_until(func():return history.snapshot.has("earlier")):
        check(false,"Load history · "+history.status.text)
        await done()
        return
    check(history.rows.size()==2 and not history.restore.disabled,"Two saved copies")
    check(history.snapshot.line==4 and history.before.text==REPORT and history.now.text==REVISED,"Jump to correct changed line in a paired preview")
    for pane in [history.before,history.now]:
        var fg=pane.get_theme_color("font_readonly_color").srgb_to_linear().get_luminance()
        var bg=pane.get_theme_stylebox("read_only").bg_color.srgb_to_linear().get_luminance()
        check((bg+.05)/(fg+.05)>=4.5,"Readable contrast in the read-only pane")
    await capture("file_versions")
    await click(history.rows[1])
    check(await wait_until(func():return history.before.text.begins_with("Hello")),"Select another revision")
    await click(history.rows[0])
    await wait_until(func():return history.before.text==REPORT)
    await click(history.restore)
    check(await wait_until(func():return game.mode=="item" and game.args.get("id","")!=id),"Recover into pockets")
    if game.mode=="item" and game.args.get("id","")!=id:
        var new_id=game.args.id
        var old=await job("read",{"asset":db.objects[id].asset})
        var recovered=await job("read",{"asset":db.objects[new_id].asset})
        check(db.parent(id)=="pocket_usb" and old.text==REVISED,"Keep the USB version intact")
        check(db.parent(new_id)=="bag" and recovered.text==REPORT,"Read recovered text in pockets")
    game.close_all()
    await save("gift_table","name,value\none,4\n")
    game.open("versions",{"id":"gift_table"})
    check(await wait_until(func():return history.snapshot.has("earlier")) and "Lupine" in history.before.text,"Actual CSV retains its earlier cells")
    var size=game.get_viewport().get_visible_rect()
    check(size.encloses(history.shell.get_parent().get_global_rect()),"History fits window")
    await done()

