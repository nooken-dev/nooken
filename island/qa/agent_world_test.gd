extends "res://qa/turns_test.gd"
## Inject controlled bursts, simultaneous questions and late callbacks that
## would be difficult to time against a real app-server. Keep physics live.
class AgentEvents:
    extends Streams
    var answers := []
    var reject := false

    func start(kind, payload):
        if kind != "codex_answer": return super.start(kind,payload)
        if reject: return JSON.stringify({"error":"That question has closed."})
        answers.append(JSON.parse_string(payload))
        return JSON.stringify({"accepted":true})

var crew
var stage
var primary: String
var other: String
var worker: String

func advance(seconds: float):
    await create_timer(seconds).timeout
    await process_frame
    await process_frame

func photo(tag: String):
    if DisplayServer.get_name() != "headless":
        await capture("worker_" + str(root.size.x) + "_" + tag)

func ask(ticket: String) -> Dictionary:
    return {"state":"Question","activity":"question","note":"Needs your input",
        "question":{"request":ticket,"blocking":true,"questions":[
            {"id":"ferry","header":"Ferry route","question":"Which crossing should I check first?",
             "isOther":true,"options":[{"label":"The North pier","description":"Check the shorter crossing before the tide turns."},
                {"label":"Beacon Bay","description":"Start near the lighthouse."}]},
            {"id":"timing","header":"Arrival","question":"What time should the crew arrive?",
             "isOther":true,"options":[]}
        ]}}

func launch(corner: String, message: String):
    desk.activate(corner,"codex")
    chat.field.text = message
    send_offline()
    game.close_all()
    await advance(.12)

func setup_workers():
    await boot()
    game.force_input = true
    stage = game.stage
    jobs = game.service
    desk = game.modules.studio
    chat = desk.prompt
    streams = AgentEvents.new()
    streams.real = db.native
    db.info.apps.codex = true

func exercise():
    await setup_workers()
    await launch("studio","Find the ferry files.")
    primary = db.project().chat
    streams.reply(1,{"state":"Working","activity":"search","note":"Searching files","thread":"studio-task"})
    flush()
    await advance(.28)
    check(game.modules.has("crew"),"A real Codex progress event assigns an island worker")
    if not game.modules.has("crew"):
        streams.reply(1,{"error":"Task cancelled."},"failed")
        flush()
        await done()
        return
    crew = game.modules.crew
    worker = crew.for_corner("studio")
    check(worker=="otter" and stage.visitors[worker].actor.visible,"Pip himself takes the first task")
    await parallel()
    await questions()
    await travel()
    await cleanup()
    await delegated()
    await done()

func labels_clear() -> bool:
    for runner in crew.by_visitor.values():
        if not runner.badge.is_visible_in_tree(): continue
        var bubble: Rect2 = runner.badge.get_rect()
        for actor in [stage.player,stage.visitors.otter.actor,stage.visitors[crew.for_corner("paper")].actor]:
            var at: Vector3 = actor._part[&"Head"].to_global(Vector3(.0,.32,0.))
            var face: Vector2 = stage.camera.unproject_position(at)
            var side: Vector2 = stage.camera.unproject_position(at+stage.camera.global_basis.x*.245)
            if bubble.grow(face.distance_to(side)).has_point(face): return false
        for other_runner in crew.by_visitor.values():
            if other_runner!=runner and other_runner.badge.is_visible_in_tree() and bubble.intersects(other_runner.badge.get_rect()): return false
    return true

