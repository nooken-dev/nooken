extends RefCounted
## Opt-in real CLI test. Use a disposable profile with a provider and the
## bay-sample skill. No account or credentials belong in the exported game.
var game
var db
var tree:SceneTree
var verify:Callable
var f8:Callable
var tap:Callable
var output:String
var chat
var jobs

func run(controller,check_result:Callable,press_f8:Callable,click_button:Callable,folder:String):
    game=controller
    tree=game.get_tree()
    db=game.db
    verify=check_result
    f8=press_f8
    tap=click_button
    output=folder
    var config:=OS.get_environment("CLAUDE_CONFIG_DIR")
    if not game.qa_path or OS.get_environment("PUFFIN_CLAUDE_LIVE_QA")!="1" or not config.is_absolute_path() \
            or not FileAccess.file_exists(config.path_join(".puffin-qa")):
        verify.call(false,"An isolated Claude QA profile is required")
        return
    var settings:=config.path_join("settings.json")
    var before:=FileAccess.get_sha256(settings)
    game.force_input=true
    if OS.get_name()=="macOS" and OS.get_environment("PUFFIN_QA_PROJECTING")=="1":
        game.monitors.mac_desktop.projecting=true
    chat=game.modules.studio.prompt
    jobs=game.service
    verify.call(db.info.apps.get("claude",false),"Installed Claude Code available from the game")
    await f8.call()
    await wait_ui()
    if not await press_named("LaunchClaude") or not await press_named("ClaudeNew"):
        return
    verify.call(game.mode=="codex" and chat.claude and chat.field.is_visible_in_tree(),"Launcher opens the native Claude composer")
    if game.mode!="codex" or not chat.claude:
        return
    if not await send_turn("Remember the word STARFISH in this chat. Do not use tools. Answer only with the number equal to 440 plus 255.","695"):
        return
    var first:Dictionary=jobs.chats.messages(db.active).back()
    var session:String=first.thread
    var id:String=first.chat
    verify.call(first.get("item") is String and first.item!="","Live response chunks reached the editor")
    verify.call(session.length()==36 and first.provider=="claude" and first.model!="","Reply belongs to a real Claude Code session and model")
    verify.call("bay-sample" in first.get("skills",[]),"Claude loaded the existing profile skill")
    if OS.get_environment("PUFFIN_QA_MCP"):
        verify.call(OS.get_environment("PUFFIN_QA_MCP") in first.get("mcp_servers",[]),"Claude loaded the existing MCP fixture")
    await tap.call(chat.model_button)
    await wait_ui()
    verify.call(game.mode=="claude_profile","Profile opens without launching an external window")
    await capture("claude-profile")
    game.back()
    await wait_ui()
    await tap.call(chat.start)
    await wait_ui()
    verify.call(jobs.chats.messages(db.active).is_empty() and chat.claude,"New chat stays in Claude")
    game.close_all()
    await wait_ui()
    await f8.call()
    await wait_ui()
    if not await press_named("LaunchClaude") or not await press_named("ClaudeHistory"):
        return
    var history=chat.history
    verify.call(game.mode=="chats" and history.rows.has(id),"Native chat history retains the first conversation")
    if game.mode!="chats" or not history.rows.has(id):
        return
    await tap.call(history.rows[id])
    await wait_ui()
    verify.call(chat.claude and jobs.chats.current(db.active).thread==session,"Choosing history restores the original session")
    if not await send_turn("Without using tools, reply with only the word I asked you to remember.","STARFISH"):
        return
    verify.call(jobs.chats.messages(db.active).size()==2 and jobs.chats.messages(db.active).back().thread==session,
        "Follow-up continues the same thread")
    var saved=db.prefs("tasks")[db.active]
    verify.call(saved.size()==2 and saved.back().thread==session and saved.back().provider=="claude" \
            and not saved.back().pending,"Both messages were saved with the provider and original session")
    await capture("claude-chat")
    var external:=OS.get_environment("PUFFIN_QA_THREAD")
    if external:
        await tap.call(chat.chat_button)
        await wait_ui()
        var end:=Time.get_ticks_msec()+5000
        while not history.chat_list.find_child("Local_"+external,true,false) and Time.get_ticks_msec()<end:
            await tree.process_frame
        var button=history.chat_list.find_child("Local_"+external,true,false)
        verify.call(is_instance_valid(button),"Separate pre-existing CLI conversation is discoverable")
        if button:
            await capture("claude-history")
            await tap.call(button)
            await wait_ui()
            verify.call(game.mode=="codex" and jobs.chats.current(db.active).thread==external and jobs.chats.messages(db.active).size()>0,
                "Opening the existing conversation renders saved messages")
            if game.mode=="codex" and jobs.chats.current(db.active).thread==external:
                await send_turn("What word did I ask you to remember? Use no tools. Respond only with that word.","STARFISH")
                verify.call(jobs.chats.current(db.active).thread==external,"Conversation created outside Puffin Bay continues with its original UUID")
    verify.call(FileAccess.get_sha256(settings)==before and not before.is_empty(),"Existing Claude settings preserved")

func capture(tag:String):
    await wait_ui()
    await RenderingServer.frame_post_draw
    game.get_viewport().get_texture().get_image().save_png(output.path_join(tag+".png"))

func wait_ui():
    await tree.create_timer(.48).timeout

func press_named(id:String)->bool:
    var button=game.monitors.controls.root.find_child(id,true,false)
    var found:bool=is_instance_valid(button) and button.is_visible_in_tree()
    verify.call(found,"Picker shows "+id)
    if found:
        await tap.call(button)
        await wait_ui()
    return found

func send_turn(prompt:String,expected:String)->bool:
    var count:int=jobs.chats.messages(db.active).size()
    chat.field.text=prompt
    await tree.process_frame
    await tap.call(chat.send)
    var deadline:=Time.get_ticks_msec()+65000
    while jobs.turns.has(db.active) and Time.get_ticks_msec()<deadline:
        await tree.create_timer(.08).timeout
    await wait_ui()
    var messages:Array=jobs.chats.messages(db.active)
    var sent:bool=messages.size()==count+1
    verify.call(sent,"Clicking Send submitted one message")
    if not sent:return false
    var reply:Dictionary=messages.back()
    var ok:bool=reply.state=="Done" and expected in reply.response.to_upper()
    verify.call(ok,"Claude answered correctly in the native conversation")
    if not ok:
        printerr("Turn status ",reply.state,". ",reply.note.left(190))
        return false
    verify.call(visible_reply(chat.feed.get_child(-1),expected),"The response is visible in the conversation feed")
    return true

func visible_reply(node:Node,expected:String)->bool:
    if node is RichTextLabel and node.is_visible_in_tree() and expected in node.get_parsed_text().to_upper():return true
    for child in node.get_children():
        if visible_reply(child,expected):return true
    return false
