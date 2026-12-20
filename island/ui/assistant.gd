extends Node
## Chat view shared by Pip, the phone and each desk. Only Send starts a turn.
## The corner ID is captured by services.gd so a reply stays in its own chat.
const U=preload("res://ui/paint.gd")
const Reply=preload("res://ui/reply.gd")
const CLAUDE_TINT=&"assistant.claude_tint"
var app
var ui
var db
var jobs
var field:TextEdit
var scroll:ScrollContainer
var feed:VBoxContainer
var send:Button
var edit:Button
var start:Button
var status:Label
var note:Label
var latest:RichTextLabel
var stream_badge:Label
var stream_model:Label
var compose:VBoxContainer
var attach:PanelContainer
var history=preload("res://ui/conversations.gd").new()
var monitor=preload("res://ui/task_log.gd").new()
var activity=preload("res://ui/turn_details.gd").new()
var desk=preload("res://ui/chat_dock.gd").new()
var elsewhere:Button
var files=preload("res://ui/chat_files.gd").new()
var chat_name:Label
var chat_button:Button
var model_button:Button
var attach_button:Button
var editor_button:Button
var actions:={}
var source_view:TextEdit
var write_for_turn:=false
var key:=""
var claude:=false
var other_folder:=""
var _chat_id:=""
var _shown_turn:=0
var _pressed_turn:=-1
var _previous_count:=-1
var _last_streamed:=""
var _refresh:=false
var _snap:=false
var _last_limit:=24

func setup(controller):
    app=controller;ui=app.ui;db=app.db;jobs=app.service
    monitor.setup(self)
    activity.setup(self)
    desk.setup(self)
    history.setup(app,self)
    files.setup(app,self)
    app.pages["codex"]=conversation
    app.pages["message_content"]=_content
    jobs.agent_changed.connect(_on_reply)
    app.screen_change.connect(_screen)

func _screen(before:String,_after:String):
    if desk.active():
        desk.leave()
        return
    if before!="codex":return
    save_draft()
    clear_session()

func clear_session():
    write_for_turn=false
    claude=false
    other_folder=""
    editor_button=null
    _last_limit=24
    key="";field=null;scroll=null;feed=null;status=null;note=null;latest=null
    _chat_id=""
    _pressed_turn=-1
    elsewhere=null
    _refresh=false

func follow_task():
    app.open("codex_tasks")

func begin_composer():
    _chat_id=db.projects[key].chat
    claude=jobs.chats.provider(key)=="claude"
    other_folder=jobs.chats.current(key).get("source_folder","") if claude else ""
    if other_folder==db.projects[key].path:other_folder=""
    jobs.mark_read(key,_chat_id)

func add_switch(parent:Control,compact:=false):
    if not claude and not db.info.apps.has("claude"):return
    var label:="Codex" if claude else "Claude"
    var button=U.button(parent,"" if compact else label,_switch.bind(label.to_lower()),U.FOG if compact else U.WHITE,U.PINE,
        ui.badge("agent" if claude else "claude"),U.TOOL)
    if compact:U.min_width(button, U.COMPACT)
    button.name=label+"Switch"
    button.accessibility_name="Switch to "+label
    button.tooltip_text=button.accessibility_name+". Your draft stays in this chat."

func _switch(provider:String):
    if not _current() or provider==jobs.chats.provider(key):return
    if not desk.active():
        # The normal screen change saves the outgoing draft before selection.
        app.open("codex",{"provider":provider})
        return
    save_draft()
    clear_session()
    jobs.chats.switch_provider(db.active,provider)
    db.persist("projects",db.projects)
    desk.remount()