func parallel():
    var actor = stage.visitors[worker].actor
    var start: Vector3 = actor.position
    await advance(.63)
    check(actor.assignment=="search" and actor.position.distance_to(start)>.35,"A search has a real destination and a lens")
    await photo("search")
    await launch("paper","Check the lighthouse repairs.")
    var second: String = crew.for_corner("paper")
    other = db.project().chat
    streams.reply(2,{"state":"Working","activity":"command","note":"Running a command","thread":"paper-task"})
    streams.reply(1,{"activity":"carry","file":"private/reports/harbour.txt","count":2})
    flush()
    await advance(.79)
    check(second and second!=worker and crew.by_visitor.size()==2,"Concurrent jobs get independent visitors")
    if not second: return
    var a = crew.by_visitor[worker]
    var b = crew.by_visitor[second]
    check(a.job==91001 and b.job==91002 and a.chat==primary and b.chat==other and a.tint!=b.tint,"Distinct colors and exact chat ownership")
    check(crew._chat_title(a)=="Find the ferry files." and crew._chat_title(b)=="Check the lighthouse repairs.",
        "Each Pip worker gets the title from its own chat")
    check(actor.assignment=="carry" and stage.visitors[second].actor.assignment=="command","A folder and computer coexist on separate workers")
    check(jobs.turns.studio.steps.back().file=="harbour.txt","History limits file details to a leaf")
    check(not "harbour.txt" in JSON.stringify(db.prefs("tasks")),"Work props do not persist live file details")
    check(a.badge.is_visible_in_tree() or b.badge.is_visible_in_tree(),"At least one task bubble is readable")
    check(labels_clear(),"Task labels leave faces and other labels clear when workers cross")
    await photo("parallel")
    var chosen = a if a.badge.is_visible_in_tree() else b
    if chosen.badge.is_visible_in_tree():
        check(chosen.badge._title.text==crew._chat_title(chosen) and chosen.badge._title.get_parent().get_child_count()==2,
            "The two-line bubble shows the chat title and activity")
        await click(chosen.badge)
        await wait_for_walk()
        await advance(.21)
        check(game.mode=="codex" and db.active==chosen.project and db.project().chat==chosen.chat,"Pressing a moving nameplate opens exactly that conversation")
        game.close_all()
    game.use("@"+worker)
    await advance(.3)
    check(game.mode=="codex" and db.active=="studio" and db.project().chat==primary,"Talking returns to a different corner and its running chat")
    var panel = chat.activity
    check(panel.button.visible and panel.button.text=="Activity","Chat shows live activity controls")
    await click(panel.button)
    await advance(.28)
    check(game.mode=="pip_activity" and panel.id==91001 and panel.face.text=="Gathering files","Activity view lists the current task")
    if game.mode=="pip_activity":
        streams.reply(1,{"activity":"read","file":"notes.txt","state":"Reading"})
        flush()
        await advance(.2)
        check(panel.face.text=="Reading a file","New feedback updates the live timeline while open")
        await photo("activity")
    game.close_all()

func answer_now():
    db.native=streams
    chat.activity.submit.pressed.emit()
    db.native=streams.real

func questions():
    desk.activate("paper","codex",{"chat":other})
    var draft := "Unsent lighthouse changes"
    chat.field.text = draft
    chat.field.grab_focus()
    streams.reply(1,ask("first"))
    flush()
    await advance(.24)
    check(jobs.question_count()==1 and jobs.primary_task()=="studio" and crew.by_visitor[worker].seeking,"A pending question takes priority and calls the right worker")
    check(game.mode=="codex" and chat.field.text==draft and db.active=="paper" and chat.field.has_focus(),"No question steals the draft or keyboard")
    check(jobs.answer_turn("paper",91001,"first",{}).contains("no longer") and not streams.answers,"Reject a wrong-corner answer without dispatching it")
    game.close_all()
    await advance(.25)
    await click(game.ui.task_bar)
    await advance(.28)
    var panel = chat.activity
    check(game.mode=="pip_activity" and panel.id==91001 and panel.ticket=="first","Answer from HUD despite another active chat")
    if game.mode!="pip_activity": return
    check(panel.submit.disabled and panel.choices.size()==2,"No choice is selected implicitly")
    await click(panel.choices[1])
    check(not panel.submit.disabled,"Selecting an option enables Next")
    await photo("options")
    await click(panel.submit)
    await advance(.14)
    check(panel.step==1 and panel.field.has_focus() and panel.submit.disabled,"Free text has keyboard focus on the second question")
    if panel.step!=1: return
    panel.field.text="   "
    panel.field.text_changed.emit()
    check(panel.submit.disabled,"A blank message is not an answer")
    panel.field.text="x".repeat(4097)
    panel.field.text_changed.emit()
    check(panel.submit.disabled,"Overlong answers stay local")
    panel.field.text="  before the high tide  "
    panel.field.text_changed.emit()
    check(not panel.submit.disabled,"A real answer can be submitted")
    var stale: Callable = panel.submit.pressed.get_connections().back().callable
    await click(panel.footer.get_node("Later"))
    game.close_all()
    await advance(.24)
    check(not crew.by_visitor[worker].seeking and jobs.question_count()==1 and not streams.answers,"Later pauses the approach and keeps the question")
    check(not "before the high tide" in JSON.stringify(db.prefs("tasks")) and not "Beacon Bay" in JSON.stringify(db.prefs("tasks")),"Private answers and prompts stay out of saved task history")
    game.use("@"+worker)
    await advance(.25)
    check(game.mode=="pip_activity" and not panel.submit.disabled,"Returning retains the choice")
    await click(panel.submit)
    await advance(.17)
    check(panel.field.text.strip_edges()=="before the high tide","Returning retains a typed answer")
    streams.reject=true
    answer_now()
    streams.reject=false
    check(game.mode=="pip_activity" and jobs.question_count()==1,"A failed handoff preserves the form")
    streams.reply(1,ask("replacement"))
    flush()
    await advance(.18)
    check(not jobs.turns.studio.has("choices") and jobs.question_count()==1,"An updated request invalidates old choices")
    game.close_all()
    game.use("@"+worker)
    await advance(.19)
    check(game.mode=="pip_activity" and panel.submit.disabled and panel.ticket=="replacement","New prompt does not inherit a previous reply")
    await click(panel.choices[0])
    await click(panel.submit)
    await advance(.14)
    panel.field.text="Sunrise"
    panel.field.text_changed.emit()
    db.native=streams
    if stale.is_valid(): stale.call()
    db.native=streams.real
    check(not streams.answers and jobs.question_count()==1,"A stale button cannot send an answer to a later request")
    if not streams.answers: answer_now()
    await advance(.18)
    check(streams.answers.size()==1 and streams.answers[0].id==91001 and streams.answers[0].request=="replacement" and streams.answers[0].answers=={"ferry":"The North pier","timing":"Sunrise"},"Send answers once, to the original job only")
    check(not jobs.question_count() and not crew.by_visitor[worker].seeking and game.mode=="codex","Answer returns to the live task and stops the chase")
    game.close_all()
    game.use("@"+crew.for_corner("paper"))
    await advance(.13)
    check(game.mode=="codex" and db.active=="paper" and chat.field.text==draft and streams.launches.size()==2,"The second worker still owns its chat and untouched draft")
    game.close_all()

