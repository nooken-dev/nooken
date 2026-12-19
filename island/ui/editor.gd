extends Node
## A retained local editor for each work corner. A scene switch only hides
## the native child. Jobs, the terminal and unsaved models stay in memory.
const U=preload("res://ui/paint.gd")
const TOP=&"editor.top"
var app
var ui
var db
var host:int
var dock:Control
var last_bounds:Rect2i
var agent:Button
var changed:Label
var term:Label
var launched:=false
var showing:=false
var paired:=false
var every:=0.
var save_after:=-1.
var state:Dictionary={}
var edits:Dictionary={}
var kept:Dictionary={}
var test_events:Array=[]
var active_key:=""


func setup(controller):
    app=controller;ui=app.ui;db=app.db
    host=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE) if OS.get_name()=="Windows" else 0
    app.pages.editor=show_editor
    app.tick.connect(_tick)
    app.screen_change.connect(_on_change)
    app.service.agent_changed.connect(_status)
    _find_drafts()

func _find_drafts():
    var projects={}
    for key in db.projects:projects[key]=db.projects[key].path
    var reply=JSON.parse_string(db.native.editor(host,"available-drafts",JSON.stringify(projects),Rect2i()))
    for key in reply.get("available",[]):kept[key]=true

func _on_change(before:String,after:String):
    if before!="editor" or after=="editor":return
    if showing:command("hide")
    showing=false
    dock=null;agent=null;changed=null;term=null
    _save()

func _save():
    if save_after>=0.:
        db.persist("projects",db.projects)
        save_after=-1.

func _tick(dt:float):
    if not launched:return
    if save_after>=0.:
        if save_after<=dt:_save()
        else:save_after-=dt
    if showing and is_instance_valid(dock) and U.pixel_rect(dock)!=last_bounds:
        command("resize")
    every-=dt
    if every>0.:return
    every=.015 if showing else (.052 if has_shell() else .165)
    command("status")

func dirty()->bool:
    return state.get("dirty",false) or state.get("pending",false)

func has_shell()->bool:
    return state.get("any_terminal",state.get("terminal",false))

func prepare_quit():
    if not launched:return
    command("saved-query")
    var timeout:int=Time.get_ticks_msec()+1200
    while state.get("pending",false) and Time.get_ticks_msec()<timeout:
        await get_tree().process_frame
        command("status")
    _save()

# Both the explicit quit request and optional recovery copies go directly
# through the editor host. No buffer text belongs in the island save.
func keep_drafts()->String:
    if not launched:return "Open Workbench to check your changes."
    await prepare_quit()
    if state.get("pending",false):return "Workbench is still saving. Try again in a moment."
    if not state.get("dirty",false):return "Your open tabs have already been saved."
    var reply=command("keep-drafts")
    var timeout:int=Time.get_ticks_msec()+12000
    while reply.get("keeping",false) and Time.get_ticks_msec()<timeout:
        await get_tree().create_timer(.025).timeout
        reply=command("status")
    if reply.has("error") or reply.get("keeping",false):
        command("cancel-keep")
        return reply.get("error","Workbench isn’t responding. Return to your tabs and save a copy.")
    if reply.get("keep_error",""):return reply.keep_error
    if not reply.get("kept",0):return "No drafts were kept. Please check the edited tabs."
    _save()
    return ""

func shutdown():
    if not launched:return
    showing=false
    command("shutdown")
    launched=false
    _save()

# Call after a switch sound changes while Workbench is already visible.
func refresh_typing():
    if showing and active_key==db.active:
        command("typing","on" if app.sound.typing_enabled(active_key) else "off")

