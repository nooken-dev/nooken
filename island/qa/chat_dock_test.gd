extends "res://qa/ui_test.gd"
## Unsent drafts and a synthetic reply only. Neither run starts a Codex task.
const QUESTION="Can we use the average lunar tide here?"
var chat
var panel
var web
var studio
var base
func pause(seconds:=.24):await create_timer(seconds).timeout
func ready_for(surface:String)->bool:
    return panel.active(surface) and game.mode==surface and is_instance_valid(chat.field)
func no_overlap(room)->bool:
    var panel_rect=preload("res://ui/paint.gd").pixel_rect(panel.panel)
    return room.last_bounds.end.x<=panel_rect.position.x and panel_rect.end.x<=root.size.x+1 and panel_rect.end.y<=root.size.y+1 and chat.send.get_global_rect().end.x<=panel.panel.get_global_rect().end.x

func exercise():
    var args=OS.get_cmdline_user_args()
    await boot(args[1])
    base=args[2]
    web=game.modules.browser
    studio=game.work_corners()
    chat=game.modules.prompt
    panel=chat.desk
    if args[0]=="dock-again":
        await keyboard(KEY_SPACE,true)
        await pause(.7)
        check(ready_for("browser") and panel.size==572 and chat.field.text==QUESTION,
            "Restore the browser, dock width and unsent draft")
        if ready_for("browser"):
            check(not chat.attach.visible and not chat.write_for_turn,"No attachment or write permission is restored")
            check(no_overlap(web),"Restored browser and chat fit without overlap")
        await done()
        return
    game.open("browser",{"url":base+"/doc/5"})
    for attempt in 90:
        if web.active_tab().get("title","").begins_with("Document 5") and not web.active_tab().loading:break
        await pause(.08)
    await click(web.agent)
    await pause(.3)
    check(ready_for("browser") and no_overlap(web),"Open Codex beside the current page")
    if not ready_for("browser"):await done();return
    panel.set_size(120)
    await pause()
    check(panel.size==panel.MIN_SIZE and no_overlap(web),"Respect the compact minimum")
    panel.set_size(572.)
    await pause()
    await click(panel.quote)
    await pause(.5)
    var context: String = chat.files.expand("studio").extra
    check("07:29" in context and "/doc/5" in context and "Private margin" not in context and chat.files.chips.has("@web"),
        "Include only the selected passage and its address")
    chat.field.text=QUESTION
    await click(chat.edit)
    await click(panel.expand)
    await pause()
    check(game.mode=="codex" and chat.field.text==QUESTION and chat.attach.visible and not chat.write_for_turn,
        "The full conversation retains the draft and resets edit permission")
    game.back()
    await pause()
    check(ready_for("browser") and chat.field.text==QUESTION,"Back restores the browser companion")
    web.perform("tray")
    await pause()
    check(not panel.active() and web.side=="tray","The file tray has its own space")
    web.panel("")
    web.perform("codex")
    await pause()
    check(ready_for("browser") and panel.size==572 and no_overlap(web),"Reopen the companion in place")
    if not ready_for("browser"):await done();return
    await click(chat.attach_button)
    await pause()
    check(game.mode=="codex_files","Docked attachment picker opens")
    await click(chat.files.controls.gift_snap)
    await pause()
    await click(chat.files.add_button)
    await pause()
    check(ready_for("browser") and chat.files.expand("studio").photos==[db.objects.gift_snap.asset],
        "Return to the browser with the selected attachment")
    await keyboard(KEY_J,true,true)
    await pause()
    check(not panel.active() and web.last_bounds.size.x==root.size.x,"Restore the full browser width")
    web.perform("codex")
    await pause()
    studio.activate("paper","browser",{"companion":true})
    await pause()
    check(ready_for("browser") and not chat.field.text and not chat.attach.visible and panel.size==panel.DEFAULT_SIZE,
        "Different work corners have independent drafts and sizing")
    studio.resume("studio")
    await pause()
    check(ready_for("browser") and chat.field.text==QUESTION and panel.size==572.,"Resume the correct browser and draft")
    check(game.service.running_id==0,"No signed-in requests made by dock QA")
    await done()