func position_of(who: String) -> Vector2:
    var v: Vector3 = stage.visitors[who].actor.position
    return Vector2(v.x,v.z)

func door_button(id := "LetIn") -> Button:
    var button: Button = game.ui.play.find_child(id,true,false)
    return button if button and button.is_visible_in_tree() and not button.disabled else null

func answer_door(who: String, allow := true) -> bool:
    var id := "LetIn" if allow else "NotNow"
    var deadline := Time.get_ticks_msec()+4400
    while not door_button(id) and Time.get_ticks_msec()<deadline: await process_frame
    var button := door_button(id)
    check(button!=null and not stage.visitors[who].actor.visible,"The visitor waits outside for a decision")
    if not button: return false
    await click(button)
    return true

func travel():
    streams.reply(1,ask("walk"))
    streams.reply(2,{"activity":"search","state":"Searching"})
    flush()
    var target := Vector2(0,10.5)
    check(stage.footpath.go(target),"Start walking while both workers have a route")
    var before := position_of(worker)
    var limit := Time.get_ticks_msec()+8200
    var safe := true
    var clearance := 5.
    var frames := 0
    while Time.get_ticks_msec()<limit:
        await process_frame
        frames += 1
        var pos := position_of(worker)
        clearance = minf(clearance, pos.distance_to(db.player))
        if frames%5==0 and not db.native.can_stand(db.area,pos,.30): safe = false
        if not stage.footpath.active and pos.distance_to(db.player)<1.69 and frames>15: break
    print("WALK player=",db.player," worker=",position_of(worker)," peer=",position_of(crew.for_corner("paper"))," goal=",crew.by_visitor[worker].goal," frames=",frames)
    check(db.player.distance_to(target)<.38,"Workers never replace the player's own requested path")
    check(position_of(worker).distance_to(before)>2.2 and position_of(worker).distance_to(db.player)<1.7,"The worker follows a moving player and catches up")
    check(safe and clearance>.7,"Pip stays clear of static obstacles and the player")
    await advance(.32)
    check(labels_clear(),"The question stays off the player’s face")
    await photo("approach")
    print("KEY distance=",position_of(worker).distance_to(db.player)," near=",stage.nearby()," focus=",game.focus_id," other hover=",game.mouse_id!=""," goal=",crew.by_visitor[worker].goal)
    await keyboard(KEY_E)
    await wait_for_walk()
    await advance(.21)
    if game.mode!="pip_activity": print("KEY mode=",game.mode)
    check(game.mode=="pip_activity" and chat.activity.ticket=="walk","Press E to talk to the worker at your shoulder")
    game.close_all()
    stage.arrive("cottage",Vector2(-.16,2.73),PI)
    await answer_door(worker)
    await advance(2.1)
    var indoors: Dictionary = stage.visitors[worker]
    check(indoors.actor.visible and crew.by_visitor[worker].area=="cottage" and db.native.can_stand(db.area,position_of(worker),.3),"Working agents find safe ground in a new room")
    check(indoors.passing.selectable() and position_of(worker).distance_to(db.player)<1.8,"A question can reach you indoors")
    stage.rebuild()
    await advance(.23)
    check(indoors.actor.visible and indoors.passing.selectable() and crew.for_corner("studio")==worker,"Rebuilding the room keeps the same waiting worker visible and available")
    await photo("indoors")
    var pick: Vector2 = stage.camera.unproject_position(indoors.actor.position+Vector3.UP*.92)
    print("ROOM pick=",stage.pick(pick)," origin=",position_of(worker)," peer=",position_of(crew.for_corner("paper"))," player=",db.player)
    check(stage.pick(pick)=="@"+worker,"Indoors, the original actor can be picked")
    stage.home()
    await advance(.85)
    check(crew.by_visitor[worker].area=="bay" and jobs.turn_id("studio")==91001,"Going home keeps the question and rejects stale room paths")

