extends "res://qa/ui_test.gd"
## Exercise real UI, orchestration, event queue, shutdown guard and Rust save
## while replacing only the CLI calls. This suite never sends an API request.
class Streams:
    var real
    var launches:=[]
    var queue:=[]
    var stopped:=[]
    var hold:=false
    func uid():return real.uid()
    func prefs(group,data):return real.prefs(group,data)
    func start(kind,payload):
        assert(kind=="codex")
        if hold:return JSON.stringify({"error":"Folder busy"})
        launches.append(JSON.parse_string(payload))
        return JSON.stringify({"id":91000+launches.size()})
    func cancel(id):stopped.append(id)
    func poll():
        var data=JSON.stringify(queue)
        queue.clear()
        return data
    func reply(slot:int,payload:Dictionary,phase:="progress"):
        queue.append({"id":91000+slot,"phase":phase,"data":payload})

var streams=Streams.new()
var jobs
var desk
var chat
var logbook
var size_tag:String

func wait_ui():
    await create_timer(.29).timeout
    await RenderingServer.frame_post_draw

func send_offline():
    # Keep this swap synchronous. Game rendering never sees the stand-in.
    db.native=streams
    chat.send.pressed.emit()
    db.native=streams.real

func flush():
    db.native=streams
    jobs.timers=0.
    jobs._process(.05)
    db.native=streams.real