func command(action:String,param:="")->Dictionary:
    if showing and is_instance_valid(dock):last_bounds=U.pixel_rect(dock)
    var answer:Dictionary=JSON.parse_string(db.native.editor(host,action,param,last_bounds))
    if answer.has("error"):
        app.toast(answer.error,"help")
        return answer
    # Consume the pulse here. Do not keep it in the editor state or event list.
    if answer.erase("typingPulse") and showing and answer.get("visible",false) and active_key==db.active:
        if (app.mode=="editor" or (paired and app.mode=="browser")) and app.sound.typing_enabled(active_key):
            app.sound.keystroke(active_key)
    var previous:bool=state.get("terminal",false)
    state=answer
    if previous!=state.terminal:_status("")
    for event in state.events:
        match event.cmd:
            "session":
                if not db.projects.has(event.key):continue
                edits[event.key]=event.dirty
                var p:Dictionary=db.projects[event.key]
                if not event.has("layout") and p.erase("layout"):save_after=.26
                for key in ["files","current","theme","fontSize","wrap","layout"]:
                    if event.has(key) and p.get(key)!=event[key]:
                        p[key]=event[key]
                        save_after=.26
                _status(event.key)
            "restored_drafts":
                kept[event.key]=true
                if showing and event.key==active_key:
                    app.toast("Restored %d unsaved tab%s"%[event.count,"" if event.count==1 else "s"],"edit")
            "protected_drafts":kept[event.key]=true
            "resolved_drafts":kept.erase(event.key)
            "qa":
                if app.qa_path:test_events.append(event.result)
            "error":app.toast(str(event.error),"help")
            "source_pin":
                var made=db.pin_sources(event.key,[event])
                var receipt={"ticket":event.ticket,"error":made.get("error","")}
                command.call_deferred("pin-result",JSON.stringify(receipt))
                if made.has("pins"):app.sound.cue("pickup")
            "collect":
                if db.projects.has(event.key) and event.get("relative",""):
                    app.service.deliveries.append({"op":"import","holder":"bag","params":{
                        "relative":event.relative,"project":db.projects[event.key].path,"name":event.relative.get_file()}})
            "codex","exit","browser","web_link","go_corner","chat_dock","quick_find":_navigate.call_deferred(event)
    return answer

func _navigate(event:Dictionary):
    if not showing or (app.mode!="editor" and not paired) or event.get("key",active_key)!=db.active:return
    if event.cmd=="exit":
        app.close_all()
    elif event.cmd=="quick_find":app.modules.quick_find.toggle()
    elif event.cmd=="go_corner":
        app.modules.studio.activate_index(int(event.index),true)
    elif event.cmd=="web_link":
        if paired:
            var browser=app.modules.browser
            browser.navigate(event.url,true)
            if not event.paired:browser.toggle_split()
        else:app.open("browser",{"url":event.url,"paired":event.paired})
    elif event.cmd=="browser":
        if paired:app.modules.browser.focus_address()
        else:app.open("browser")
    elif event.cmd=="chat_dock":app.modules.studio.prompt.desk.toggle()
    elif event.cmd=="codex":
        var file:String=event.get("relative","")
        var owned:String=event.get("asset","")
        if owned:
            for item in db.objects.values():
                if item.get("asset","")==owned:
                    file=item.filename+" (island copy)"
                    break
        var params={"from":"editor","file":file,"selection":event.get("selection","")}
        var chat=app.modules.studio.prompt.desk
        if chat.active("editor") or (paired and chat.active("browser")):chat.include(params)
        else:app.open("codex",params)

func _status(_key):
    if not showing or not is_instance_valid(agent):return
    var busy:bool=app.service.running_id!=0
    agent.text=app.service.status_title(db.active)
    U.font_color(agent,U.SUN if busy else U.WHITE)
    changed.visible=edits.get(active_key,false)
    term.visible=state.get("terminal",false)