func cleanup():
    var second: String = crew.for_corner("paper")
    streams.reply(2,ask("paper-ticket"))
    flush()
    await advance(.25)
    check(jobs.question_count()==2 and crew.by_visitor[second].seeking,"Two workers can independently request attention")
    game.use("@"+second)
    await advance(.16)
    check(game.mode=="pip_activity" and chat.activity.ticket=="paper-ticket","The second visitor opens its own form")
    db.native=streams
    jobs.stop_turn("paper",91002)
    db.native=streams.real
    check(streams.stopped==[91002] and jobs.question_count()==1 and jobs.turns.studio.question.request=="walk","Stopping one worker leaves the other waiting")
    streams.reply(2,{"error":"Task cancelled."},"failed")
    flush()
    game.close_all()
    await advance(1.9)
    check(not stage.visitors.has(second) and not crew.for_corner("paper") and crew.for_corner("studio")==worker,"Completed temporary helper leaves without removing Pip")
    streams.reply(1,{"response":"I found the plans. Should I bring them to the pier?","thread":"studio-task"},"done")
    flush()
    await advance(.2)
    check(crew.by_visitor[worker].prompt and not crew.by_visitor[worker].seeking and jobs.question_count()==0,"A finished reply ending in a question is a reminder, never a chase")
    game.use("@"+worker)
    await advance(.22)
    check(game.mode=="codex" and db.active=="studio" and db.project().chat==primary and streams.answers.size()==1,"Reading the question opens the correct chat and sends nothing")
    game.close_all()
    await advance(1.9)
    check(not crew.workers and not crew.by_visitor and not stage.visitors.otter.has("work") and stage.visitors.otter.actor.assignment=="","All transient workers, gestures and labels unwind")
    await launch("paper","First cancellation")
    streams.reply(3,{"activity":"command"})
    flush()
    await advance(.12)
    streams.reply(3,{"error":"Task cancelled."},"failed")
    flush()
    await launch("paper","Quick restart")
    streams.reply(3,ask("late"))
    streams.reply(4,{"activity":"edit"})
    flush()
    await advance(.48)
    check(crew.for_corner("paper")=="otter" and crew.by_visitor.otter.job==91004 and not jobs.question_count() and stage.visitors.otter.actor.assignment=="edit","A new job survives late events and retirement from a cancelled run")
    streams.reply(4,{"response":"All done."},"done")
    flush()
    await advance(.26)
    check(stage.visitors.otter.actor.assignment=="done" and not crew.by_visitor.otter.seeking,"An ordinary reply has a short completion gesture")
    check(crew.by_visitor.otter.badge._action.text=="Done","A completed root worker shows Done on its bubble")
    await advance(3.8)
    check(crew.for_corner("paper")=="otter","An unread reply waits on the island")
    game.use("@otter")
    await advance(.3)
    game.close_all()
    await advance(1.9)
    check(not crew.workers and stage.visitors.size()==2,"No extra visitors remain after the last job")

