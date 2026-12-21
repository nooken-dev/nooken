extends "res://qa/turns_test.gd"
## Exercise the real composer and callbacks with synthetic local CLI events.
## The stand-in is installed only during synchronous requests and dispatch.
class Offline:
    extends Streams
    var catalogues := []
    func start(kind, payload):
        if kind != "models": return super.start(kind, payload)
        catalogues.append(JSON.parse_string(payload).project)
        return JSON.stringify({"id":92000+catalogues.size()})

func settle():
    await process_frame
    await process_frame
    await process_frame

func exercise():
    await boot()
    streams = Offline.new()
    streams.real = db.native
    db.info.apps.codex = true
    jobs = game.service
    chat = game.modules.prompt
    logbook = chat.monitor
    await navigate()
    await drafts()
    await models()
    await done()

func navigate():
    game.open("codex")
    chat.field.text = "Remember the north pier"
    chat.files.add_editor("studio",{"file":"north.txt","selection":"North only"})
    chat.start.pressed.emit()
    var north: String = db.project().chats.keys()[0]
    chat.field.text = "South pier tide"
    send_offline()
    var south: String = db.project().chat
    chat.field.text = "Follow up on south"
    chat.files.add_editor("studio",{"file":"south.txt","selection":"South only"})
    chat.chat_button.pressed.emit()
    var history = chat.history
    history.rows[north].pressed.emit()
    await settle()
    check(game.mode=="codex" and db.project().chat==north,"Read a different draft while the same corner is working")
    if game.mode!="codex":return
    check(chat.field.text=="Remember the north pier" and chat.files.expand("studio").labels==["north.txt"],"Selected draft keeps its own attachment")
    check(chat.send.disabled and chat.send.text!="Stop" and chat.elsewhere.visible,"A different conversation links to the running task and cannot send or stop it")
    send_offline()
    check(streams.stopped.is_empty() and streams.launches.size()==1 and jobs.turn_id("studio")==91001,"Stale submit cannot stop or replace another chat's turn")
    streams.reply(1,{"thread":"south-thread","item":"a","delta":"Working on south","state":"Thinking"})
    flush()
    await settle()
    check(db.project().thread=="" and db.project().chats[south].thread=="south-thread" and not jobs.chats.messages("studio"),"Late thread and tokens stay on the task's original conversation")
    chat.field.text = "An unsent request about sea glass"
    chat.write_for_turn = true
    game.open_project("studio","codex",{"chat":south})
    await settle()
    check(db.project().chat==south and chat.field.text=="Follow up on south" and chat.files.expand("studio").labels==["south.txt"] and not chat.write_for_turn,"Direct link restores the right draft and resets edit permission")
    check(chat.send.text=="Stop" and is_instance_valid(chat.latest) and chat.latest.text=="Working on south","Linked active chat displays its own stream and Stop")
    chat.chat_button.pressed.emit()
    history.query.text="sea glass"
    history.query.text_changed.emit(history.query.text)
    check(history.rows.size()==1 and history.rows.has(north),"Chat search matches edited draft text")
    history.query.text=""
    history.query.text_changed.emit(history.query.text)
    history.rows[north].pressed.emit()
    await settle()
    check(game.mode=="codex" and db.project().chat==north,"Returning through Chats consumes the earlier direct link only once")
    if game.mode!="codex":return
    streams.reply(1,{"response":"South complete","thread":"south-thread"},"complete")
    flush()
    await settle()
    check(jobs.unseen.has("studio") and chat.elsewhere.visible and not chat.send.disabled,"A reply to another chat stays unread and unlocks an empty draft's composer")
    check(chat.field.text=="An unsent request about sea glass" and chat.files.expand("studio").labels==["north.txt"],"Background completion leaves the visible draft and selection intact")
    send_offline()
    check(streams.launches.size()==2 and streams.launches.back().thread=="" and "North only" in streams.launches.back().prompt and "South only" not in streams.launches.back().prompt,"Next message uses only the selected thread and reviewed excerpt")
    check(jobs.unseen.has("studio") and jobs.unseen.studio.chat==south,"Starting a different chat leaves the earlier reply unread")
    chat.elsewhere.pressed.emit()
    var additional = logbook.entries.find_children("*","Button",true,false).filter(func(b):return b.get_meta("chat","")==south)
    check(additional.size()==1,"The task list offers direct access to an unread chat behind a running task")
    game.back()
    chat.field.text = "Keep this as a draft"
    chat.send.button_down.emit()
    streams.reply(2,{"response":"North complete","thread":"north-thread"},"complete")
    flush()
    check(jobs.update_count()==2 and jobs.has_update("studio",south) and jobs.has_update("studio",north),"Two conversations in a single corner each have a reply badge")
    send_offline()
    check(streams.launches.size()==2 and chat.field.text=="Keep this as a draft","A late click on Stop cannot send the next draft")
    await settle()
    check(jobs.unseen.has("studio") and jobs.unseen.studio.chat==south,"Reading the newest response preserves an older unread conversation")
    logbook.view_chat("studio")
    await settle()
    check(db.project().chat==south and jobs.unseen.is_empty(),"Opening the update follows its exact chat and clears only that badge")
    game.open_project("studio","codex",{"latest_task":true})
    check(db.project().chat==north and chat.field.text=="Keep this as a draft","Latest task navigation still follows the actual last turn")
    var reuse = chat.feed.find_children("*","Button",true,false).filter(func(b):return b.tooltip_text=="Use as draft")
    if reuse: reuse[0].pressed.emit()
    check(reuse.size()==1 and "Keep this as a draft" in chat.field.text and "sea glass" in chat.field.text and "North only" not in chat.field.text,"Reusing a prompt preserves unsent text and leaves out earlier attachments")
    chat.field.text = "New task"
    send_offline()
    db.native=streams
    jobs.stop_turn("studio",91002)
    db.native=streams.real
    check(streams.stopped.is_empty() and jobs.turn_id("studio")==91003,"A stale Stop from an old task row cannot cancel the next task")
    chat.send.button_down.emit()
    chat.field.text="Keep another draft"
    streams.reply(3,{"response":"Done"},"complete")
    flush()
    await settle()
    send_offline()
    check(streams.launches.size()==3 and chat.field.text=="Keep another draft","Releasing Stop after a full UI refresh never submits the draft")
    game.close_all()