func exercise():
    await boot()
    size_tag="_small" if root.size.x<1240 else ""
    streams.real=db.native
    db.info.apps.codex=true
    jobs=game.service;desk=game.modules.studio;chat=desk.prompt;logbook=chat.monitor
    var hud=game.ui
    var screens=game.modules.screens
    var glass:Dictionary=game.stage.screen_source
    game.open("codex")
    await wait_ui()
    check(chat.send.text=="Send" and not chat.elsewhere.visible,"Empty corner starts ready")
    chat.field.text="Update the tide calendar in pier.md"
    chat.edit.pressed.emit()
    send_offline()
    check(streams.launches.size()==1 and streams.launches[0].edit and not chat.write_for_turn,"First turn receives a single write grant")
    check(jobs.turn_id("studio")==91001 and jobs.turn_id("paper")==0,"Worker assigned only to original corner")
    check(glass.has("shore") and glass.has("cove") and not glass.has("writing"),"Only computers belonging to the running corner receive postcards")
    var initial=glass.get("shore")
    var material=game.stage.nodes.shore.get_node("Screen").material_override
    screens._tick(.26)
    check(glass.get("shore")!=initial and material==game.stage.nodes.shore.get_node("Screen").material_override,"Courier flight updates the texture without changing materials")
    screens.shots["studio"]=initial
    screens._update()
    screens._tick(.27)
    check(glass.get("shore")==initial and screens.flying.is_empty(),"Explicit still has priority over task artwork")
    screens.clear("studio")
    check(screens.flying.has("shore") and glass.get("shore")!=initial,"Clearing the still reveals the current task")
    check(jobs.agent("Do not send twice",false)!="","Concurrent send to same corner rejected before any worker")
    var stale:Callable=jobs.callbacks[91001][1]
    streams.reply(1,{"state":"Reading","thread":"pier-1","note":"Inspecting pier.md"})
    flush()
    await wait_ui()
    check(chat.status.text=="Reading" and chat.send.text=="Stop" and chat.start.disabled,"Current task shows its own state and Stop")
    desk.activate("paper","codex")
    await wait_ui()
    check(chat.send.text=="Send" and not chat.send.disabled and not chat.start.disabled and chat.elsewhere.visible,"Other project can compose and send while the first runs")
    check(game.stage.actor_busy and hud.task_bar.visible,"Pip remains at work after switching")
    chat.field.text="Summarize the field notes about puffins"
    streams.hold=true
    send_offline()
    check(chat.field.text.begins_with("Summarize") and not jobs.turns.has("paper"),"Folder conflict keeps the unsent prompt editable")
    streams.hold=false
    send_offline()
    check(jobs.turn_id("paper")==91002 and not streams.launches[1].edit,"Independent read-only turn starts")
    check(streams.launches[0].project!=streams.launches[1].project,"Real work folders stay separate")
    streams.reply(2,{"state":"Thinking","thread":"birds-2","note":"Comparing field notes","model":"Offline fixture"})
    streams.reply(1,{"state":"Editing","item":"a","delta":"High tide ","note":"Changing pier.md"})
    streams.reply(2,{"item":"b","delta":"Two "})
    streams.reply(1,{"item":"a","delta":"at noon."})
    streams.reply(2,{"item":"b","delta":"puffins."})
    flush()
    await wait_ui()
    check(jobs.turns.size()==2 and jobs.running_id==91002 and jobs.status_title("paper").contains("2 active"),"Concurrent state includes the foreground ID")
    check(db.tasks.studio[0].response=="High tide at noon." and db.tasks.paper[0].response=="Two puffins.","Interleaved response chunks routed to their own conversation")
    check(db.projects.paper.thread=="birds-2" and db.projects.studio.thread=="pier-1","Thread IDs stay bound to original corners")
    check(chat.status.text=="Thinking" and chat.latest.text=="Two puffins.","No other corner's reply in the visible chat")
    check(chat.stream_badge.text=="Thinking" and chat.stream_model.text=="Offline fixture","Stream badge and model follow live updates")
    check(game.modules.options.has_pending_work(),"Concurrent tasks block a silent shutdown")
    await capture("tasks_stream"+size_tag)
    game.close_all()
    await wait_ui()
    check("2 active" in hud.status_text.text,"HUD shows both active tasks")
    await capture("tasks_world"+size_tag)
    await click(hud.task_bar)
    await wait_ui()
    check(game.mode=="codex_tasks" and logbook.handles.size()==2,"HUD opens task list when more than one corner needs attention")
    if logbook.handles.size()!=2:
        await done()
        return
    check(logbook.handles.paper.state.text=="Thinking" and logbook.handles.studio.state.text=="Editing","Rows display independent progress")
    await capture("tasks_active"+size_tag)
    game.close_all()
    await click(hud.phone_btn)
    await wait_ui()
    await click(hud.overlay.find_child("PhoneUpdates",true,false))
    var tasks: Button = hud.overlay.find_child("PhoneTasks",true,false)
    check(tasks.visible and "2 active" in tasks.text,"Updates exposes a task button with live status")
    streams.reply(1,{"thread":"pier-1","response":"High tide at noon.","changed":["pier.md"]},"complete")
    flush()
    await wait_ui()
    check(glass.get("shore")==screens.cards.picture("new",db.objects.shore.style,0) and screens.flying.has("writing"),"Finished desk now shows mail while the other keeps flying")
    check("1 active" in tasks.text and "1 new" in tasks.text,"Phone refreshes on completion without reopening")
    await click(tasks)
    await wait_ui()
    check(game.mode=="codex_tasks" and jobs.unseen.has("studio") and not logbook.handles.studio.stop.visible,"Finished turn loses Stop but retains the reply badge")
    await capture("tasks_update"+size_tag)
    await click(logbook.handles.studio.view)
    await wait_ui()
    check(not glass.has("shore") and glass.has("writing"),"Reading only restores wallpaper for the opened corner")
    check(game.mode=="codex" and db.active=="studio" and jobs.unseen.is_empty(),"Open the finished task and acknowledge only its badge")
    check(chat.send.text=="Send" and game.stage.actor_busy and chat.elsewhere.visible,"Composer re-enabled while the second task stays live")
    chat.field.text="Check the next tide"
    send_offline()
    check(streams.launches[2].thread=="pier-1" and not streams.launches[2].edit,"Resume the right thread without reusing its edit grant")
    stale.call({"thread":"incorrect","item":"unexpected","delta":"Late bytes"})
    check(db.tasks.studio.back().response=="" and db.projects.studio.thread=="pier-1","Ignore a stale callback after starting a replacement turn")
    await click(chat.elsewhere)
    await wait_ui()
    check(game.mode=="codex_tasks" and logbook.handles.studio.stop.visible,"Compact status link brings back all projects")
    db.native=streams
    logbook.handles.paper.stop.pressed.emit()
    db.native=streams.real
    check(streams.stopped==[91002] and jobs.summary("paper")=="Stopping…" and not jobs.turns.studio.stopping,"Stop dispatches exactly one background job ID")
    check(logbook.handles.paper.stop.disabled and not logbook.handles.studio.stop.disabled,"Only the requested row disables Stop")
    streams.reply(2,{"error":"Cancelled by the user"},"failed")
    streams.reply(3,{"note":"Reading pier.md","state":"Reading"})
    flush()
    check(glass.get("writing")==screens.cards.picture("stopped",db.objects.writing.style,0),"Interrupted task shows a resting courier")
    check(jobs.turns.size()==1 and game.stage.actor_busy and jobs.unseen.paper.state=="Stopped","One cancellation cannot stop another turn")
    streams.reply(3,{"response":"Next tide at 18:00.","thread":"pier-1"},"complete")
    flush()
    await wait_ui()
    check(not jobs.running_id and not game.stage.actor_busy and jobs.unseen.size()==2,"Pip rests after the final reply")
    check(not game.modules.options.has_pending_work(),"Unread replies alone do not block exit")
    await click(logbook.handles.paper.view)
    await wait_ui()
    check(db.active=="paper" and jobs.unseen.size()==1 and jobs.unseen.has("studio"),"Only the opened project loses its badge")
    game.close_all()
    await wait_ui()
    await click(hud.task_bar)
    await wait_ui()
    check(db.active=="studio" and game.mode=="codex" and not hud.task_bar.visible,"Last update opens its own corner directly")
    check(screens.activity.is_empty() and glass.is_empty(),"Reading the last update restores original monitors")
    var saved=db.prefs("tasks")
    check(saved.studio.size()==2 and saved.paper.size()==1 and saved.studio[0].changed==["pier.md"],"Both timelines persisted in the QA save")
    check(saved.paper[0].state=="Stopped" and not saved.studio[1].pending and saved.studio[1].thread=="pier-1","Persist correct cancellation, thread and pending state")
    check(streams.launches.size()==3 and streams.stopped.size()==1,"No extra task submitted while moving between views")
    await done()

