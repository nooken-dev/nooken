extends RefCounted
## Questions and permissions belong to an existing request. This panel
## cannot start a fresh turn or read the player's next draft.
const U = preload("res://ui/paint.gd")
const Work = preload("res://runtime/worker_activity.gd")
var app
var jobs
var chat
var button: Button
var body: VBoxContainer
var footer: HBoxContainer
var face: Label
var choices: Array[Button] = []
var field: TextEdit
var submit: Button
var key := ""
var id := 0
var ticket := ""
var step := 0
var _generation := 0

func setup(owner) -> void:
    app = owner.app
    jobs = owner.jobs
    chat = owner
    app.pages["pip_activity"] = open
    jobs.work_changed.connect(_change)

func add_button(parent: Control) -> void:
    button = U.button(parent,"Activity",show_live,U.WHITE,U.PINE,"list",U.TOOL)
    button.name = "ViewWork"
    button.hide()

func update_button() -> void:
    if not is_instance_valid(button): return
    button.visible = chat._owns_turn()
    if not button.visible: return
    var waiting: bool = jobs.turns[chat.key].has("question")
    var label := "Answer" if waiting else "Activity"
    if not button.has_meta("last") or button.get_meta("last") != label:
        button.set_meta("last",label)
        button.text = label
        var ink: StringName = U.ACTIVE_INK if waiting else U.PINE
        U.style_button(button, U.ACTIVE if waiting else U.WHITE, ink, U.R_CONTROL, U.MD)
        U.glyph_icon(button, "help" if waiting else "list", ink)
        var who := "Claude" if chat.claude else "Pip"
        button.tooltip_text = "Answer "+who+"’s question" if waiting else "See what "+who+" is doing in this project"

func show_live() -> void:
    if not chat._current() or not chat._owns_turn(): return
    app.open("pip_activity",{"key":chat.key,"job":jobs.turn_id(chat.key)})

func _valid() -> bool:
    return app.mode=="pip_activity" and id>0 and id==jobs.turn_id(key) and key==app.db.active

func open(params: Dictionary) -> void:
    key = params.key
    id = int(params.job)
    if not _valid():
        app.back.call_deferred()
        return
    var turn: Dictionary = jobs.turns[key]
    ticket = turn.get("question",{}).get("request","")
    step = 0
    var project: Dictionary = app.db.projects[key]
    var claude: bool = turn.task.get("provider")=="claude"
    var who := "Claude" if claude else "Pip"
    var context: String = project.name+"    ·    "+project.chats.get(turn.task.chat,{}).get("name",who+" chat")
    var root = app.ui.window("A question from "+who if ticket else who+"’s activity",730,724,context,true)
    var tint: Variant = chat.CLAUDE_TINT if claude else U.MINT
    var strip := U.row(U.sheet(root,U.ACTIVE if ticket else tint,U.R_CARD,U.LG,U.SM))
    U.texture(strip,app.ui.badge("claude") if claude else U.Art.icon("otter"),U.EMBLEM)
    var title := U.stretch(U.col(strip,0,BoxContainer.ALIGNMENT_CENTER))
    face = U.trim(U.txt(title,"",U.LEAD,U.ACTIVE_INK if ticket else U.DARK,U.HEAVY))
    var mode := ("Ask to edit" if claude else "Project edits allowed") if turn.task.get("edit",false) else "Read only"
    if turn.task.get("model",""): mode += "   ·   "+turn.task.model
    U.trim(U.txt(title,("Claude Code" if claude else "Codex")+"   ·   "+mode,U.SMALL,U.ACTIVE_INK if ticket else U.PINE))
    var stop := U.round_btn(strip,"stop","Stop only this task",jobs.stop_turn.bind(key,id),U.TOOL,U.WHITE,&"turn_details.open_button")
    stop.name = "StopWork"
    body = U.col(U.scroll(root,220.))
    U.stretch(body)
    footer = U.row(root,U.GAP)
    if ticket: _question()
    else:
        _history()
        U.stretch(U.trim(U.txt(footer,"Only the latest steps appear here.",U.SMALL,U.SOFT,U.REGULAR)))
        U.button(footer,"Back to chat",app.back,U.PINE,U.WHITE,app.ui.badge("claude" if claude else "agent"),U.LARGE)

func _history() -> void:
    U.clear(body)
    var turn: Dictionary = jobs.turns[key]
    face.text = Work.label(Work.display(turn))
    U.wrap(U.txt(body,str(turn.task.plain).strip_edges().left(300)))
    U.txt(body,"Latest activity",U.SMALL,U.SOFT,U.HEAVY)
    var list: Array = turn.get("steps",[]).duplicate()
    if not list: list.append({"action":"start","file":"","count":0})
    list.reverse()
    for i in list.size():
        var entry: Dictionary = list[i]
        var row := U.row(U.sheet(body,U.MINT if i==0 else U.WHITE,U.R_CONTROL,U.LG,U.GAP))
        U.glyph(row,Work.glyph(entry.action),U.ICON,U.PINE)
        U.trim(U.txt(row,Work.label(entry.action),U.BODY,U.DARK,U.HEAVY))
        if entry.file:
            U.trim(U.txt(row,entry.file,U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_RIGHT)).tooltip_text = entry.file
        elif entry.count:
            U.txt(row,"%d file%s" % [entry.count,"" if entry.count==1 else "s"],U.SMALL,U.SOFT)
    body.get_parent().scroll_vertical = 0

func _current() -> bool:
    return _valid() and not jobs.turns[key].stopping and ticket!="" and jobs.turns[key].get("question",{}).get("request","")==ticket

func _change(project: String) -> void:
    if app.mode!="pip_activity" or project!=key or not is_instance_valid(body): return
    if not _valid():
        app.back()
        return
    var request: String = jobs.turns[key].get("question",{}).get("request","")
    if ticket!=request:
        if ticket: app.back()
        else: app.redraw()
    elif not ticket: _history()