func drafts():
    game.open_project("paper","codex")
    chat.files.add_editor("paper",{"file":"notes.txt","selection":"First"})
    chat.files.render("paper",chat.attach)
    var old_chip=chat.files.chips.editor
    var remove=old_chip.get_parent().get_child(1)
    chat.start.pressed.emit()
    var first: String = db.project().chats.keys()[0]
    check(first and db.project().chat=="" and not chat.attach.visible,"A draft with attachments and no text gets its own conversation")
    chat.files.add_editor("paper",{"file":"notes.txt","selection":"Second"})
    chat.files.render("paper",chat.attach)
    remove.pressed.emit()
    check("Second" in chat.files.expand("paper").extra,"An old attachment control cannot remove the same file in another draft")
    chat.field.text="Second draft"
    game.open_project("paper","codex",{"chat":first})
    check(chat.field.text=="" and "First" in chat.files.expand("paper").extra,"Returning to an attachment-only chat restores only its selected excerpt")
    chat.field.text="Unsent notes"
    game.open_project("paper","codex",{"chat":"missing"})
    await settle()
    check(game.mode=="chats" and db.project().chats[first].draft=="Unsent notes","An obsolete chat link returns to the chooser instead of exposing a different conversation")
    if game.mode!="chats":return
    chat.history.rows[first].pressed.emit()
    var long_draft = "海".repeat(44000)
    chat.field.text=long_draft
    chat.chat_button.pressed.emit()
    chat.history.rows[first].pressed.emit()
    check(chat.field.text==long_draft and db.prefs("projects").paper.chats[first].get("draft","")=="Unsent notes","Oversized drafts survive navigation and preserve the last valid saved text")
    chat.field.text="Shortened draft"
    chat.chat_button.pressed.emit()
    chat.history.rows[first].pressed.emit()
    check(chat.field.text=="Shortened draft" and db.prefs("projects").paper.chats[first].draft=="Shortened draft","Shortening the long draft saves the current text again")
    game.close_all()

func open_models(key:String):
    db.native=streams
    game.open_project(key,"models")
    db.native=streams.real

func models():
    open_models("studio")
    open_models("paper")
    check(streams.catalogues==[db.projects.studio.path,db.projects.paper.path],"Each project requests models for its own folder")
    streams.queue.append({"id":92001,"phase":"complete","data":{"models":[{"model":"bay","name":"Bay","efforts":[]}]}})
    flush()
    var history = chat.history
    check(not history.model_cards.has("bay") and history.waiting,"A late model response cannot populate another corner's picker")
    streams.queue.append({"id":92002,"phase":"complete","data":{"models":[{"model":"paper","name":"Paper","efforts":[]}]}})
    flush()
    await settle()
    check(history.model_cards.has("paper") and not history.waiting,"The selected project's catalogue remains available")
    game.close_all()
