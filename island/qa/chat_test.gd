extends "res://qa/ui_test.gd"
## The default pass never sends a message. --live reads the signed-in CLI
## model catalogue and asks a single question about two generated fixtures.
var chat
var store
var files
var history
var service
func pause(dt:=.35):
    await create_timer(dt).timeout

func exercise():
    var restored:bool="--restore" in OS.get_cmdline_user_args()
    var live:bool="--live" in OS.get_cmdline_user_args()
    var previous=OUT+"chat-dir.txt"
    await boot(FileAccess.get_file_as_string(previous) if restored else "")
    service=game.service
    studio_setup()
    if restored:
        check(store.current("studio").get("draft","")=="Keep a private draft.","Chat draft restored from disk")
        await keyboard(KEY_J,true)
        await pause()
        check(chat.field.text=="Keep a private draft." and not chat.write_for_turn,"Restore composer without granting future write access")
        check(not chat.attach.visible and not service.running_id,"Attachments require re-selection after relaunch")
        await done()
        return
    var saved=FileAccess.open(previous,FileAccess.WRITE)
    saved.store_string(db.root)
    saved.close()
    game.open("codex")
    await pause()
    chat.field.text="Quiet morning by the sea"
    await click(chat.attach_button)
    await pause()
    check(game.mode=="codex_files" and files.controls.has("gift_code") and files.controls.has("gift_snap"),"Pick text or photo from world")
    await click(files.controls.gift_code)
    await pause()
    check(files.current=="gift_code" and is_instance_valid(files.excerpt),"Open real code preview")
    if not is_instance_valid(files.excerpt):
        await done()
        return
    files.excerpt.select(0,3,0,11)
    await pause(.1)
    await capture("chat_attach")
    await click(files.add_button)
    await pause()
    check(game.mode=="codex" and chat.attach.visible and files.tray("studio")[0].text=="A small ","Attach only the selected text")
    check("export function" not in files.expand("studio").extra,"Remaining document excluded")
    check(chat.field.text=="Quiet morning by the sea" and not service.running_id,"Compose across views without starting a task")
    await click(chat.attach_button)
    await pause()
    await click(files.controls.gift_snap)
    await capture("chat_photo")
    await click(files.add_button)
    await pause()
    check(files.expand("studio").photos==[db.objects.gift_snap.asset] and files.tray("studio").size()==2,"Review the actual image before sending")
    await capture("chat_compose")
    var original:String=db.project().chat
    await click(chat.edit)
    await click(chat.start)
    check(not chat.attach.visible and not chat.field.text and not chat.write_for_turn,"Fresh chat resets draft, attachments and permission")
    chat.field.text="Another draft on this island"
    await click(chat.chat_button)
    await pause()
    check(game.mode=="chats" and history.rows.size()==2,"Two unsent drafts")
    history.query.text="quiet"
    history.query.emit_signal("text_changed","quiet")
    await pause(.15)
    check(history.rows.size()==1 and history.rows.has(original),"Filter by draft title")
    await click(history.rows[original])
    await pause()
    check(chat.field.text=="Quiet morning by the sea" and files.tray("studio").size()==2,"Restore previous chat and both attachments")
    game.modules.studio.activate("paper","codex")
    await pause()
    check(not chat.field.text and not chat.attach.visible,"No drafts or attachments cross projects")
    game.modules.studio.activate("studio","codex")
    await pause()
    check(chat.field.text=="Quiet morning by the sea" and chat.attach.visible,"Return with state intact")
    files._discard("studio","gift_snap")
    files._discard("studio","gift_code")
    check(not chat.attach.visible and not service.running_id,"Remove attachments without sending")
    var diff="diff --git a/sea.md b/sea.md\n--- a/sea.md\n+++ b/sea.md\n@@ -1 +1 @@\n-Morning\n+Evening"
    game.open("review_patch",{"diff":diff})
    await capture("review")
    check(game.mode=="review_patch" and game.args.diff==diff,"Selectable unified diff preview")
    game.back()
    await pause()
    var prev=db.inside("bag").size()
    chat._save_reply({"when":Time.get_unix_time_from_system(),"response":"# Meeting notes\n\nShip tomorrow.\n"})
    for i in 60:
        await pause(.05)
        if db.inside("bag").size()>prev:break
    var item:Dictionary=db.inside("bag").back()
    check(db.inside("bag").size()==prev+1 and item.kind=="paper" and item.filename.ends_with(".md"),"Keep an answer as a real Markdown file")
    if item.get("asset",""):
        var path=db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)
        check(FileAccess.get_file_as_string(path)=="# Meeting notes\n\nShip tomorrow.\n","Answer on disk exactly matches supplied text")
    check(db.tasks.get("studio",[]).size()==0 and not service.running_id,"All conversation UI operations were local")
    if live:await _live()
    game.open("codex")
    await pause()
    chat.field.text="Keep a private draft."
    chat.write_for_turn=true
    await done()

func studio_setup():
    chat=game.modules.studio.prompt
    store=service.chats
    files=chat.files
    history=chat.history

func _live():
    await click(chat.model_button)
    await pause()
    for i in 100:
        if not history.waiting:break
        await pause(.2)
    check(history.models.size()>0 and not service.running_id,"Real CLI model picker did not submit a message")
    if not history.models:
        game.back()
        return
    var selected:Dictionary=history.models[0]
    await click(history.model_cards[selected.model])
    await capture("chat_models")
    if "low" in selected.efforts:history._level("low")
    await click(history.choice)
    await pause()
    check(db.project().model==selected.model,"Save chosen CLI model in the corner")
    # Generate synthetic QA content. The account sees a solid blue chip and
    # only the selected first line of the test note.
    var chip=Image.create(144,144,false,Image.FORMAT_RGB8)
    chip.fill(Color("255bdf"))
    var image=db.root.path_join("swatch.png")
    chip.save_png(image)
    service.queue_import(PackedStringArray([image]))
    service.new_note("sample.txt","Colour name test. Include the token LAKE-238.\nThis other line should stay offline.")
    for i in 60:
        await pause(.06)
        if not service.delivering and not service.deliveries:break
    for item in db.inside("bag"):
        if item.get("filename","") not in ["swatch.png","sample.txt"]:continue
        game.open("codex_files",{"id":item.id})
        await pause()
        if item.filename=="sample.txt":files.excerpt.select(0,0,0,44)
        await click(files.add_button)
        await pause()
    var context=files.expand("studio")
    if context.photos.size()!=1 or not "LAKE-238" in context.extra or "offline" in context.extra:
        check(false,"Guard live fixture selection")
        return
    chat.field.text="Read only the attached text and image. No tools. Give the token in the text and the single most prominent English colour name in the picture."
    await click(chat.send)
    check(service.running_id!=0,"Submit an image and a text excerpt")
    var start=Time.get_ticks_msec()
    while service.running_id and Time.get_ticks_msec()-start<110000:await pause(.15)
    await pause()
    var result=service.chats.messages("studio").back()
    print("Image result ",result.state, " ",result.response.left(152)," ",result.note.left(132))
    check(result.state=="Done" and "blue" in result.response.to_lower() and "LAKE-238" in result.response,"Codex saw both selected attachments")
    check(not chat.attach.visible and not chat.field.text,"Clear sent draft and chips")
    await capture("codex_attachments")
    game.open("message_content",{"task":result})
    await pause()
    check(not "offline" in chat.source_view.text and "LAKE-238" in chat.source_view.text,"Review exact sent content")
    game.back()