func add_model_button(parent:Control,compact:=false):
    var project:Dictionary=db.project()
    var label:String="Profile" if claude else project.get("model","")
    if not claude and project.get("effort",""):label+=" · "+project.effort
    model_button=U.button(parent,label if label else "Model",app.open.bind("claude_profile" if claude else "models"),
        U.FOG,U.INK,"settings",U.TOOL)
    model_button.clip_text=true
    if compact:U.stretch(model_button)
    else:model_button.custom_minimum_size.x=clampf(label.length()*9.+56.,126.,248.)
    if claude:
        model_button.name="ClaudeProfile"
        model_button.tooltip_text="Claude Code model, skills and MCP servers"
    else:model_button.tooltip_text=label if label else "Use your local Codex settings"

func _current()->bool:
    return key==db.active and _matches_selection()

func _matches_selection()->bool:
    # Before the first message both providers can have an empty chat ID.
    return is_instance_valid(field) and key!="" and db.projects[key].chat==_chat_id and claude==(jobs.chats.provider(key)=="claude")

func _owns_turn()->bool:
    return jobs.turns.has(key) and jobs.turns[key].task.chat==_chat_id

func save_draft():
    if not _matches_selection():return
    var addr=files.address(key)
    var old:String=jobs.chats.draft(key,_chat_id)
    if not _chat_id and not field.text.strip_edges() and files.tray(key):
        # An attachment without a message still belongs to this draft alone.
        jobs.chats.create(key,files.tray(key)[0].title)
    elif field.text==old:return
    if not jobs.chats.keep_draft(key,field.text):
        app.toast.call_deferred("Draft over 128 KiB. Shorten it before you quit to save these changes.","help")
    _chat_id=db.projects[key].chat
    files.relocate(addr,key)
    db.persist("projects",db.projects)

