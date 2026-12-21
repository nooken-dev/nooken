extends RefCounted
## Client-only navigation. Opening an old chat or preparing a branch cannot
## submit work. The model picker asks the CLI for its own available options.
const U=preload("res://ui/paint.gd")
var app
var owner
var db
var jobs
var store
var chat_list
var query
var rows:={}
var forks:={}
var models:=[]
var model_cards:={}
var model_list
var effort_box
var picked:=""
var effort:=""
var choice:Button
var waiting:=false
var problem:=""
var rename_field:LineEdit
var _model_key:=""
var _model_folder:=""
var _model_request:=0
var _model_source: Callable
var _history_key:=""
var _labels:={}
var _claude:=false
var _request:=0
var _sessions:=[]
var _limit:=30
var _status:=""
var _opening:=""

func setup(controller,host):
    app=controller
    owner=host
    db=app.db
    jobs=app.service
    store=jobs.chats
    jobs.agent_changed.connect(_update_status)
    app.pages.merge({"chats":history,"rename_chat":rename_chat,"models":model_picker,"review_patch":review,
        "claude_profile":claude_profile})

func history(params:Dictionary):
    _history_key=db.active
    if params.has("provider"):store.switch_provider(db.active,params.provider)
    _claude=store.provider(db.active)=="claude"
    _request+=1
    _limit=30
    _opening=""
    _sessions=[]
    _status="Looking for Claude Code sessions on this computer…"
    var root=app.ui.window("Claude chats" if _claude else "Pip chats",774,822,db.project().name,true)
    var head=U.row(root,U.GAP)
    query=U.input(head,"Search chats and folders" if _claude else "Search titles, drafts and messages")
    query.text_changed.connect(_list)
    U.button(head,"Tasks",owner.follow_task,U.FOG,U.INK,"work",U.LARGE)
    U.button(head,"New chat",_select.bind(""),U.PINE,U.WHITE,"plus",U.LARGE)
    chat_list=U.col(U.scroll(root))
    U.stretch(chat_list)
    _list("")
    query.grab_focus()
    if _claude:
        jobs.request("claude_sessions",{},_loaded.bind(_request))
        var account=U.row(root,U.SM)
        U.wrap(U.txt(account,"Looking for a Claude Desktop or web chat?",U.SMALL,U.SOFT,U.REGULAR))
        U.gap(account)
        U.button(account,"Open Claude Desktop" if OS.get_name()=="macOS" else "Open claude.ai",_account,U.FOG,U.INK,app.ui.badge("claude"))