func _question() -> void:
    if not _current(): return
    # A press can start before a live prompt is replaced or the user
    # switches tasks. Only the controls created for this form may act.
    _generation += 1
    U.clear(body)
    U.clear(footer)
    choices.clear()
    field = null
    var turn: Dictionary = jobs.turns[key]
    var questions: Array = turn.question.questions
    if not turn.has("choices"): turn.choices = {}
    var q: Dictionary = questions[step]
    if not turn.choices.has(q.id): turn.choices[q.id] = {"pick":-1,"text":""}
    var selected: Dictionary = turn.choices[q.id]
    face.text = "%d of %d    ·    %s" % [step+1,questions.size(),q.get("header","Your input")]
    U.wrap(U.txt(body,q.question,U.HEADING,U.DARK,U.HEAVY))
    for i in q.options.size():
        var option: Dictionary = q.options[i]
        var card := U.button(body,"",_choose.bind(i,_generation),U.WHITE,U.INK,"",U.HERO,0)
        card.name = "Choice%d" % i
        card.accessibility_name = option.label+"  "+option.get("description","")
        var line := U.row(card)
        U.fill(line,U.MD)
        U.glyph(line,"check",U.ICON,U.PINE).name = "Selected"
        var words := U.stretch(U.col(line,U.XXS,BoxContainer.ALIGNMENT_CENTER))
        U.wrap(U.txt(words,option.label,U.BODY,U.DARK,U.HEAVY))
        if option.get("description",""):
            U.wrap(U.txt(words,option.description,U.SMALL,U.SOFT,U.REGULAR))
        # Label wrapping depends on the final width of the scroll area.
        line.minimum_size_changed.connect(_fit_option.bind(line,card))
        _fit_option.call_deferred(line,card)
        choices.append(card)
    if not q.options or q.isOther:
        field = U.text_box(body,"Or write a different answer…" if q.options else "Write your answer…",U.EDIT_SHORT)
        field.name = "FreeAnswer"
        field.accessibility_name = "Answer to "+q.question
        field.text = selected.text
        field.text_changed.connect(_type.bind(_generation))
        if not q.options: field.grab_focus()
    var permission: bool = turn.task.get("provider")=="claude" and q.id=="permission"
    var hint := "Your decision applies only to this request." if permission else "Your answer goes to the current task. Leave out passwords and other secrets."
    U.wrap(U.txt(body,hint,U.SMALL,U.SOFT,U.REGULAR))
    if step: U.button(footer,"Previous",_move.bind(-1,_generation),U.FOG,U.INK,"back",U.LARGE)
    U.button(footer,"Later",_later.bind(_generation),U.FOG,U.INK,"history",U.LARGE).name = "Later"
    U.gap(footer)
    var final := step+1==questions.size()
    var action := "Send decision" if permission else "Send answer"
    submit = U.button(footer,action if final else "Next",_move.bind(1,_generation),U.PINE,U.WHITE,"send" if final else "right",U.LARGE)
    submit.name = "AnswerPip"
    body.get_parent().scroll_vertical = 0
    _preview()

func _fit_option(line: HBoxContainer, card: Button) -> void:
    if is_instance_valid(line) and is_instance_valid(card):
        card.custom_minimum_size.y = maxf(60.,line.get_combined_minimum_size().y+24.)

func _choose(index: int, generation: int) -> void:
    if not _current() or generation!=_generation: return
    var turn: Dictionary = jobs.turns[key]
    turn.choices[turn.question.questions[step].id].pick = index
    _preview()

func _type(generation: int) -> void:
    if not _current() or generation!=_generation: return
    var turn: Dictionary = jobs.turns[key]
    turn.choices[turn.question.questions[step].id].text = field.text
    _choose(-1,generation)

func _answer(q: Dictionary) -> String:
    var row: Dictionary = jobs.turns[key].choices.get(q.id,{})
    if not row: return ""
    return q.options[row.pick].label if row.pick>=0 else row.text.strip_edges()

func _preview() -> void:
    var turn: Dictionary = jobs.turns[key]
    var q: Dictionary = turn.question.questions[step]
    var pick: int = turn.choices[q.id].pick
    for i in choices.size():
        var chosen := i==pick
        var card := choices[i]
        card.add_theme_stylebox_override("normal",U.plate(U.MINT if chosen else U.WHITE,U.R_CONTROL,0,0,0,U.TEAL if chosen else U.CLEAR,U.FOCUS))
        card.find_child("Selected",true,false).modulate.a = 1. if chosen else .13
    if field: field.modulate.a = 1. if pick<0 else .64
    var value := _answer(q)
    submit.disabled = value.is_empty() or value.length()>4096
    submit.tooltip_text = "Use up to 4,096 characters." if value.length()>4096 else ""

func _move(direction: int, generation: int) -> void:
    if not _current() or generation!=_generation or (direction>0 and submit.disabled): return
    var questions: Array = jobs.turns[key].question.questions
    if direction<0 or step<questions.size()-1:
        step = clampi(step+direction,0,questions.size()-1)
        _question()
        return
    var answers := {}
    for q: Dictionary in questions:
        var value := _answer(q)
        if value.is_empty() or value.length()>4096: return
        answers[q.id] = value
    var warning: String = jobs.answer_turn(key,id,ticket,answers)
    if warning: app.toast(warning,"help")
    elif app.mode=="pip_activity": app.back()

func _later(generation: int) -> void:
    if not _current() or generation!=_generation: return
    jobs.turns[key].quiet_until = Time.get_ticks_msec()+60000
    app.back()
    app.toast("You can answer in the chat when you’re ready.","agent")