func conversation(params:Dictionary):
    key=db.active
    jobs.chats.ensure(key)
    if params.has("provider"):jobs.chats.switch_provider(key,params.provider)
    var target:String=params.get("chat","")
    if params.get("latest_task",false) and db.tasks.get(key,[]):
        target=db.tasks[key].back().get("chat","")
    if params.get("new_chat",false):
        jobs.chats.select(key,"")
    elif target:
        if db.project().chats.has(target):
            jobs.chats.select(key,target)
        else:
            app.open("chats",{},false)
            app.toast("This chat is no longer in this corner.","agent")
            return
    if params.has("provider") or target or params.get("new_chat",false):
        db.persist("projects",db.projects)
    if params.get("file","") or params.get("selection",""):
        files.add_editor(key,params)
    # History and attachment pickers return to the current selection. A link
    # must never select the old conversation again when navigating back.
    app.args={}
    begin_composer()
    var root=ui.window("Claude Code" if claude else "Pip chat",928,888,"Project chat" if claude else "Powered by Codex",true)
    var header=root.get_child(0)
    var tasks=U.button(header,"Tasks",follow_task,U.FOG,U.INK,"work", U.TOOL)
    header.move_child(tasks,-2)
    chat_button=U.button(header,"Chats",app.open.bind("chats"),U.FOG,U.INK,"history", U.TOOL)
    header.move_child(chat_button,-2)
    var editor_name = db.info.apps.get("editor")
    if app.feeds.nested:editor_name="Mousepad"
    elif OS.get_name()=="macOS":editor_name="VS Code"
    if editor_name:
        editor_button=U.button(header,editor_name,app.open.bind("editor"),U.MINT,U.PINE,"terminal", U.TOOL)
        header.move_child(editor_button,-2)
    var desktop=U.button(header,"T3 Code",app.open.bind("t3"),U.WHITE,U.INK,ui.badge("t3"), U.TOOL)
    desktop.name="UseDesktopT3"
    desktop.tooltip_text="Open T3 Code. Your conversations stay here."
    header.move_child(desktop,-2)
    var card=U.sheet(root,CLAUDE_TINT if claude else U.MINT,U.R_CARD,U.MD,U.SM)
    var bar=U.row(card)
    U.texture(bar,ui.badge("claude") if claude else U.Art.icon("otter",0),72)
    var identity=U.col(bar,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(identity)
    var title=U.row(identity,U.SM)
    U.trim(U.txt(title,db.project().name,U.LEAD,U.DARK,U.HEAVY))
    status=U.txt(title,"",U.SMALL,U.PINE,U.HEAVY)
    chat_name=U.trim(U.txt(identity,"",U.SMALL,U.PINE))
    note=U.trim(U.txt(identity,"",U.SMALL,U.SOFT,U.REGULAR))
    add_switch(bar)
    activity.add_button(bar)
    if app.work_corners():
        U.round_btn(bar,"work","Switch work corners",app.open.bind("projects"),U.TOOL,U.WHITE)
    start=U.round_btn(bar,"plus","New conversation in this corner",_new_chat,U.TOOL,U.WHITE)
    elsewhere=U.button(root,"Other tasks",follow_task,U.SUN,U.INK,"agent",U.TOOL)
    elsewhere.clip_text=true
    scroll=U.scroll(root,228.)
    feed=U.col(scroll,U.MD)
    U.stretch(feed)
    compose=U.col(root,U.SM)
    attach=U.sheet(compose,U.SEA,U.R_CONTROL,U.MD,U.XS)
    files.render(key,attach)
    field=U.text_box(compose,"Ask about this project or describe a change…",U.EDIT_SHORT,"Message")
    field.text=jobs.chats.draft(key,_chat_id)
    field.caret_blink=true
    var controls=U.row(compose,U.SM)
    attach_button=U.round_btn(controls,"plus","Attach an island file",app.open.bind("codex_files"),U.LARGE,U.MINT,U.PINE)
    add_model_button(controls)
    edit=U.button(controls,"Read only",_toggle,U.FOG,U.INK,"lock", U.ACTION)
    var tips=U.trim(U.txt(controls,"",U.SMALL,U.SOFT,U.REGULAR))
    tips.name="policy"
    send=submit_button(controls,U.LARGE)
    finish_composer()

func finish_composer():
    if claude:
        field.name="ClaudePrompt"
        send.name="ClaudeSend"
        chat_button.name="ClaudeChats"
        start.name="ClaudeNewChat"
    note.mouse_filter=Control.MOUSE_FILTER_PASS
    _messages(true)
    _set_buttons()
    field.grab_focus()
    field.set_caret_line(field.get_line_count()-1)
    field.set_caret_column(field.get_line(field.get_caret_line()).length())

func _toggle():
    if other_folder:return
    write_for_turn=not write_for_turn
    _set_buttons()
    field.grab_focus()

func _set_buttons():
    if not key or not is_instance_valid(send):return
    var busy:bool=jobs.turns.has(key)
    var mine:=_owns_turn()
    activity.update_button()
    _shown_turn=jobs.turn_id(key) if mine else 0
    var recent:Array=jobs.chats.messages(key)
    var chat:Dictionary=jobs.chats.current(key)
    chat_name.text=chat.get("name","New conversation")
    chat_name.tooltip_text=chat_name.text
    start.disabled=busy
    model_button.disabled=busy and not claude
    edit.disabled=not other_folder.is_empty()
    if edit.disabled:write_for_turn=false
    if is_instance_valid(editor_button):editor_button.disabled=edit.disabled
    edit.text=("Ask to edit" if claude else "Can edit project") if write_for_turn else "Read only"
    if edit.get_meta(&"write_allowed",not write_for_turn)!=write_for_turn:
        edit.set_meta(&"write_allowed",write_for_turn)
        var legend:=U.ACTIVE_INK if write_for_turn else U.INK
        U.glyph_icon(edit,"edit" if write_for_turn else "lock",legend)
        U.style_button(edit,U.ACTIVE if write_for_turn else U.FACE,legend,U.R_CONTROL,U.MD)
    if other_folder:
        edit.tooltip_text="This chat started in another folder. Open that folder in its own work corner to edit."
    elif write_for_turn:edit.tooltip_text="Switch back to read-only mode."
    elif claude:edit.tooltip_text="Let Claude ask to edit project files or use MCP tools for this turn. Review each request before allowing it."
    else:edit.tooltip_text="Allow Codex to edit files in this project for this turn only."
    var hint=edit.get_parent().get_node("policy")
    hint.text=("" if write_for_turn else "Ctrl ↵") if desk.active() else ("File changes allowed for this turn" if write_for_turn else "Ctrl + Enter to send")
    if claude and write_for_turn and not desk.active():hint.text="Review each edit and MCP tool request"
    if busy and not mine:
        hint.text="Draft only" if desk.active() else "Another chat is working in this corner"
    if mine:
        hint.text="" if desk.active() else "Draft your next message while you wait"
        if is_instance_valid(stream_badge):stream_badge.text=jobs.summary(key)
        if is_instance_valid(stream_model):stream_model.text=jobs.turns[key].task.get("model","")
    _others()
    var stopping:bool=mine and jobs.turns[key].stopping
    send.text=("Stopping…" if stopping else "Stop") if mine else "Send"
    send.disabled=stopping or (busy and not mine)
    send.tooltip_text="Stop this task" if mine else ("Wait for the other chat in this corner." if busy else "Send    Ctrl + Enter")
    if send.get_meta(&"stoppable",not mine)!=mine:
        send.set_meta(&"stoppable",mine)
        U.glyph_icon(send,"stop" if mine else "send",U.ACTIVE_INK)
        U.style_button(send,U.DANGER_FILL if mine else U.ACTIVE,U.ACTIVE_INK,U.R_CONTROL,U.XL)
    var installed:bool=db.info.apps.get("claude" if claude else "codex",false)
    status.text=jobs.summary(key) if mine else ("Ready" if installed else "Not installed")
    if not mine and recent:status.text=recent.back().state
    note.tooltip_text=db.projects[key].path
    note.text=recent.back().note.left(175) if mine and recent else db.project_path_label(db.projects[key].path)
    if mine and jobs.turns[key].get("question",{}):
        note.text=jobs.turns[key].question.questions[0].question
        hint.text="Answer above to continue"
    if not installed:
        note.text="Install Claude Code on this computer." if claude else "Install the Codex CLI and sign in on this computer."
    if other_folder:
        note.text="Other folder   ·   "+db.project_path_label(other_folder)
        note.tooltip_text=other_folder+"\n"+edit.tooltip_text

func _others():
    if not is_instance_valid(elsewhere):return
    var others:int=jobs.turns.size()-int(jobs.turns.has(key))
    var updates:int=jobs.unseen.size()-int(jobs.unseen.has(key))
    var other_chat:bool=jobs.turns.has(key) and not _owns_turn()
    var unread:bool=jobs.unseen.has(key)
    elsewhere.visible=other_chat or unread or others+updates>0
    if not elsewhere.visible:return
    var summary:=[]
    if other_chat:summary.append("Working in another chat")
    if unread:summary.append("New reply in this corner")
    if others:summary.append("%d active elsewhere"%others)
    if updates:summary.append("%d new elsewhere"%updates)
    elsewhere.text="Tasks    ·    "+"   ·   ".join(summary)+"    ›"

func _new_chat():
    if not jobs.turns.has(key):_open_chat("")

func _open_chat(target:String):
    if not _current() or (target and not db.project().chats.has(target)):return
    if target and db.project().chats[target].get("provider","codex")!=jobs.chats.provider(key):
        app.open("codex",{"chat":target},false)
        return
    save_draft()
    jobs.chats.select(key,target)
    begin_composer()
    db.persist("projects",db.projects)
    write_for_turn=false
    _last_limit=24
    field.text=jobs.chats.draft(key,_chat_id)
    files.render(key,attach)
    _messages(true)
    _set_buttons()
    field.grab_focus()

func submit_button(parent:Control,height:StringName)->Button:
    var button=U.button(parent,"Send",Callable(),U.PINE,U.WHITE,"send",height)
    # Capture the action on press. A completion before release must never
    # turn a Stop click into a Send of the player's next unsent draft.
    button.button_down.connect(func():_pressed_turn=_shown_turn)
    button.pressed.connect(_submit.bind(button))
    return button

func _submit(source:Button):
    var expected:=_pressed_turn if _pressed_turn>=0 else _shown_turn
    _pressed_turn=-1
    if source!=send or source.disabled or not _current():return
    if expected:
        if _owns_turn():jobs.stop_turn(key,expected)
        return
    send_prompt()

func send_prompt():
    if not _current():return
    if jobs.turns.has(key):
        app.toast("Wait for the current turn in this corner.","agent")
        return
    var text=field.text.strip_edges()
    if not text:
        app.toast("Write a message for Claude." if claude else "Write a message for Codex.","agent")
        field.grab_focus()
        return
    var snapshot=files.expand(key)
    var plain=text
    text+=snapshot.extra
    if text.to_utf8_buffer().size()>64000:
        app.toast("This message is over 64 KB. Select a shorter excerpt.","help")
        return
    var addr=files.address(key)
    var error:String=jobs.agent(text,write_for_turn and other_folder.is_empty(),snapshot.photos,snapshot.labels,plain)
    if error:app.toast(error,"help");return
    _chat_id=db.project().chat
    files.trays.erase(addr)
    field.clear()
    write_for_turn=false
    files.render(key,attach)
    _messages(true)
    _set_buttons()
    ui.agent_status(key)

func _on_reply(project:String):
    if not key or not is_instance_valid(feed) or (app.mode!="codex" and not desk.active(app.mode)):return
    if project!=key:
        _others()
        return
    # Batch token bursts and apply them once per rendered frame.
    if not _refresh:
        _refresh=true
        _sync.call_deferred()

func _sync():
    _refresh=false
    if not key or not is_instance_valid(feed) or (app.mode!="codex" and not desk.active(app.mode)):return
    var entries:Array=jobs.chats.messages(key)
    if not _current():return
    var updated:bool=jobs.has_update(key,_chat_id)
    if updated:jobs.mark_read(key,_chat_id)
    if not entries or (not updated and not _owns_turn() and entries.size()==_previous_count and not is_instance_valid(latest)):
        _set_buttons()
        return
    var last=entries.back()
    var bar=scroll.get_v_scroll_bar()
    var follow=bar.value+bar.page+54.>=bar.max_value
    if entries.size()!=_previous_count or not last.pending or not is_instance_valid(latest):
        _messages(follow)
    elif _last_streamed!=last.response:
        _last_streamed=last.response
        latest.text=_last_streamed if _last_streamed else last.note
        if follow:_bottom()
    elif not last.response:latest.text=last.note
    _set_buttons()

func _bottom():
    if _snap:return
    _snap=true
    await get_tree().process_frame
    await get_tree().process_frame
    _snap=false
    if is_instance_valid(scroll):scroll.scroll_vertical=int(scroll.get_v_scroll_bar().max_value)


func _messages(follow:bool):
    U.clear(feed)
    latest=null
    stream_badge=null
    stream_model=null
    actions.clear()
    var all:Array=jobs.chats.messages(key)
    _previous_count=all.size()
    var chat:Dictionary=jobs.chats.current(key)
    if chat.has("parent") and db.projects[key].chats.has(chat.parent):
        var parent=db.projects[key].chats[chat.parent]
        var from=U.button(feed,"Branch of "+parent.name,_open_chat.bind(chat.parent),U.SEA,U.PINE,"split", U.TOOL)
        from.clip_text=true
        from.tooltip_text="Open the original conversation"
    var earliest=maxi(0,all.size()-_last_limit)
    if earliest:U.button(feed,"Earlier messages",_older,U.FOG,U.INK,"up",U.TOOL)
    for index in range(earliest,all.size()):
        _one(all[index])
    if not all and desk.active():
        desk.welcome()
    elif not all:
        var blank=U.sheet(feed,U.WHITE,U.R_GROUP,U.XXL,U.XL)
        var c=U.col(blank)
        var line=U.row(c)
        U.texture(line,ui.badge("claude" if claude else "agent"),U.BADGE)
        U.txt(line,"What are we working on?",U.HEADING,U.DARK,U.HEAVY)
        var intro:="Claude Code uses your local profile. Check the model, skills and MCP servers in Profile." if claude else "Pip brings your prompt to Codex on this computer."
        U.wrap(U.txt(c,intro+" You can leave the desk and come back to this chat while it works.",U.BODY,U.SOFT,U.REGULAR))
        U.gap(c,U.HAIR,U.XS)
        for example in ["Summarize this project and tell me where to start.","Review the latest changes and suggest tests."]:
            var b=U.button(c,example,_example.bind(example),U.FOG,U.INK,"spark", U.ACTION)
            b.alignment=HORIZONTAL_ALIGNMENT_LEFT
    if follow:_bottom()

func _older():
    _last_limit+=24
    _messages(false)
    scroll.scroll_vertical=0

func _example(text:String):
    if not _current():return
    field.grab_focus()
    field.deselect()
    field.set_caret_line(field.get_line_count()-1)
    field.set_caret_column(field.get_line(field.get_caret_line()).length())
    if field.text!=text and not field.text.ends_with("\n\n"+text):
        field.insert_text_at_caret(("\n\n" if field.text else "")+text)

func _separator(text:String):
    U.txt(feed,text,U.SMALL,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)

func _text(parent:Control,text:String)->RichTextLabel:
    var box=RichTextLabel.new()
    box.bbcode_enabled=false
    box.fit_content=true
    box.scroll_active=false
    box.selection_enabled=true
    box.context_menu_enabled=true
    box.focus_mode=Control.FOCUS_CLICK
    box.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    box.add_theme_font_override("normal_font",U.font(U.REGULAR))
    U.type_size(box,U.SMALL if desk.active() else U.BODY,&"normal_font_size")
    U.font_color(box,U.INK,&"default_color")
    U.bind_color(box,^"theme_override_colors/selection_color",&"assistant.text_paint")
    U.separation(box, U.XS, &"line_separation")
    box.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    box.text=text
    U.stretch(U.attach(parent,box))
    return box

func _date(stamp:float)->String:
    var zone=Time.get_time_zone_from_system()
    var t=Time.get_datetime_dict_from_unix_time(int(stamp)+int(zone.bias)*60)
    return "%d/%d   %02d:%02d"%[t.month,t.day,t.hour,t.minute]

func _prompt(item:Dictionary):
    var ask=U.sheet(feed,&"assistant.prompt_panel",U.R_CARD,U.LG,U.MD)
    var a=U.col(ask,U.XS)
    var line=U.row(a,U.SM)
    U.txt(line,"You",U.SMALL,U.DARK,U.HEAVY)
    var imported:bool=item.get("imported",false)
    if imported:
        U.badge(line,"Imported",U.WHITE,U.INK,U.CAPTION)
    else:
        var mode:="Ask to edit" if claude else "Edit project"
        U.badge(line,mode if item.edit else "Read only",U.SUN if item.edit else U.WHITE,U.INK,U.CAPTION)
    U.gap(line)
    if not imported and not desk.active():U.txt(line,_date(item.get("when",0.)),U.CAPTION,U.SOFT,U.REGULAR)
    U.round_btn(line,"copy","Copy prompt",_copy.bind(item.prompt),U.DENSE,U.CLEAR)
    U.round_btn(line,"edit","Use as draft",_example.bind(item.get("plain",item.prompt)),U.DENSE,U.CLEAR)
    _text(a,item.get("plain",item.prompt))
    if item.get("labels",[]):
        var details=U.button(a,"Included   ·   "+",  ".join(item.labels),app.open.bind("message_content",{"task":item}),U.WHITE,U.PINE,"file",U.TOOL)
        details.clip_text=true
        details.alignment=HORIZONTAL_ALIGNMENT_LEFT

func _one(item:Dictionary):
    # A transcript can begin with an assistant reply or end with a user prompt.
    if item.prompt:_prompt(item)
    if item.get("imported",false) and not item.response:return
    var row=U.sheet(feed,U.WHITE,U.R_CARD,U.LG,U.MD)
    var b=U.col(row,U.SNUG)
    var title=U.row(b,U.SM)
    U.texture(title,ui.badge("claude" if claude else "agent"),U.ICON_XL)
    U.txt(title,"Claude" if claude else "Codex",U.BODY,U.DARK,U.HEAVY)
    var model=U.trim(U.txt(title,item.get("model",""),U.CAPTION,U.SOFT,U.REGULAR))
    var problem:bool=item.state in ["Stopped","Failed","Interrupted"]
    var badge=U.badge(title,item.state,U.SUN if item.pending else (&"assistant.one_accent" if problem else U.MINT),U.INK,U.CAPTION)
    if item.pending:
        stream_badge=badge.get_child(0)
        stream_model=model
    if not item.pending and item.response:
        actions.save=U.round_btn(title,"bag","Keep reply in Pockets as Markdown",_save_reply.bind(item),U.COMPACT,U.FOG)
        U.round_btn(title,"copy","Copy response",_copy.bind(item.response),U.COMPACT,U.FOG)
    _last_streamed=item.response
    if item.response and not item.pending:
        latest=null
        Reply.render(b,app,item.response,desk.active())
    else:latest=_text(b,item.response if item.response else item.note)
    if problem and item.response:U.wrap(U.txt(b,item.note,U.SMALL,U.CORAL))
    # A relative path from another session could match a different file here.
    if other_folder:return
    if item.get("diff",""):
        actions.diff=U.button(b,"Review changes",app.open.bind("review_patch",{"diff":item.diff}),U.MINT,U.PINE,"split")
    if item.get("changed") is Array and item.changed:
        U.txt(b,"Files updated during this turn",U.SMALL,U.SOFT,U.HEAVY)
        var seen:={}
        for path in item.changed:
            var relative=_relative_file(path)
            if not relative or seen.has(relative):continue
            seen[relative]=true
            var open_params={"relative":relative}
            if desk.active():open_params.companion=true
            var btn=U.button(b,relative,app.open.bind("editor",open_params),U.FOG,U.INK,"file",U.TOOL)
            btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
            btn.clip_text=true
            btn.tooltip_text="Open "+relative+" in the project editor"

func _save_reply(item:Dictionary):
    var timestamp=_date(item.get("when",Time.get_unix_time_from_system())).replace("/","-").replace(":","-").replace("   "," ")
    var filename=(("Claude " if item.get("provider")=="claude" else "Codex ")+timestamp+".md").validate_filename()
    jobs.new_note(filename,item.response)
    app.toast("Saving reply to Pockets","bag")

func _content(params:Dictionary):
    var task=params.task
    var root=ui.window("Sent to Claude" if task.get("provider")=="claude" else "Sent to Codex",940,798,db.project().name)
    if task.get("photos",[]):
        var row=U.row(root)
        for asset in task.photos:
            var path=db.image_path({"asset":asset})
            var pic=preload("res://world/props.gd").image(path)
            if pic:U.texture(row,pic,124)
    source_view=U.text_box(root,"",U.EDIT_PAGE)
    source_view.text=task.prompt
    source_view.editable=false
    U.font_color(source_view,U.INK,&"font_readonly_color")
    source_view.add_theme_stylebox_override("read_only",U.plate(U.WHITE,U.R_CARD,U.LG,U.MD))
    U.stretch(source_view,true)
    U.button(root,"Return",app.back,U.PINE,U.WHITE,"back")

func _relative_file(path:String)->String:
    var clean=path.replace("\\","/")
    var dir:String=db.projects[key].path.replace("\\","/").trim_suffix("/")+"/"
    if clean.to_lower().begins_with(dir.to_lower()):clean=clean.substr(dir.length())
    if clean.is_absolute_path() or ".." in clean.split("/"):return ""
    return clean

func _copy(text:String):
    DisplayServer.clipboard_set(text)
    app.toast("Copied","copy")



