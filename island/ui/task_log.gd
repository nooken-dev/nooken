extends RefCounted
## One row per corner. Live progress updates the row in place so replies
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
    var root=app.ui.window("Codex tasks",838,784,"Latest task in each work corner",true)
    var line=U.row(U.sheet(root,U.MINT,24,16,10,0),13)
    U.texture(line,U.Art.icon("otter"),66)
    var text=U.col(line,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    summary=U.trim(U.txt(text,"",21,U.DARK,930))
    U.trim(U.txt(text,"Stop ends a task. It keeps changes already made.",16,U.PINE,740))
    U.button(line,"Corners",app.open.bind("projects"),U.WHITE,U.INK,"work",44,13,16,16)
    entries=U.col(U.scroll(root),12)
    U.stretch(entries)
    count=16
    _list()
    var bottom=U.row(root,12,BoxContainer.ALIGNMENT_END)
    U.trim(U.txt(bottom,"Active corner   ·   "+db.project().name,17,U.SOFT,810))
    U.button(bottom,"Open Codex",app.open.bind("codex"),U.PINE,U.WHITE,"agent",47,17,17,17)

func _list():
    U.clear(entries)
    handles.clear()
    seen_projects.clear()
    var keys:Array=[]
    for key in db.tasks:
        if not db.projects.has(key) or not db.tasks[key]:continue
        keys.append(key)
        var last:Dictionary=db.tasks[key].back()
        seen_projects[key]=[int(jobs.turns.has(key)),int(jobs.unseen.has(key)),last.get("finished",last.get("when",0.))]
    keys.sort_custom(func(a,b):return seen_projects[a]>seen_projects[b])
    if not keys:
        var note=U.col(U.sheet(entries,U.WHITE,24,26,24,0),9)
        U.txt(note,"Your next task will appear here",23,U.DARK,910)
        U.wrap(U.txt(note,"Send a prompt in a work corner. You can switch projects, walk away or start a task in another corner while you wait.",18,U.SOFT,740))
    for key in keys.slice(0,count):
        _row(key)
    if keys.size()>count:more=U.button(entries,"More corners",_more,U.FOG,U.INK,"down",44)
    _title()

func _more():
    count+=16
    _list()

func _title():
    var active:int=jobs.turns.size()
    var unread:int=jobs.unseen.size()
    summary.text=("%d active task%s"%[active,"" if active==1 else "s"]) if active else "All caught up"
    if unread:summary.text=("%d active    ·    "%active if active else "")+("%d new update%s"%[unread,"" if unread==1 else "s"])

func _row(key:String):
    var task:Dictionary=db.tasks[key].back()
    var row=U.row(U.sheet(entries,U.WHITE,23,15,14,0),14)
    chat.studio._decorate(key,"computer",row,62)
    var desc=U.col(row,2,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(desc)
    var top=U.row(desc,9)
    var title=U.trim(U.txt(top,db.projects[key].name,21,U.DARK,930))
    title.tooltip_text=db.projects[key].path
    var state=U.txt(top,"",16,U.PINE,900)
    var prompt:String=task.get("plain",task.prompt).strip_edges().get_slice("\n",0)
    U.trim(U.txt(desc,prompt,17,U.INK,810)).tooltip_text=prompt.left(320)
    var details=U.trim(U.txt(desc,"",15,U.SOFT,760))
    var stop=U.round_btn(row,"stop","Stop only this corner’s task",jobs.stop_turn.bind(key),43,Color("ffe5db"),Color("ac4329"))
    var view=U.button(row,"View",view_chat.bind(key),U.MINT,U.PINE,"right",45,12,16,17)
    handles[key]={"state":state,"details":details,"stop":stop,"view":view}
    _display(key)

func _update(key:String):
    if app.mode!="codex_tasks" or not is_instance_valid(entries):return
    _title()
    if handles.has(key):_display(key)

func _display(key:String):
    var task:Dictionary=db.tasks[key].back()
    var item:Dictionary=handles[key]
    var active:bool=jobs.turns.has(key)
    var label:String=jobs.summary(key) if active else task.state
    item.state.text=("New  ·  " if jobs.unseen.has(key) else "")+label.left(25)
    item.state.add_theme_color_override("font_color",Color("a3412a") if label=="Failed" else U.PINE)
    item.stop.visible=active
    item.stop.disabled=not active or jobs.turns[key].stopping
    var detail:String=task.get("note","") if active else chat._date(task.get("finished",task.get("when",0.)))
    var mode:="Can edit" if task.get("edit",false) else "Read only"
    item.details.text=mode+"    ·    "+detail
    item.details.tooltip_text=detail.left(600)

func view_chat(key:String):
    if not db.projects.has(key):return
    chat.studio.activate(key,"codex",{"latest_task":true})

