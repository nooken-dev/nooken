extends "res://qa/managed_windows.gd"
## Real codex app-server in a new network namespace with a deterministic
## local model. The launcher owns the fresh home, game and project folders.

func run_desks():
    if not FileAccess.file_exists(output.path_join("crew.fixture")) or not FileAccess.file_exists(output.path_join("bin/codex")) or not DirAccess.dir_exists_absolute(output.path_join("qa-codex")):
        check(false,"Missing private Codex fixture")
        return
    var filming := not Engine.get_write_movie_path().is_empty()
    if filming:
        game.ui.legend.hide()
        game.stage.zoom = 8.95
        game.stage.pitch = 23.
        game.stage.snap_view()
        await pause(.83)
    else:
        feeds.toggle_stats()
        feeds.stats.hide()
        await measure("island_idle")
        check(samples.back().game_fps>0.,"Collect a baseline frame sample")
    var studio = game.modules.studio
    var chat = studio.prompt
    var jobs = game.service
    var crew = game.modules.crew
    var stage = game.stage
    var key := "studio"
    var thread: String = jobs.chats.create(key,"Paint the ferry")
    studio.activate(key,"codex",{"chat":thread})
    var base: String = db.project().path.replace("\\","/").simplify_path()
    if not base.begins_with(output.simplify_path()+"/"):
        check(false,"Studio project is inside this private test profile")
        return
    var sample := FileAccess.open(base.path_join("sample.txt"),FileAccess.WRITE)
    if not sample:
        check(false,"Can write to the disposable corner")
        return
    sample.store_line("The ferry needs a new coat of paint.")
    sample.close()
    chat.field.text = "Find sample.txt, read the brief and check which paint to order."
    await pause(1.65 if filming else .25)
    await click(chat.send)
    var job: int = jobs.turn_id(key)
    check(job>0,"The composer starts a real Codex process")
    if not job: return
    game.close_all()
    var before: Vector3 = stage.visitors.otter.actor.position
    var distance := .0
    var actions := {}
    var steps := {}
    var deadline := Time.get_ticks_msec()+35000
    var name_ := ""
    while jobs.turn_id(key)==job and Time.get_ticks_msec()<deadline:
        await process_frame
        name_ = crew.for_corner(key)
        if not name_ or not jobs.turns.has(key): continue
        var actor = stage.visitors[name_].actor
        var work = crew.by_visitor[name_]
        for item: Dictionary in jobs.turns[key].get("steps",[]): steps[item.action]=true
        distance += before.distance_to(actor.position)
        before = actor.position
        if work.elapsed>.51 and actor.assignment and not actions.has(actor.assignment):
            actions[actor.assignment] = true
            print("WORK ",actor.assignment,"  ",actor.position)
            await shot(actor.assignment)
        if work.live=="question" and work.seeking and work.elapsed>.8 and actor.position.distance_to(stage.player.position)<1.85: break
    print("WORK actions=",actions.keys()," steps=",steps.keys()," distance=",distance)
    for action: String in ["search","carry","read","command","question"]:
        check(actions.has(action) and steps.has(action),"Visible motion from Codex event "+action)
    check(distance>1.2,"Pip moves around while working")
    check(jobs.question_count()==1 and crew.by_visitor.has(name_),"The real CLI is waiting for input")
    if jobs.question_count()!=1 or not crew.by_visitor.has(name_):
        print("Final worker status ",db.tasks.get(key,[{}]).back().get("note",""))
        jobs.stop_turn(key,job)
        return
    var home: Vector2 = db.player
    if filming:
        # One walk toward the camera, then let the native question play out.
        stage.footpath.go(Vector2(.14,10.6))
        await pause(3.25)
    else:
        await walk_for_answer(home)
        feeds.toggle_stats()
    var worker = crew.by_visitor[name_]
    var visitor = stage.visitors[name_]
    check(worker.seeking and worker.chat==thread and visitor.actor.position.distance_to(stage.player.position)<1.85,"Question brings the right agent within talking distance")
    await pause(.55)
    await shot("waiting")
    var at: Vector2 = stage.camera.unproject_position(visitor.actor.global_position + Vector3.UP*.91)
    check(stage.pick(at)=="@"+name_,"Pip is directly selectable in the world")
    await hit(at)
    await pause(.55)
    check(game.mode=="pip_activity" and db.project().chat==thread,"Talking opens the original live question")
    if game.mode!="pip_activity":
        print("Unexpected game mode ",game.mode)
        jobs.stop_turn(key,job)
        return
    var details = chat.activity
    check(details.choices.size()==2 and details.submit.disabled,"Answer requires a deliberate choice")
    if not details.choices:
        jobs.stop_turn(key,job)
        return
    if filming: await pause(1.2)
    await click(details.choices[0])
    await pause(.92 if filming else .26)
    await shot("answer")
    check(not details.submit.disabled,"Can choose a color with the game pointer")
    await click(details.submit)
    game.close_all()
    deadline = Time.get_ticks_msec()+7500
    while Time.get_ticks_msec()<deadline and jobs.turn_id(key)==job and (not worker.badge.accept or not worker.badge.accept.is_visible_in_tree()):
        await process_frame
    var ready: bool = worker.badge.accept!=null and worker.badge.accept.is_visible_in_tree() and worker.badge.accept.text.is_empty() and worker.badge.accept.accessibility_name.ends_with("  Yes")
    check(ready,"The next question offers the affirmative answer in Pip's paws")
    if ready:
        await shot("confirm")
        await click(worker.badge.accept)
    deadline = Time.get_ticks_msec()+8000
    while jobs.turn_id(key)==job and Time.get_ticks_msec()<deadline: await pause(.075)
    var task: Dictionary = db.tasks[key].back()
    check(not jobs.turn_id(key) and task.state=="Done" and task.chat==thread and task.response=="Harbour blue for the ferry. I found the brief in sample.txt.","Codex ran the commands and received the answer on the original turn")
    if jobs.turn_id(key): jobs.stop_turn(key,job)
    check(not worker.seeking and not jobs.question_count(),"No further attention after answering")
    await pause(.35)
    await shot("result")
    await pause(1.92 if filming else 3.95)
    check(crew.for_corner(key)==name_ and jobs.has_update(key,thread),"Pip waits for review after the physical confirmation")
    await click(worker.badge)
    await pause(.55)
    check(game.mode=="codex" and not jobs.has_update(key,thread),"Opening the finished conversation acknowledges its reply")
    game.close_all()
    await pause(2.)
    check(not crew.for_corner(key) and stage.visitors.otter.actor.assignment=="","Finished worker goes back to island life")

func walk_for_answer(home: Vector2) -> void:
    # Exclude screenshot readbacks, model startup and prompts from frame timing.
    var stage = game.stage
    check(stage.footpath.go(Vector2(0,11.25)),"Walk away while Codex is waiting")
    var reached := false
    var turn_around := func():
        if game and game.service.question_count()==1: stage.footpath.go(home)
    create_timer(2.55).timeout.connect(turn_around,CONNECT_ONE_SHOT)
    await measure("pip_follow")
    check(samples.back().game_fps>0.,"Collect frames during a running task")
    reached = home.distance_to(db.player)<.43
    check(reached and game.service.question_count()==1,"Can walk a return route without losing the question")
    var until := Time.get_ticks_msec()+4200
    while stage.visitors.otter.actor.position.distance_to(stage.player.position)>1.76 and Time.get_ticks_msec()<until:
        await process_frame