func _list(q:String):
    rows.clear()
    forks.clear()
    _labels.clear()
    U.clear(chat_list)
    var project:Dictionary=db.project()
    store.ensure(db.active)
    var chats:Dictionary=project.chats
    var keys=chats.keys()
    keys.sort_custom(func(a,b):return chats[a].last>chats[b].last)
    var needle=q.strip_edges().to_lower()
    var titles={}
    var count={}
    var linked:={}
    for entry in db.tasks.get(db.active,[]):
        if not entry.has("chat"):continue
        count[entry.chat]=count.get(entry.chat,0)+1
        if needle and (needle in entry.prompt.to_lower() or needle in entry.response.to_lower()):titles[entry.chat]=true
    for id in keys:
        var chat=chats[id]
        if chat.get("provider","codex")!=("claude" if _claude else "codex"):continue
        if _claude and chat.thread:linked[chat.thread]=true
        var draft:String=store.draft(db.active,id)
        if needle and needle not in chat.name.to_lower() and needle not in draft.to_lower() and not titles.has(id) and needle not in chat.get("source_folder","").to_lower():continue
        var active:bool=id==project.chat
        var bg=U.MINT if active else U.WHITE
        var stack=U.row(U.sheet(chat_list,bg,U.R_CARD,U.SM,U.SM),U.SM)
        var btn=U.button(stack,"",_select.bind(id),U.CLEAR,U.PINE,"",U.ROW_MD,0)
        rows[id]=btn
        btn.accessibility_name=chat.name
        U.stretch(btn)
        var header=U.row(btn,U.GAP)
        U.fill(header,U.SM)
        U.glyph(header,"split" if chat.has("parent") else "agent",U.ICON,U.PINE)
        var c=U.col(header,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(c)
        U.trim(U.txt(c,chat.name,U.LEAD,U.DARK,U.HEAVY))
        var turns:int=count.get(id,0)
        var label:String="%d turn%s"%[turns,"" if turns==1 else "s"] if turns else "Draft"
        if turns and (draft or owner.files.has_items(db.active,id)):label+="    ·    Draft"
        if chat.last>0:label+="    ·    "+owner._date(chat.last)
        if active:label+="    ·    Selected"
        _labels[id]=U.trim(U.txt(c,label,U.SMALL,U.SOFT,U.REGULAR))
        _labels[id].set_meta("description",label)
        if chat.thread:
            var branch=U.round_btn(stack,"split","Continue on a new branch",_branch.bind(id),U.ACTION,U.FOG)
            forks[id]=branch
        U.round_btn(stack,"edit","Rename conversation",app.open.bind("rename_chat",{"id":id}),U.ACTION,U.FOG).name = "RenameConversation"
    if _claude:_local_sessions(linked,needle)
    elif not rows:
        U.wrap(U.txt(chat_list,"No matches in this corner." if needle else "Conversations in this work corner will appear here.",U.BODY,U.SOFT,U.REGULAR))
    _update_status(db.active)

func _account():
    app.close_all()
    if OS.get_name()=="macOS" and app.monitors.mac_desktop:
        app.monitors.mac_desktop.open("claude_chat")
    elif app.feeds.nested:
        var space=app.monitors.workspace
        space.launch("claude_chat",space.computer,true,-1,{"external":true})
    else:OS.shell_open("https://claude.ai/recents")

func _active(ticket:int)->bool:
    return _request==ticket and app.mode=="chats" and _history_key==db.active and is_instance_valid(chat_list)

func _loaded(data:Dictionary,ticket:int):
    if not _active(ticket):return
    _sessions=data.get("sessions",[])
    _status=data.get("error","")
    _list(query.text)

func _local_sessions(linked:Dictionary,needle:String):
    U.txt(chat_list,"Claude Code on this computer",U.BODY,U.DARK,U.HEAVY)
    if _status:U.wrap(U.txt(chat_list,_status,U.SMALL,U.SOFT,U.REGULAR))
    var n:=0
    for item in _sessions:
        if linked.has(item.thread):continue
        if needle and needle not in item.title.to_lower() and needle not in item.folder.to_lower():continue
        if n>=_limit:
            U.button(chat_list,"Show more",_more,U.FOG,U.PINE)
            break
        var btn=U.button(chat_list,"",_resume.bind(item.thread),U.WHITE,U.INK,"",U.ROW_MD,0)
        btn.name="Local_"+item.thread
        btn.disabled=not _opening.is_empty()
        btn.accessibility_name=item.title
        btn.tooltip_text=item.folder
        var row=U.row(btn,U.GAP)
        U.fill(row,U.MD)
        U.texture(row,app.ui.badge("claude"),U.ICON_FEATURE)
        var c=U.col(row,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(c)
        U.trim(U.txt(c,item.title,U.BODY,U.DARK,U.HEAVY))
        U.trim(U.txt(c,item.folder,U.SMALL,U.SOFT,U.REGULAR))
        U.txt(row,"Opening…" if item.thread==_opening else owner._date(item.last),U.CAPTION,U.SOFT)
        n+=1
    if not n and not _status:
        U.wrap(U.txt(chat_list,"No other sessions match." if needle else "No other local sessions found.",U.SMALL,U.SOFT))

func _more():
    _limit+=30
    _list(query.text)

func _resume(thread:String):
    if _opening or not _active(_request):return
    _opening=thread
    _list(query.text)
    jobs.request("claude_history",{"thread":thread},_received_chat.bind(_request))

func _received_chat(data:Dictionary,ticket:int):
    if not _active(ticket):return
    if data.get("thread","")!=_opening or data.has("error"):
        _opening=""
        _status=data.get("error","Could not read this Claude Code session.")
        _list(query.text)
        return
    var key:String=db.active
    var id:String=store.create(key,data.title)
    var chat:Dictionary=store.current(key)
    chat.thread=data.thread
    chat.source_folder=data.folder
    chat.last=data.last
    if not db.tasks.has(key):db.tasks[key]=[]
    for turn in data.messages:
        db.tasks[key].append({"prompt":turn.prompt,"plain":turn.prompt,"response":turn.response,"state":"Done",
            "note":"Claude Code session","edit":false,"provider":"claude","imported":true,"pending":false,
            "when":data.last,"model":"","changed":[],"chat":id,"photos":[],"labels":[],"thread":data.thread})
    db.persist("tasks",db.tasks)
    _select(id)
    if data.truncated:app.toast("Showing recent messages from this session.","history")

func claude_profile(_params:Dictionary):
    var root=app.ui.window("Claude profile",670,645,"Claude Code on this computer",true)
    var content=U.col(U.scroll(root),U.MD)
    U.stretch(content)
    var folder:String=store.current(db.active).get("source_folder",db.project().path)
    var latest:Dictionary={}
    var tasks:Array=db.tasks.get(db.active,[])
    for i in range(tasks.size()-1,-1,-1):
        var task:Dictionary=tasks[i]
        if task.get("provider")!="claude" or not task.has("skills"):continue
        var chat:Dictionary=db.project().chats.get(task.chat,{})
        if chat.get("source_folder",db.project().path)==folder:
            latest=task
            break
    var card=U.row(U.sheet(content,U.WHITE,U.R_CONTROL,U.MD,U.MD))
    U.texture(card,app.ui.badge("claude"),U.BADGE)
    var heading=U.col(card,U.XS)
    U.stretch(heading)
    U.trim(U.txt(heading,latest.get("model","") if latest.get("model") else "Configured model",U.LEAD,U.DARK,U.HEAVY))
    U.wrap(U.txt(heading,folder,U.SMALL,U.SOFT))
    if latest:
        U.wrap(U.txt(content,"Reported by Claude Code on the last turn in this folder.",U.SMALL,U.SOFT))
        for pair in [["MCP servers","mcp_servers"],["Skills","skills"]]:
            var names:Array=latest.get(pair[1],[])
            U.txt(content,"%s  ·  %d"%[pair[0],names.size()],U.BODY,U.DARK,U.HEAVY)
            U.wrap(U.txt(content,",  ".join(names) if names else "None reported",U.SMALL,U.INK,U.REGULAR))
    else:
        U.wrap(U.txt(content,"Send a message to see the model, skills and MCP servers reported by Claude Code for this folder."))
    U.wrap(U.txt(content,"Your existing Claude Code settings and sign-in stay on this computer. Use Ask to edit to review individual edits and MCP tool requests.",U.SMALL,U.SOFT))
    U.button(root,"Back to chat",app.back,U.PINE,U.WHITE,"back",U.LARGE).name="ClaudeProfileBack"

func _update_status(project:String):
    if app.mode!="chats" or project!=_history_key or project!=db.active or not is_instance_valid(chat_list):return
    var running:String=jobs.turns[project].task.chat if jobs.turns.has(project) else ""
    for id in _labels:
        var label:Label=_labels[id]
        var status:String=jobs.summary(project) if id==running else ("New reply" if jobs.has_update(project,id) else "")
        label.text=(status+"    ·    " if status else "")+str(label.get_meta("description"))
        U.font_color(label,U.PINE if status else U.SOFT,&"font_color")
        if forks.has(id):forks[id].disabled=id==running

func _back():
    if app.trail and (app.trail.back()[0]=="codex" or app.trail.back()[1].get("companion",false)):app.back()
    else:app.open("codex",{},false)

func _select(id:String):
    if app.mode!="chats" or _history_key!=db.active:return
    if id and not db.project().chats.has(id):return
    store.select(db.active,id)
    db.persist("projects",db.projects)
    _back()

func _branch(id:String):
    if app.mode!="chats" or _history_key!=db.active or not db.project().chats.has(id):return
    if jobs.turns.has(db.active) and jobs.turns[db.active].task.chat==id:return
    var title:String=db.project().chats[id].name
    _select(store.create(db.active,"Branch · "+title,id))

func rename_chat(args:Dictionary):
    var chat:Dictionary=db.project().chats[args.id]
    var box=app.ui.window("Conversation name",602,262,db.project().name,true)
    rename_field=U.input(box,"Name",chat.name)
    rename_field.name = "ConversationName"
    rename_field.max_length=84
    rename_field.text_submitted.connect(func(_s):_save_name(chat))
    var row=U.row(box,U.SM,BoxContainer.ALIGNMENT_END)
    U.button(row,"Cancel",app.back)
    U.button(row,"Save",_save_name.bind(chat),U.PINE,U.WHITE,"check")
    rename_field.grab_focus()
    rename_field.select_all()

func _save_name(chat:Dictionary):
    if not rename_field.text.strip_edges():return
    chat.name=rename_field.text.strip_edges()
    db.persist("projects",db.projects)
    app.back()

func model_picker(params:Dictionary):
    var key:String=params.get("corner",db.active)
    if not db.projects.has(key):app.back();return
    var project:Dictionary=db.projects[key]
    if _model_key!=key or _model_folder!=project.path:
        _model_key=key
        _model_folder=project.path
        models=[]
        waiting=false
        problem=""
    var root=app.ui.window("Codex model",810,844,"The next message in "+project.name+" will use this setting.",not params.has("corner"))
    picked=project.get("model","")
    effort=project.get("effort","")
    model_list=U.col(U.scroll(root),U.SNUG)
    U.stretch(model_list)
    effort_box=U.col(root,U.SNUG)
    var row=U.row(root,U.GAP)
    U.button(row,"Refresh list",_refresh,U.FOG,U.INK,"reload",U.LARGE)
    U.gap(row)
    U.button(row,"Cancel",app.back,U.FOG,U.INK,"",U.LARGE)
    choice=U.button(row,"Save for this corner",_save,U.PINE,U.WHITE,"check",U.LARGE)
    if not models and not waiting:_refresh()
    else:_options()

func set_model_source(source: Callable) -> void:
    if _model_source == source: return
    _model_source = source
    _model_request += 1
    models.clear()
    waiting = false
    problem = ""


func _refresh():
    if waiting:return
    waiting=true
    problem=""
    _model_request+=1
    var reply := _received.bind(_model_request)
    if _model_source.is_valid(): _model_source.call(reply)
    else: jobs.request("models",{"project":_model_folder},reply)
    _options()

func _received(data:Dictionary,ticket:int):
    if ticket!=_model_request:return
    waiting=false
    problem=data.get("error","")
    if not problem:models=data.models
    if _same_picker() and is_instance_valid(model_list):_options()

func _same_picker()->bool:
    return app.mode=="models" and app.args.get("corner",db.active)==_model_key and db.projects.get(_model_key,{}).get("path","")==_model_folder

func _options():
    U.clear(model_list)
    model_cards.clear()
    _model_row({"model":"","name":"CLI settings","description":"Use the default set on this computer."})
    if waiting:U.txt(model_list,"Loading available models…",U.SMALL,U.SOFT,U.REGULAR)
    if problem:U.wrap(U.txt(model_list,problem,U.SMALL,U.CORAL,U.REGULAR))
    for item in models:_model_row(item)
    _mark()

func _model_row(m:Dictionary):
    var card=U.button(model_list,"",_choose.bind(m.model),U.WHITE,U.INK,"",U.ROW_MD,0,U.R_CONTROL)
    model_cards[m.model]=card
    U.stretch(card)
    var row=U.row(card,U.GAP)
    U.fill(row,U.SM)
    U.glyph(row,"agent",U.ICON_LG,U.PINE)
    var stack=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(stack)
    var title: String = m.name if m.name else m.model
    card.accessibility_name = title
    U.trim(U.txt(stack,title,U.BODY,U.INK,U.HEAVY))
    var desc:String=m.description if m.get("description") else m.model
    U.trim(U.txt(stack,desc,U.CAPTION,U.SOFT,U.REGULAR))
    card.tooltip_text=desc
    if m.get("selected",false):U.badge(row,"Default",U.SEA)
    if m.get("vision",false):U.glyph(row,"camera",U.ICON_MD,U.PINE)

func _choose(m:String):
    if picked!=m:effort=""
    picked=m
    _mark()

func _mark():
    for key in model_cards:
        var on:bool=key==picked
        for state in ["normal","hover"]:
            var tone: StringName = U.MINT if on else U.WHITE
            if state == "hover": tone = &"conversations.model_selected_hover" if on else &"conversations.model_hover"
            model_cards[key].add_theme_stylebox_override(state,U.plate(tone,U.R_CONTROL,0,0,0,U.TEAL if on else U.FOG,U.FOCUS if on else 0))
    choice.disabled=not model_cards.has(picked)
    U.clear(effort_box)
    for m in models:
        if picked!=m.model:continue
        U.txt(effort_box,"Reasoning effort",U.BODY,U.DARK,U.HEAVY)
        var choices=U.grid(effort_box,4,U.SNUG)
        for level in [""]+m.efforts:
            var label:String=level.capitalize() if level else "Default"
            var on:bool=level==effort
            var btn=U.button(choices,label,_level.bind(level),U.PINE if on else U.FOG,U.WHITE if on else U.INK,"",U.ACTION,U.SM,U.R_CONTROL,U.SMALL)
            btn.name="Effort"+label
            U.stretch(btn)

func _level(level:String):
    effort=level
    _mark()

func _save():
    if not _same_picker() or choice.disabled:return
    var project:Dictionary=db.projects[_model_key]
    var updated:Dictionary=project.duplicate()
    updated.model=picked
    updated.effort=effort
    var projects:Dictionary=db.projects.duplicate()
    projects[_model_key]=updated
    if not db.persist("projects",projects):
        app.toast(db.warning,"help")
        return
    project.model=picked
    project.effort=effort
    if app.args.has("corner"):app.back()
    else:_back()

func review(args:Dictionary):
    var patch:String=args.diff
    var root=app.ui.window("Review changes",1210,857,db.project().name+"    ·    Patch reported by Codex")
    var text=CodeEdit.new()
    U.attach(root,text)
    U.stretch(text,true)
    text.editable=false
    text.draw_tabs=false
    text.draw_spaces=false
    text.add_theme_stylebox_override("normal",U.plate(U.NIGHT,U.R_CONTROL,U.LG,U.MD,0))
    text.add_theme_stylebox_override("read_only",U.plate(U.NIGHT,U.R_CONTROL,U.LG,U.MD,0))
    var face=SystemFont.new()
    face.font_names=PackedStringArray(["Cascadia Mono","Consolas"])
    text.add_theme_font_override("font",face)
    U.type_size(text, U.SMALL)
    U.font_color(text,U.WHITE,&"font_readonly_color")
    U.font_color(text,U.WHITE,&"font_color")
    text.text=patch
    for n in text.get_line_count():
        var line=text.get_line(n)
        if line.begins_with("@@") or line.begins_with("diff "):text.set_line_background_color(n,U.color(&"conversations.review_line"))
        elif line.begins_with("+"):text.set_line_background_color(n,U.color(&"conversations.review_line_2"))
        elif line.begins_with("-"):text.set_line_background_color(n,U.color(&"conversations.review_line_3"))
    var row=U.row(root)
    U.button(row,"Copy patch",owner._copy.bind(patch),U.FOG,U.INK,"copy",U.LARGE)
    U.gap(row)
    if app.feeds.nested:
        U.button(row,"Mousepad",app.open.bind("editor"),U.MINT,U.PINE,"terminal",U.LARGE)
    U.button(row,"Return to chat",app.back,U.PINE,U.WHITE,"back",U.LARGE)