func show_editor(params:Dictionary):
    active_key=db.active
    var proj:Dictionary=db.project()
    var frame=U.layer(ui.overlay)
    frame.mouse_filter=Control.MOUSE_FILTER_STOP
    U.fill(U.panel(frame,TOP,0))
    var line=U.row(frame,U.SNUG)
    U.fill(line,U.SNUG)
    line.anchor_bottom=0
    line.offset_bottom=47.
    U.gap(line,U.XS)
    U.button(line,"Island",app.close_all,U.GHOST,U.WHITE,"home",U.TOOL).tooltip_text="Return to the island    Ctrl + Shift + Q"
    var island_view=app.modules.island_view.control(line)
    var corner=U.button(line,proj.name.left(21),app.open.bind("projects"),U.CLEAR,U.MINT,"work",U.TOOL)
    corner.tooltip_text="Switch work corners    Ctrl + Shift + 1–6\n"+proj.path
    U.trim(U.txt(line,"  /    Workbench",U.SMALL,&"editor.show_editor_text",U.REGULAR))
    changed=U.txt(line,"●  Unsaved  ",U.CAPTION,U.SUN)
    term=U.txt(line,"Shell open   ",U.CAPTION,U.MINT)
    U.button(line,"T3 Code",app.open.bind("t3"),U.GHOST,U.WHITE,ui.badge("t3"), U.COMPACT).tooltip_text="Use your T3 Code window at this desk"
    if app.modules.has("screens"):
        U.round_btn(line,"eye","Show this screen on project computers for this session",app.modules.screens.send_to_desks.bind("editor"),U.TOOL,U.GHOST,U.WHITE)
    U.round_btn(line,"split","Open browser beside the editor",_pair,U.TOOL,U.GHOST,U.WHITE)
    U.button(line,"Browser",app.open.bind("browser"),U.CLEAR,U.WHITE,"browser", U.COMPACT)
    agent=U.button(line,"Codex",app.modules.studio.prompt.desk.toggle,U.GHOST,U.WHITE,"agent", U.COMPACT)
    agent.tooltip_text="Show Codex beside the editor    Ctrl + Shift + J"
    U.gap(line,U.XS)
    dock=U.layer(frame)
    dock.offset_top=54.
    var cover=U.center(dock)
    U.fill(cover)
    var col=U.col(cover,U.MD,BoxContainer.ALIGNMENT_CENTER)
    U.texture(col,ui.badge("editor"),92)
    var message=U.txt(col,"Opening "+proj.name+"…",U.LEAD,U.PAPER,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    message.custom_minimum_size.x=480.
    var reply=_present(params)
    app.args={}
    if reply.has("error"):
        U.wrap(message)
        message.text=reply.error
        U.button(col,"Choose a work corner",app.open.bind("projects"),U.MINT,U.PINE,"work")
    else:
        app.modules.island_view.bind_work("editor",island_view)
        if params.get("companion",false):app.modules.studio.prompt.desk.open()

func _pair():
    app.open("browser",{"paired":true,"companion":app.modules.studio.prompt.desk.active("editor")})

func _present(params:Dictionary)->Dictionary:
    var proj:Dictionary=db.project()
    var scene={"key":active_key,"name":proj.name,"project":proj.path,"theme":proj.get("theme","light"),
        "files":proj.get("files",[]),"current":proj.get("current",0),"fontSize":proj.get("fontSize",15),"wrap":proj.get("wrap",false)}
    scene.typing=app.sound.typing_enabled(active_key)
    if proj.has("layout"):scene.layout=proj.layout
    if params.has("asset"):scene.open={"asset":params.asset,"name":params.get("name","Island file")}
    elif params.has("relative"):
        scene.open={"relative":params.relative}
        if params.has("cursor"):scene.open.cursor=params.cursor
    showing=true
    var reply=command("show",JSON.stringify(scene))
    if reply.has("error"):
        if launched:command("hide")
        showing=false
        return reply
    launched=true
    _status("")
    return reply

func join_split(slot:Control)->bool:
    if paired and active_key==db.active and dock==slot:
        if U.pixel_rect(slot)!=last_bounds:command("resize")
        return true
    leave_split()
    dock=slot
    paired=true
    active_key=db.active
    var result=_present({})
    if result.has("error"):
        leave_split()
        return false
    return true

func leave_split():
    if not paired:return
    paired=false
    if showing:command("hide")
    showing=false
    dock=null
    _save()

