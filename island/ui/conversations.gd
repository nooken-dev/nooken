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

func setup(controller,host):
    app=controller
    owner=host
    db=app.db
    jobs=app.service
    store=jobs.chats
    app.pages.merge({"chats":history,"rename_chat":rename_chat,"models":model_picker,"review_patch":review})

func history(_params:Dictionary):
    var root=app.ui.window("Conversations",774,822,db.project().name,true)
    var head=U.row(root,10)
    query=U.input(head,"Search titles and messages")
    query.text_changed.connect(_list)
    U.button(head,"New chat",_select.bind(""),U.PINE,U.WHITE,"plus",48)
    chat_list=U.col(U.scroll(root),10)
    U.stretch(chat_list)
    _list("")
    query.grab_focus()

func _list(q:String):
    rows.clear()
    forks.clear()
    U.clear(chat_list)
    var project:Dictionary=db.project()
    store.ensure(db.active)
    var chats:Dictionary=project.chats
    var keys=chats.keys()
    keys.sort_custom(func(a,b):return chats[a].last>chats[b].last)
    var needle=q.strip_edges().to_lower()
    var titles={}
    var count={}
    for entry in db.tasks.get(db.active,[]):
        if not entry.has("chat"):continue
        count[entry.chat]=count.get(entry.chat,0)+1
        if needle and (needle in entry.prompt.to_lower() or needle in entry.response.to_lower()):titles[entry.chat]=true
    for id in keys:
        var chat=chats[id]
        if needle and needle not in chat.name.to_lower() and not titles.has(id):continue
        var active:bool=id==project.chat
        var bg=U.MINT if active else U.WHITE
        var stack=U.row(U.sheet(chat_list,bg,19,8,8,0),8)
        var btn=U.button(stack,"",_select.bind(id),U.CLEAR,U.PINE,"",76,0)
        rows[id]=btn
        U.stretch(btn)
        var header=U.row(btn,10)
        U.fill(header,8)
        U.glyph(header,"split" if chat.has("parent") else "agent",23,U.PINE)
        var c=U.col(header,3,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(c)
        U.trim(U.txt(c,chat.name,20,U.DARK,920))
        var turns:int=count.get(id,0)
        var label:String="%d turn%s"%[turns,"" if turns==1 else "s"] if turns else "Draft"
        if chat.last>0:label+="    ·    "+owner._date(chat.last)
        if active:label+="    ·    Selected"
        U.trim(U.txt(c,label,16,U.SOFT,730))
        if chat.thread:
            var branch=U.round_btn(stack,"split","Continue on a new branch",_branch.bind(id),44,U.FOG)
            forks[id]=branch
        U.round_btn(stack,"edit","Rename conversation",app.open.bind("rename_chat",{"id":id}),44,U.FOG)
    if not rows:
        U.wrap(U.txt(chat_list,"No matches in this corner." if needle else "Conversations in this work corner will appear here.",19,U.SOFT,750))

func _can_switch()->bool:
    if jobs.turns.has(db.active):
        app.toast("Finish or stop the current task before switching chats.","agent")
        return false
    return true

func _back():
    if app.trail and (app.trail.back()[0]=="codex" or app.trail.back()[1].get("companion",false)):app.back()
    else:app.open("codex",{},false)

func _select(id:String):
    if _can_switch():
        store.select(db.active,id)
        db.persist("projects",db.projects)
        _back()

func _branch(id:String):
    if _can_switch():
        var title:String=db.project().chats[id].name
        var key=store.create(db.active,"Branch · "+title,id)
        _select(key)

func rename_chat(args:Dictionary):
    var chat:Dictionary=db.project().chats[args.id]
    var box=app.ui.window("Conversation name",602,262,db.project().name,true)
    rename_field=U.input(box,"Name",chat.name)
    rename_field.max_length=84
    rename_field.text_submitted.connect(func(_s):_save_name(chat))
    var row=U.row(box,9,BoxContainer.ALIGNMENT_END)
    U.button(row,"Cancel",app.back)
    U.button(row,"Save",_save_name.bind(chat),U.PINE,U.WHITE,"check")
    rename_field.grab_focus()
    rename_field.select_all()

func _save_name(chat:Dictionary):
    if not rename_field.text.strip_edges():return
    chat.name=rename_field.text.strip_edges()
    db.persist("projects",db.projects)
    app.back()

func model_picker(_args:Dictionary):
    var root=app.ui.window("Codex model",810,844,"The next message in "+db.project().name+" will use this setting.",true)
    picked=db.project().get("model","")
    effort=db.project().get("effort","")
    model_list=U.col(U.scroll(root),7)
    U.stretch(model_list)
    effort_box=U.col(root,7)
    var row=U.row(root,10)
    U.button(row,"Refresh list",_refresh,U.FOG,U.INK,"reload",50)
    U.gap(row)
    U.button(row,"Cancel",app.back,U.FOG,U.INK,"",50)
    choice=U.button(row,"Save for this corner",_save,U.PINE,U.WHITE,"check",50)
    if not models and not waiting:_refresh()
    else:_options()

func _refresh():
    if waiting:return
    waiting=true
    problem=""
    jobs.request("models",{"project":db.project().path},_received)
    _options()

func _received(data:Dictionary):
    waiting=false
    problem=data.get("error","")
    if not problem:models=data.models
    if app.mode=="models" and is_instance_valid(model_list):_options()

func _options():
    U.clear(model_list)
    model_cards.clear()
    _model_row({"model":"","name":"CLI settings","description":"Use the default set on this computer."})
    if waiting:U.txt(model_list,"Loading available models…",17,U.SOFT,760)
    if problem:U.wrap(U.txt(model_list,problem,17,U.CORAL,760))
    for item in models:_model_row(item)
    _mark()

func _model_row(m:Dictionary):
    var card=U.button(model_list,"",_choose.bind(m.model),U.WHITE,U.INK,"",69,0,19)
    model_cards[m.model]=card
    U.stretch(card)
    var row=U.row(card,10)
    U.fill(row,9)
    U.glyph(row,"agent",27,U.PINE)
    var stack=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(stack)
    U.trim(U.txt(stack,m.name if m.name else m.model,19,U.INK,920))
    var desc:String=m.description if m.get("description") else m.model
    U.trim(U.txt(stack,desc,15,U.SOFT,730))
    card.tooltip_text=desc
    if m.get("selected",false):U.badge(row,"Default",U.SEA)
    if m.get("vision",false):U.glyph(row,"camera",21,U.PINE)

func _choose(m:String):
    if picked!=m:effort=""
    picked=m
    _mark()

func _mark():
    for key in model_cards:
        var on:bool=key==picked
        for state in ["normal","hover"]:
            var tone=U.MINT if on else U.WHITE
            model_cards[key].add_theme_stylebox_override(state,U.plate(tone if state=="normal" else tone.lerp(U.SUN,.25),18,0,0,0,U.TEAL if on else U.FOG,2 if on else 0))
    choice.disabled=not model_cards.has(picked)
    U.clear(effort_box)
    for m in models:
        if picked!=m.model:continue
        U.txt(effort_box,"Reasoning effort",18,U.DARK,920)
        var choices=U.grid(effort_box,4,7)
        for level in [""]+m.efforts:
            var label:String=level.capitalize() if level else "Default"
            var on:bool=level==effort
            var btn=U.button(choices,label,_level.bind(level),U.PINE if on else U.FOG,U.WHITE if on else U.INK,"",44,8,15,16)
            U.stretch(btn)

func _level(level:String):
    effort=level
    _mark()

func _save():
    db.project().model=picked
    db.project().effort=effort
    db.persist("projects",db.projects)
    _back()

func review(args:Dictionary):
    var patch:String=args.diff
    var root=app.ui.window("Review changes",1210,857,db.project().name+"    ·    Patch reported by Codex")
    var text=CodeEdit.new()
    U.attach(root,text)
    U.stretch(text,true)
    text.editable=false
    text.draw_tabs=false
    text.draw_spaces=false
    text.add_theme_stylebox_override("normal",U.plate(U.NIGHT,18,16,12,0))
    text.add_theme_stylebox_override("read_only",U.plate(U.NIGHT,18,16,12,0))
    var face=SystemFont.new()
    face.font_names=PackedStringArray(["Cascadia Mono","Consolas"])
    text.add_theme_font_override("font",face)
    text.add_theme_font_size_override("font_size",17)
    text.add_theme_color_override("font_readonly_color",U.WHITE)
    text.add_theme_color_override("font_color",U.WHITE)
    text.text=patch
    for n in text.get_line_count():
        var line=text.get_line(n)
        if line.begins_with("@@") or line.begins_with("diff "):text.set_line_background_color(n,Color("315961"))
        elif line.begins_with("+"):text.set_line_background_color(n,Color("1a5847"))
        elif line.begins_with("-"):text.set_line_background_color(n,Color("703d44"))
    var row=U.row(root,12)
    U.button(row,"Copy patch",owner._copy.bind(patch),U.FOG,U.INK,"copy",48)
    U.gap(row)
    U.button(row,"Workbench",app.open.bind("editor"),U.MINT,U.PINE,"terminal",48)
    U.button(row,"Return to chat",app.back,U.PINE,U.WHITE,"back",48)

