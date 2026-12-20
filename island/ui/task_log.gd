extends RefCounted
## Live progress updates each task in place so replies
## never steal focus or make the list jump while the player is reading.
const U=preload("res://ui/paint.gd")
var app
var db
var jobs
var chat
var entries:VBoxContainer
var summary:Label
var handles:={}
var seen_projects:={}
var count:=16
var more:Button

func setup(conversation):
    chat=conversation
    app=chat.app;db=app.db;jobs=app.service
    app.pages["codex_tasks"]=open
    jobs.agent_changed.connect(_update)

func open(_params:Dictionary):
    handles.clear()
    var claude:bool=jobs.chats.provider(db.active)=="claude"
    var root=app.ui.window("Chat tasks",838,784,"Running tasks and unread replies across work corners",true)
    var line=U.row(U.sheet(root,chat.CLAUDE_TINT if claude else U.MINT,U.R_GROUP,U.LG,U.GAP))
    U.texture(line,app.ui.badge("claude") if claude else U.Art.icon("otter"),U.EMBLEM)
    var text=U.col(line,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    summary=U.trim(U.txt(text,"",U.LEAD,U.DARK,U.HEAVY))
    U.trim(U.txt(text,"Stop ends a task. It keeps changes already made.",U.SMALL,U.PINE,U.REGULAR))
    if app.work_corners(): U.button(line,"Corners",app.open.bind("projects"),U.WHITE,U.INK,"work", U.TOOL)
    entries=U.col(U.scroll(root),U.MD)
    U.stretch(entries)
    count=16
    _list()
    var bottom=U.row(root,U.MD,BoxContainer.ALIGNMENT_END)
    U.trim(U.txt(bottom,"Active corner   ·   "+db.project().name,U.SMALL,U.SOFT))
    U.button(bottom,"Chats",app.open.bind("chats"),U.FOG,U.INK,"history", U.ACTION)
    U.button(bottom,"Open Claude" if claude else "Open Pip chat",app.open.bind("codex"),U.PINE,U.WHITE,app.ui.badge("claude" if claude else "agent"), U.ACTION)

func _list():
    U.clear(entries)
    handles.clear()
    seen_projects.clear()
    var keys:Array=[]
    for key in db.tasks:
        if not db.projects.has(key) or not db.tasks[key]:continue
        keys.append(key)
        var last:=_task(key)
        seen_projects[key]=[int(jobs.turns.has(key)),int(jobs.unseen.has(key)),last.get("finished",last.get("when",0.))]
    keys.sort_custom(func(a,b):return seen_projects[a]>seen_projects[b])
    if not keys:
        var note=U.col(U.sheet(entries,U.WHITE,U.R_GROUP,U.XXL,U.XXL),U.SM)
        U.txt(note,"Your next task will appear here",U.HEADING,U.DARK,U.HEAVY)
        U.wrap(U.txt(note,"Open Pip chat to start a task. You can follow its progress here.",U.BODY,U.SOFT,U.REGULAR))
    for key in keys.slice(0,count):
        _row(key)
    if keys.size()>count:more=U.button(entries,"More corners",_more,U.FOG,U.INK,"down")
    _title()

func _more():
    count+=16
    _list()

func _title():
    var active:int=jobs.turns.size()
    var unread:int=jobs.update_count()
    summary.text=("%d active task%s"%[active,"" if active==1 else "s"]) if active else "All caught up"
    if unread:summary.text=("%d active    ·    "%active if active else "")+("%d new update%s"%[unread,"" if unread==1 else "s"])

func _task(key:String)->Dictionary:
    if jobs.turns.has(key):return jobs.turns[key].task
    if jobs.unseen.has(key):return jobs.unseen[key]
    return db.tasks[key].back()

func _row(key:String):
    var task:=_task(key)
    var row=U.row(U.sheet(entries,U.WHITE,U.R_GROUP,U.LG,U.MD))
    var corners = app.work_corners()
    if corners:
        corners._decorate(key,"computer",row,U.px(U.EMBLEM))
    else:
        U.texture(row,U.Art.icon("computer"),U.EMBLEM)
    var desc=U.col(row,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(desc)
    var top=U.row(desc,U.SM)
    U.texture(top,app.ui.badge("claude" if task.get("provider")=="claude" else "agent"),U.ICON)
    var title=U.trim(U.txt(top,db.projects[key].name,U.LEAD,U.DARK,U.HEAVY))
    title.tooltip_text=db.projects[key].path
    var state=U.txt(top,"",U.SMALL,U.PINE,U.HEAVY)
    var prompt:String=task.get("plain",task.prompt).strip_edges().get_slice("\n",0)
    if not prompt:prompt=db.projects[key].chats.get(task.chat,{}).get("name","Conversation")
    U.trim(U.txt(desc,prompt,U.SMALL)).tooltip_text=prompt.left(320)
    var details=U.trim(U.txt(desc,"",U.CAPTION,U.SOFT,U.REGULAR))
    var stop=U.round_btn(row,"stop","Stop only this task",jobs.stop_turn.bind(key,jobs.turn_id(key)),U.ACTION,&"task_log.row_button",&"task_log.row_button_2")
    var view=U.button(row,"View",view_chat.bind(key,task.get("chat","")),U.MINT,U.PINE,"right", U.TOOL)
    handles[key]={"state":state,"details":details,"stop":stop,"view":view,"task":task}
    _display(key)
    for reply:Dictionary in jobs.updates(key):
        if is_same(reply,task):continue
        var id:String=reply.chat
        var name:String=db.projects[key].chats[id].name
        var provider:="Claude" if reply.get("provider")=="claude" else "Codex"
        var other=U.button(entries,"New "+provider+" reply   ·   "+db.projects[key].name+"   ·   "+name,view_chat.bind(key,id),U.MINT,U.PINE,"history", U.TOOL)
        other.set_meta("chat",id)
        other.clip_text=true
        other.tooltip_text=other.text

func _update(key:String):
    if app.mode!="codex_tasks" or not is_instance_valid(entries):return
    _title()
    if not handles.has(key) or not is_same(handles[key].task,_task(key)):_list()
    else:_display(key)

func _display(key:String):
    var item:Dictionary=handles[key]
    var task:Dictionary=item.task
    var active:bool=jobs.turns.has(key)
    var label:String=jobs.summary(key) if active else task.state
    item.state.text=("New  ·  " if jobs.has_update(key,task.get("chat","")) else "")+label.left(25)
    U.font_color(item.state,&"task_log.display_text" if label=="Failed" else U.PINE)
    var waiting:bool=active and jobs.turns[key].has("question")
    item.view.text="Answer" if waiting else "View"
    item.stop.visible=active
    item.stop.disabled=not active or jobs.turns[key].stopping
    var claude:bool=task.get("provider")=="claude"
    var provider:="Claude Code" if claude else "Codex"
    var detail:String=task.get("note","") if active else chat._date(task.get("finished",task.get("when",0.)))
    if waiting:detail="Waiting for your answer"
    var mode:=("Ask to edit" if claude else "Can edit") if task.get("edit",false) else "Read only"
    if task.get("imported",false):mode="Imported"
    item.details.text=provider+"    ·    "+mode+"    ·    "+detail
    item.details.tooltip_text=detail.left(600)

func view_chat(key:String,id:=""):
    if not db.projects.has(key) or not db.tasks.get(key,[]):return
    if not id:id=_task(key).get("chat","")
    app.open_project(key,"codex",{"chat":id} if id else {"latest_task":true})
    if app.mode=="codex" and key==db.active and chat._chat_id==id and chat._owns_turn() and jobs.turns[key].get("question",{}):
        chat.activity.show_live()

