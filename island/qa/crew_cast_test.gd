extends "res://qa/agent_world_test.gd"
## Feed the Linux crew registry structured events in a different order each time.
## The stage, job bindings, label placement and assignment gestures are live.

const CAST := {"codex":"fox", "opencode":"red_panda", "t3":"rabbit"}

func exercise():
    await setup_workers()
    crew = game.modules.crew
    var clients := []
    var seen := {}
    for kind in ["t3","codex","opencode","codex"]:
        var ticket: String = kind + str(clients.size())
        var info := {"token":ticket,"kind":kind,"state":"live","instance":int(seen.has(kind)),
            "agent_activity":{"serial":1,"activity":"search"},"computer":game.monitors.workspace.computer}
        clients.append(info)
        crew._native_events(clients,[])
        for frame in 19: crew.advance(.065)
        var id: String = crew.for_app(ticket)
        check(not id.is_empty() and id!="otter", "Dedicated visitor for " + ticket)
        var actor = stage.visitors[id].actor
        check(actor.kind==CAST[kind] and actor.assignment=="search", "Model and assignment for " + ticket)
        var work = crew.by_visitor[id]
        check(work.token==ticket and work.source==crew.Apps.name_of(info), "Window label and ownership")
        if seen.has(kind):
            check(seen[kind]!=actor.style and work.source.ends_with(" 2"), "Second Codex instance gets distinct trim and number")
        seen[kind] = actor.style
    check(not stage.visitors.otter.has("work"), "An external app never borrows Pip")
    await launch("studio","Read the brief")
    check(crew.for_corner("studio")=="otter", "Pip still accepts a chat alongside the apps")
    streams.reply(1,{"response":"Complete."},"done")
    flush()
    var first: Dictionary = clients.pop_front()
    var rabbit: String = crew.for_app(first.token)
    crew._native_events(clients,[first])
    check(crew.for_app(first.token)==rabbit, "Detaching preserves the same actor")
    crew._native_events(clients,[])
    for frame in 19: crew.advance(.065)
    check(not stage.visitors.has(rabbit) and not crew.for_app(first.token), "Closing removes just that helper")
    for client in clients:
        var id: String = crew.for_app(client.token)
        var actor = stage.visitors[id].actor
        check(actor.kind==CAST[client.kind], "Other jobs retain their identities")
        check(crew.external(client,"idle",true), "Idle releases the right job")
    for frame in 19: crew.advance(.065)
    check(crew.by_visitor.keys()==["otter"], "Only Pip remains")
    check(crew.external(first,"read",true), "Fresh explicit report")
    crew.advance(.02)
    var again: String = crew.for_app(first.token)
    check(again!=rabbit and stage.visitors[again].actor.kind=="rabbit", "T3 stays a rabbit on the next task")
    check(crew.external(first,"question",true),"A T3 question can follow the player")
    stage.arrive("cottage",stage.entrance("cottage"),PI)
    for frame in 46: crew.advance(.065)
    check(door_button()!=null and not stage.visitors[again].actor.visible,"T3 waits at the front door")
    if door_button():
        check(crew._door.notice.caller.kind=="rabbit","The visiting agent appears in the peephole")
        door_button().pressed.emit()
        for frame in 10: crew.advance(.065)
        check(stage.visitors[again].actor.visible and crew.needs_attention(first.token),"Letting T3 in leaves the task unanswered")
    crew.external(first,"idle",true)
    await done()
