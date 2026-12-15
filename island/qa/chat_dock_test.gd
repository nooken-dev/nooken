extends "res://qa/editor_test.gd"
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
    desk=game.modules.editor
    web=game.modules.browser
    studio=game.modules.studio
    chat=studio.prompt
    panel=chat.desk
    if args[0]=="dock-again":
        await keyboard(KEY_SPACE,true)
        await pause(.7)
        check(ready_for("editor"),"Resume the same side-by-side surface after restart")
        if ready_for("editor"):
            check(panel.size==572 and chat.field.text==QUESTION,"Restore corner-specific width and draft")
            check(not chat.attach.visible and not chat.write_for_turn,"No previous selection or write permission is restored")
            check(await until(READY,8000)==true and no_overlap(desk),"Editor and dock have separate rectangles on restart")
        await done()
        return
    save("tide.ts","// Sample from the field notebook\nconst period = 12.42\nexport function waterLevel(hour: number) {\n  const t = hour * 2 * Math.PI / period\n  return Math.round(100 * Math.cos(t))\n}\n")
    game.open("editor",{"relative":"tide.ts"})
    var ready=await until(READY,9500)
    check(ready==true,"Workbench is ready")
    if not ready:await done();return
    check(await until("ed?.getValue().includes('const period')")==true,"Actual test file loaded")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'j',code:'KeyJ',ctrlKey:true,shiftKey:true}))")
    await pause()
    check(ready_for("editor"),"Native editor Ctrl Shift J opens Codex beside the code")
    if not ready_for("editor"):await done();return
    check(no_overlap(desk) and chat.field.has_focus(),"Native view shrinks and the composer owns focus")
    panel.set_size(120)
    await pause()
    check(panel.size==panel.MIN_SIZE and no_overlap(desk),"Respect compact minimum width")
    check(await Native.save(game,desk,"workbench.png",OUT+"chat_empty_docked.png"),"Capture the docked workbench")
    panel.set_size(572.)
    await pause()
    await js("ed.setSelection({startLineNumber:2,startColumn:1,endLineNumber:2,endColumn:21})")
    await click(panel.quote)
    await pause(.35)
    var expanded=chat.files.expand("studio")
    check(chat.attach.visible and "const period = 12.42" in expanded.extra and "function" not in expanded.extra,"Include only active selection and file name")
    chat.field.text=QUESTION
    await click(chat.edit)
    await pause()
    check(chat.write_for_turn and no_overlap(desk),"Edit permission visible for a single draft")
    await click(panel.expand)
    await pause()
    check(game.mode=="codex" and chat.field.text==QUESTION and chat.attach.visible and not chat.write_for_turn,"Same draft and chips in full chat, read-only reset")
    game.back()
    await pause()
    check(ready_for("editor") and chat.field.text==QUESTION,"Back returns to the dock")
    if not ready_for("editor"):await done();return
    await click(chat.attach_button)
    await pause()
    check(game.mode=="codex_files","Docked attachment picker opens")
    await click(chat.files.controls.gift_snap)
    await pause()
    await click(chat.files.add_button)
    await pause()
    check(ready_for("editor") and chat.files.expand("studio").photos==[db.objects.gift_snap.asset],"Return from photo picker to editor and Codex")
    if not ready_for("editor"):await done();return
    check(chat.files.chips.size()==2 and chat.files.chips.editor.size.x>=110. and chat.files.chips.gift_snap.size.x>=110.,"All attachment labels have room for a name")
    await click(chat.files.chips.editor)
    await pause()
    check(game.mode=="chat_preview" and chat.files.inspected.text=="const period = 12.42","Inspect the exact text in the draft")
    if game.mode!="chat_preview":await done();return
    chat.files.inspected.text="period = 12.42"
    await click(chat.files.apply_excerpt)
    await pause()
    check(ready_for("editor") and "const" not in chat.files.expand("studio").extra and "period = 12.42" in chat.files.expand("studio").extra and await js("ed.getValue().includes('const period')")==true,"Trim a draft excerpt while keeping the source intact")
    await click(chat.files.chips.gift_snap)
    await pause()
    check(game.mode=="chat_preview" and not chat.files.inspected,"Preview actual image attachment")
    await click(chat.files.apply_excerpt)
    await pause()
    await click(chat.chat_button)
    await pause()
    check(game.mode=="chats" and chat.history.rows.size()==1,"Draft appears in conversation list")
    await click(chat.history.rows.values().front())
    await pause()
    check(ready_for("editor") and chat.field.text==QUESTION,"Conversations also return to the side pane")
    if not ready_for("editor"):await done();return
    var example={"when":Time.get_unix_time_from_system(),"chat":db.project().chat,"state":"Working","model":"Example","note":"Reading…","edit":false,"prompt":"How does the tide function work?","pending":true,"response":""}
    db.tasks.studio=[example]
    game.service.agent_changed.emit("studio")
    await pause(.14)
    example.response="It uses a cosine"
    game.service.agent_changed.emit("studio")
    await pause(.12)
    check(is_instance_valid(chat.latest) and chat.latest.text==example.response,"Streaming updates without replacing the draft")
    example.response="The wave uses a **12.42 hour** period. It starts at high tide.\n\n```typescript\nconst level = Math.cos(hour * 2 * Math.PI / period)\n```\n\n- At the start, the height is 100.\n- Half a cycle later, it is −100."
    example.pending=false
    example.state="Done"
    game.service.agent_changed.emit("studio")
    await pause()
    check(chat.actions.has("save") and no_overlap(desk),"Completed answer in the same pane")
    check(await Native.save(game,desk,"workbench.png",OUT+("chat_side_small.png" if root.size.x<1200 else "chat_side.png")),"Capture the finished editor beside the chat fixture")
    db.tasks.studio.clear()
    await keyboard(KEY_J,true,true)
    await pause()
    check(not panel.active() and desk.last_bounds.size.x==root.size.x,"Toggle back to full-width code")
    game.open("browser",{"url":base+"/doc/5"})
    for _i in 90:
        if web.active_tab().get("title","").begins_with("Document 5") and not web.active_tab().loading:break
        await pause(.08)
    await click(web.agent)
    await pause()
    check(ready_for("browser") and no_overlap(web),"Click browser Codex button beside the active page")
    if not ready_for("browser"):await done();return
    await click(panel.quote)
    await pause(.5)
    var context:String=chat.files.expand("studio").extra
    check("07:29" in context and "/doc/5" in context and "Private margin" not in context and "const period" not in context and "period = 12.42" in context and chat.files.chips.has("@web") and chat.files.chips.has("editor"),"Add just the selected passage and source alongside the reviewed code")
    check(chat.field.text==QUESTION and not game.service.running_id,"No prompt auto-sends when taking a clipping")
    web.perform("tray")
    await pause()
    check(not panel.active() and web.side=="tray","Browser rail replaces the companion without overlap")
    web.panel("")
    web.toggle_split()
    await pause()
    check(desk.paired,"Side editor resumed")
    web.perform("codex")
    await pause()
    var wide:bool=root.size.x>=1600
    check(ready_for("browser") and desk.paired==wide,"Use all three panes where they fit, suspend editor in narrow windows")
    if not ready_for("browser"):await done();return
    if wide:
        check(panel.code_quote.visible and web.sash.visible and no_overlap(web) and no_overlap(desk) and not desk.last_bounds.intersects(web.last_bounds),"Separate native website, editor and Codex rectangles")
        await js("ed.setSelection({startLineNumber:3,startColumn:1,endLineNumber:4,endColumn:40})")
        await click(panel.code_quote)
        await pause(.4)
        context=chat.files.expand("studio").extra
        check("07:29" in context and "export function waterLevel" in context and "period = 12.42" not in context and chat.field.text==QUESTION,"Replace the code selection while keeping the page and unsent question")
        check(ready_for("browser") and chat.field.has_focus() and not game.service.running_id,"Selecting from the paired editor returns the caret to the draft")
        check(await Native.save(game,web,"browser.png",OUT+"three_panes.png"),"Capture working website and code beside Codex")
        for value in [.34,.64,.49]:
            web._move_split(value)
            await pause(.16)
            check(web.last_bounds.size.x>=440 and desk.last_bounds.size.x>=500 and no_overlap(desk) and not desk.last_bounds.intersects(web.last_bounds),"Keep usable pane widths during divider drag")
        panel.set_size(784.,false)
        await pause()
        check((desk.paired and no_overlap(desk) or not desk.paired and not panel.code_quote.visible) and no_overlap(web),"Growing the chat cannot cover either native viewport")
        panel.set_size(572.)
        await pause()
        check(desk.paired and panel.code_quote.visible and no_overlap(desk),"Restoring the width brings the three surfaces back")
        await click(web.split_btn)
        await pause()
        check(ready_for("browser") and not desk.paired and not panel.code_quote.visible,"Close just the editor without losing chat")
        await click(web.split_btn)
        await pause()
        check(ready_for("browser") and desk.paired and db.project().resume.get("companion",false) and db.project().resume.get("paired",false),"Reopen editor and remember the arrangement")
    else:
        check(not panel.code_quote.visible and no_overlap(web),"No hidden editor actions on the narrow layout")
    await click(panel.shut)
    await pause()
    check(desk.paired and desk.showing and not panel.active(),"Recover side editor on close")
    game.open("editor",{"companion":true})
    await pause()
    studio.activate("paper","editor",{"companion":true})
    await pause()
    check(ready_for("editor") and not chat.field.text and not chat.attach.visible and panel.size==panel.DEFAULT_SIZE,"No drafts, selections or sizing cross projects")
    studio.resume("studio")
    await pause()
    check(ready_for("editor") and chat.field.text==QUESTION and panel.size==572,"Resume the correct chat and editor")
    check(game.service.running_id==0,"No signed-in requests made by dock QA")
    await done()