func helpers_for(project: String) -> Dictionary:
    var helpers := {}
    for runner in crew.by_visitor.values():
        if runner.project==project and not runner.token and runner.session:
            helpers[runner.session] = runner
    return helpers

func delegated():
    await launch("studio","Check both ferry routes.")
    var slot: int = streams.launches.size()
    streams.reply(slot,{"activity":"plan","state":"Working"})
    streams.reply(slot,{"subagents":{"1":{"activity":"read","file":"jetty.txt","count":1},"2":{"activity":"command"}}})
    flush()
    await advance(.85)
    var children := helpers_for("studio")
    check(children.has("1") and children.has("2") and crew.by_visitor.size()==3,"Pip and two subagents appear for one turn")
    if not children.has("1") or not children.has("2"):
        streams.reply(slot,{"error":"Task cancelled."},"failed")
        flush()
        return
    var pip = crew.by_visitor[crew.for_corner("studio")]
    var reader = children["1"]
    var runner = children["2"]
    check(reader.chat==pip.chat and reader.job==pip.job and runner.chat==pip.chat and runner.job==pip.job,
        "Each helper belongs to the exact parent conversation")
    # The reader searches on the walk to the file and rummages on arrival.
    check(reader.action=="read" and stage.visitors[reader.name].actor.assignment in ["search","rummage","read"]
        and stage.visitors[runner.name].actor.assignment=="command" and stage.visitors[pip.name].actor.assignment=="plan",
        "Three independent assignments run at once")
    check(reader.filename=="jetty.txt" and not runner.filename and not "jetty.txt" in JSON.stringify(db.tasks)
        and jobs.turns.studio.steps.back().action=="plan","Child props stay out of parent activity and saved tasks")
    await photo("subagents")

    await launch("paper","Review the lighthouse.")
    var peer: int = streams.launches.size()
    streams.reply(peer,{"subagents":{"1":{"activity":"search"}}})
    streams.reply(slot,ask("routes"))
    streams.reply(slot,{"subagents":{"1":{"activity":"done"},"2":{"activity":"edit"}}})
    flush()
    await advance(.65)
    var paper := helpers_for("paper")
    check(paper.has("1") and paper["1"]!=reader and paper["1"].live=="search" and reader.dismissed and runner.live=="edit",
        "A finished helper leaves while the matching helper on another job keeps working")
    check(jobs.question_count()==1 and pip.live=="question" and not runner.seeking,
        "Only the parent asks for input while its remaining child keeps working")
    await advance(1.2)
    check(not crew.workers.has(reader.identity) and not stage.visitors.has(reader.name),"The completed helper disappears without input")
    db.native = streams
    jobs.stop_turn("paper",jobs.turn_id("paper"))
    db.native = streams.real
    streams.reply(peer,{"subagents":{"1":{"activity":"read"}}})
    streams.reply(slot,{"subagents":{"1":{"activity":"search"},"2":{"activity":"failed"},"3":{"activity":"done"}}})
    flush()
    var resumed = crew.workers.get(reader.identity)
    check(not jobs.turns.paper.has("subagents") and resumed and resumed.live=="search" and runner.live=="failed"
        and not crew.workers.has("helper:studio:"+str(pip.job)+":3"),
        "A follow-up returns, a failed helper stays and a completed-only snapshot stays invisible")
    streams.reply(peer,{"error":"Task cancelled."},"failed")
    streams.reply(slot,{"response":"Both routes checked."},"done")
    flush()
    await advance(1.9)
    check(not helpers_for("paper") and helpers_for("studio").keys()==["2"] and crew.for_corner("studio")==pip.name and pip.live=="done"
        and stage.visitors[runner.name].actor._knockout==1.,
        "A failed helper stays down after the parent completes")
    crew._choose({"visitor":runner.name,"job":runner.job},"Archive")
    game.use("@"+pip.name)
    await advance(.24)
    check(game.mode=="codex" and db.active=="studio" and db.project().chat==pip.chat and not jobs.has_update("studio",pip.chat),
        "Talking to the finished root agent opens and reviews its chat")
    game.close_all()
    await advance(1.9)
    check(not crew.workers and stage.visitors.size()==2,"Review releases the final visitor")
