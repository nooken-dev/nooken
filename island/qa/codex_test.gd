extends "res://qa/ui_test.gd"
## Opt-in. Uses the real Codex CLI account with only test data in a private
## QA folder. No personal projects, user-provided documents or connected tools.
var chat
var service
func wait_for_reply()->bool:
    var start=Time.get_ticks_msec()
    while service.running_id:
        if Time.get_ticks_msec()-start>175000:
            service.cancel(service.running_id)
            printerr("Timed out")
            return false
        await create_timer(.16).timeout
    await create_timer(.3).timeout
    var last:Dictionary=db.tasks.studio.back()
    print("Codex ",last.state," time ",((Time.get_ticks_msec()-start)/1000.)," changed ",last.changed.size() if last.changed is Array else 0)
    if last.state!="Done":printerr(last.note.left(240))
    return last.state=="Done"

func exercise():
    if not "--live" in OS.get_cmdline_user_args():
        printerr("Requires --live to use a signed-in Codex account.")
        quit(1)
        return
    await boot()
    service=game.service
    chat=game.modules.studio.prompt
    var path:String=db.project().path.path_join("pier.md")
    var f=FileAccess.open(path,FileAccess.WRITE)
    f.store_string("# Pier journal\n\nHigh tide at 08:42.\n")
    f.close()
    game.use("@otter")
    await create_timer(.36).timeout
    check(not chat.write_for_turn,"Read-only default for local Codex")
    await click(chat.edit)
    check(chat.write_for_turn,"Allow one project edit")
    chat.field.text="In the current test folder only, read pier.md and append a line with the low tide six hours after high tide. Put the time in HH:MM form. Use local files only. Reply with the new line."
    await click(chat.send)
    check(service.running_id!=0 and not chat.write_for_turn,"Real turn submitted from the island, write toggle resets")
    if not service.running_id:
        await done()
        return
    game.close_all()
    await capture("codex_task")
    check(game.ui.task_bar.visible and game.stage.actor_busy,"HUD and otter stay active after closing phone")
    game.modules.studio.activate("paper")
    await click(game.ui.task_bar)
    check(game.mode=="codex" and db.active=="studio","Task button returns to the correct corner")
    var ok=await wait_for_reply()
    check(ok,"Project edit completed")
    if not ok:
        await done()
        return
    check("14:42" in FileAccess.get_file_as_string(path),"Codex changed the actual file")
    await capture("codex_edit")
    var changed=db.tasks.studio.back().get("changed",[])
    check(changed.any(func(path):return path.ends_with("pier.md")),"Identify edited file even for a command-based change")
    if chat.actions.has("diff"):
        chat.actions.diff.emit_signal("pressed")
        await capture("codex_diff")
        check(game.mode=="review_patch" and "14:42" in game.args.diff,"Review the actual patch")
        game.back()
        await create_timer(.32).timeout
    var thread:String=db.project().thread
    check(not thread.is_empty(),"Project retains its conversation")
    var before=FileAccess.get_file_as_bytes(path)
    chat.field.text="What were both tide times? Use just our conversation, no tools. Answer in one short sentence."
    chat.field.grab_focus()
    await keyboard(KEY_ENTER,true)
    check(service.running_id!=0,"Follow-up via Ctrl + Enter")
    var again=await wait_for_reply()
    check(again and db.project().thread==thread and db.tasks.studio.size()==2,"Same conversation resumed")
    var reply:String=db.tasks.studio.back().response
    check(("14:42" in reply or "2:42" in reply) and before==FileAccess.get_file_as_bytes(path),"Read-only follow-up received context, project untouched")
    await capture("codex_reply")
    check(not game.stage.actor_busy and db.prefs("tasks").studio.size()==2,"Final response persisted and agent at rest")
    var original=db.project().chat
    var initial=FileAccess.get_file_as_string(path)
    await click(chat.chat_button)
    await create_timer(.26).timeout
    check(chat.history.forks.has(original),"Can branch a real conversation")
    if chat.history.forks.has(original):
        await click(chat.history.forks[original])
        await create_timer(.3).timeout
        check(game.mode=="codex" and db.project().chat!=original and not db.project().thread,"Starting a branch waits for an explicit message")
        chat.field.text="Use only our conversation without tools. Which two tide times did we discuss? Give both as HH:MM."
        await click(chat.send)
        var continued=await wait_for_reply()
        check(continued and not db.project().thread.is_empty() and db.project().thread!=thread,"Codex created a distinct server thread")
        check("14:42" in db.tasks.studio.back().response and initial==FileAccess.get_file_as_string(path),"Branched task retained context and did not edit")
        await click(chat.chat_button)
        await create_timer(.32).timeout
        await capture("codex_branches")
        await click(chat.history.rows[original])
        await create_timer(.32).timeout
        check(db.project().thread==thread and service.chats.messages("studio").size()==2,"Reselect original conversation")
    game.open("editor",{"relative":"pier.md"})
    await create_timer(2.).timeout
    var work=game.modules.editor
    work.command("qa","window.monaco.editor.getEditors()[0].getValue()")
    await create_timer(.32).timeout
    check(not work.test_events.is_empty() and "14:42" in work.test_events.back(),"Codex changes visible in Monaco")
    await done()

