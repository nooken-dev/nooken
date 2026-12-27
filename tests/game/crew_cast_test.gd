extends "res://qa/fixtures/worker_fixture.gd"
## Feed the Linux crew registry structured events in a different order each time.
## The stage, job bindings, label placement and assignment gestures are live.

const CAST := {"codex":"fox", "opencode":"red_panda", "t3":"rabbit", "claude":"puffin"}
const Rules := preload("res://world/character_rules.gd")

class Preview:
    var token := ""
    var serial := 1
    var page := Image.create_empty(160,90,false,Image.FORMAT_RGBA8)

    func desktop_agent_preview(id: String, previous: int) -> Array:
        if token!=id: return []
        if previous==serial: return [serial]
        return [serial,page.get_width(),page.get_height(),page.get_data()]

class ParentNavigation:
    extends Node
    var feeds = self
    var monitors = self
    var workspace = self
    var nested := true
    var mode := ""
    var busy := false
    var accepts := true
    var requested := []
    var opened := []
    var toasts := []

    func select_agent(token: String, session: String) -> bool:
        requested.append([token,session])
        return accepts

    func attach(token: String, _slot: int, _solo: bool) -> bool:
        opened.append(token)
        return true

    func is_focused() -> bool:
        return false

    func toast(message: String, _glyph: String) -> void:
        toasts.append(message)

func preview(client: Dictionary, work) -> void:
    var guest: Dictionary = stage.visitors[work.name]
    guest.passing.place(stage,guest,Vector2(-2.3,9.7))
    guest.actor.rotation.y = -PI*.75
    var feeds = game.feeds
    var native = feeds.native
    var frames := Preview.new()
    feeds.native = frames
    client.agent_activity = {"serial":2,"activity":"think"}
    frames.token = "unrelated"
    crew._native_events([client],[])
    for frame in 19: crew.advance(.065)
    check(not work.props.unfolded and work.status()=="think","Another T3 window cannot supply this rabbit's preview")
    # Poll again without changing the activity serial. Keep the native calls
    # synchronous so a game frame never sees a simulated desktop.
    frames.token = client.token
    feeds._previews[client.token].next = 0
    for frame in 27:
        crew.advance(.065)
        stage.tick(.065,Vector2.ZERO,false)
    crew.render()
    var page: Texture2D = work.props._feed
    check(page and work.props.screen.visible and work.props.seated and guest.actor.assignment=="browse"
        and work.badge._action.text=="Browsing" and work.live=="think",
        "A controlled T3 preview interrupts Thinking without a new activity event")
    frames.page = Image.create_empty(90,160,false,Image.FORMAT_RGBA8)
    frames.serial += 1
    feeds._previews[client.token].next = 0
    crew.external(client,"command")
    crew.advance(.065)
    check(work.props._feed and work.props._feed!=page and work.props._feed.get_size()==Vector2(90,160)
        and work.props.seated,"A resized guest replaces the page without restarting the chair")
    frames.token = ""
    feeds._previews[client.token].next = 0
    for frame in 12: crew.advance(.065)
    check(not work.props.unfolded and not work.props._feed and work.action=="command",
        "Closing the guest resumes the latest activity without a new tool report")
    frames.token = client.token
    feeds._previews[client.token].next = 0
    for frame in 24: crew.advance(.065)
    check(work.props.seated,"A new preview can reopen the seat")
    var start: Vector2 = db.player
    var heading: float = db.heading
    stage.arrive(db.area,Vector2(0.,10.2),heading)
    crew._follow(work,true)
    guest.passing.place(stage,guest,Vector2(-1.94,10.2))
    guest.actor.rotation.y = PI*.5
    for frame in 27:
        crew.advance(.065)
        stage.tick(.065,Vector2.ZERO,false)
    check(work.props.seated and work.props._feed,"A follower can show its live browser while you stop")
    stage.arrive(db.area,Vector2(0.,13.25),heading)
    for frame in 15: crew.advance(.065)
    check(not work.props.unfolded and not work.props._feed,"The follower packs its screen when you move away")
    crew._follow(work,false)
    stage.arrive(db.area,start,heading)
    crew.external(client,"question")
    for frame in 12: crew.advance(.065)
    check(work.seeking and not work.props.unfolded,"A pending question takes priority over the preview")
    crew.external(client,"done")
    for frame in 12: crew.advance(.065)
    check(not work.props.unfolded and work.status()=="done","An ended run cannot keep projecting a page")
    feeds.native = native
    feeds._previews.erase(client.token)
    crew.external(client,"search")

func wardrobe() -> void:
    var records := [
        {"id":"1","model":"gpt-6.2-sol","harness":"codex"},
        {"id":"2","model":"gpt-6.3-astra","harness":"codex","parent":"1"},
        {"id":"3","model":"gpt-6.3-astra","harness":"codex","parent":"1"},
        {"id":"4","model":"anthropic/claude-sonnet-4-6","harness":"claude"},
        {"id":"5","model":"gpt-6.2-sol","harness":"opencode"},
        {"id":"6"},
        {"id":"7","model":"gpt-6.3-astra","harness":"codex"}]
    for record: Dictionary in records:
        record.merge({"serial":1,"activity":"search"})
    var client := {"token":"wardrobe","kind":"t3","state":"live","instance":0,
        "agent_activity":{"workers":records},"computer":game.monitors.workspace.computer}
    crew._native_events([client],[])
    for frame in 19: crew.advance(.065)
    var looks := {}
    for record: Dictionary in records:
        var worker = crew.workers.get("app:wardrobe:"+record.id)
        if not worker or not stage.visitors.has(worker.name):
            check(false,"Each wardrobe has a visitor")
            return
        var actor = stage.visitors[worker.name].actor
        var look := [actor.kind,actor.agent_palette,actor.agent_accessory]
        check(not look in looks.values(),"Every member of the mixed crew has a distinct appearance")
        looks[record.id] = look
    check(looks["1"][0]=="fox" and looks["4"][0]=="puffin" and looks["6"][0]=="rabbit",
        "Model families and the unknown-model T3 default have recognizable silhouettes")
    check(looks["2"][0]=="owl" and looks["3"][0]=="axolotl" and looks["2"][2]>0 and looks["3"][2]>0,
        "Astra siblings appear as a compass owl and a radio axolotl with distinct accessories")
    check(looks["7"] == ["bramble",-1,0],"The T3 Astra lead arrives as Bramble in the original coat")
    check(looks["1"][1]!=looks["5"][1] and looks["1"][2]!=looks["5"][2],
        "Two harnesses using the same model have different clothes and accessories")
    var late = crew.workers["app:wardrobe:6"]
    var stable = stage.visitors[late.name].actor
    records[5].merge({"model":"gemini-3-pro","harness":"opencode"})
    records.reverse()
    crew._native_events([client],[])
    check(late.model_id=="gemini-3-pro" and late.harness=="opencode" and late.live=="search"
        and stage.visitors[late.name].actor==stable and stable.kind==looks["6"][0],
        "A metadata-only update dresses the same live visitor")
    late.badge.refresh(late,crew._title(late),crew._chat_title(late),false)
    check("gemini-3-pro" in late.badge.tooltip_text and "OpenCode" in late.badge.tooltip_text,
        "The visitor tooltip identifies the model and harness")
    var first = crew.workers["app:wardrobe:1"]
    var actor = stage.visitors[first.name].actor
    check([actor.kind,actor.agent_palette,actor.agent_accessory]==looks["1"],
        "Reordering the snapshot leaves other visitors' wardrobes alone")
    crew._native_events([],[])
    for frame in 19: crew.advance(.065)

func helper_lifecycle() -> void:
    var root_record := {"id":"1","serial":1,"activity":"think"}
    var child_record := {"id":"2","serial":1,"activity":"read","subagent":true}
    var client := {"token":"helper-lifecycle","kind":"t3","state":"live","instance":0,
        "agent_activity":{"workers":[root_record,child_record]},"computer":game.monitors.workspace.computer}
    crew._native_events([client],[])
    for frame in 19: crew.advance(.065)
    var parent = crew.workers["app:helper-lifecycle:1"]
    var child = crew.workers["app:helper-lifecycle:2"]
    check(not parent.is_helper() and child.is_helper() and not child.parent_session and child.name,
        "A native subagent is recognized before its parent appears in the roster")
    child.follow_player = true
    child_record.merge({"serial":2,"activity":"done"},true)
    root_record.merge({"serial":2,"activity":"done"},true)
    crew._native_events([client],[])
    crew.advance(.065,false)
    check(not crew.workers.has(child.identity) and not stage.visitors.has(child.name) and parent.live=="done",
        "A finished helper leaves during focus mode even if it was following, and the root reply waits")
    crew._native_events([client],[])
    check(not crew.workers.has(child.identity),"A repeated terminal snapshot cannot bring the helper back")
    child_record.merge({"serial":3,"activity":"search"},true)
    crew._native_events([client],[])
    check(crew.workers.has(child.identity),"New work can bring the same managed subagent back")
    crew._native_events([],[])
    for frame in 19: crew.advance(.065)

func configured_cast() -> void:
    var astra := "gpt-6.3-astra"
    var mimo := "xiaomi-token-plan-cn/mimo-v2.6-pro"
    db.settings[Rules.KEY] = [
        {"app":"t3","model":astra,"characters":["fox","owl"]},
        {"app":"t3","model":mimo,"runtime":"opencode","characters":["rabbit"]},
        {"app":"t3","model":mimo,"characters":["otter"]},
        {"app":"t3","runtime":"opencode","characters":["red_panda"]},
        {"app":"t3","characters":["puffin"]},
        {"app":"opencode","model":mimo,"characters":["axolotl"]},
    ]
    var records := [
        {"id":"1","model":astra,"harness":"codex"},
        {"id":"2","model":astra,"harness":"opencode","parent":"1"},
        {"id":"3","model":astra,"harness":"codex"},
        {"id":"4","model":mimo,"harness":"opencode"},
        {"id":"5","model":mimo,"harness":"codex"},
        {"id":"6","harness":"opencode"},
        {"id":"7"},
    ]
    for record: Dictionary in records: record.merge({"activity":"search","serial":1})
    var t3 := {"token":"cast-t3","kind":"t3","state":"live","instance":0,
        "agent_activity":{"workers":records},"computer":game.monitors.workspace.computer}
    var opencode := {"token":"cast-opencode","kind":"opencode","state":"live","instance":0,
        "agent_activity":{"workers":[{"id":"1","model":mimo,"harness":"opencode","activity":"search","serial":1}]},
        "computer":game.monitors.workspace.computer}
    crew._native_events([t3,opencode],[])
    for frame in 19: crew.advance(.065)
    var cast := []
    for i in range(1,8): cast.append(crew.workers["app:cast-t3:%d" % i].model)
    check(cast[0] in ["fox","owl"] and cast[1] in ["fox","owl"] and cast[0]!=cast[1] and cast[2] in ["fox","owl"],
        "New arrivals pick within the rule, prefer available animals and can reuse a full pool")
    check(cast.slice(3) == ["rabbit","otter","red_panda","puffin"] and crew.workers["app:cast-opencode:1"].model == "axolotl",
        "Specific model and runtime rules take priority, with separate assignments for each host app")
    var first = crew.workers["app:cast-t3:1"]
    var actor = stage.visitors[first.name].actor
    db.settings[Rules.KEY][0].characters = ["bramble"]
    records[0].model = mimo
    records.append({"id":"8","model":astra,"harness":"codex","activity":"search","serial":1})
    crew._native_events([t3,opencode],[])
    for frame in 19: crew.advance(.065)
    check(stage.visitors[first.name].actor == actor and actor.kind == cast[0]
        and crew.workers["app:cast-t3:8"].model == "bramble","Rule edits apply to new arrivals and preserve live visitors")
    game.open("worker_menu",{"visitor":first.name,"job":first.job,"at":Vector2.ZERO})
    var action := game.ui.overlay.find_child("AgentAssignCharacter",true,false) as Button
    if action: action.pressed.emit()
    var field := game.ui.overlay.find_child("CharacterModel",true,false) as OptionButton
    check(game.mode == "settings" and game.args.category == "agents" and field and field.get_selected_metadata() == mimo,
        "A worker’s menu opens its app and reported model in the character editor")
    game.close_all()
    db.settings.erase(Rules.KEY)
    crew._native_events([],[])
    for frame in 19: crew.advance(.065)

func parent_shortcut() -> void:
    var root_record := {"id":"1","serial":1,"activity":"think"}
    var other_record := {"id":"2","serial":1,"activity":"think","selected":true}
    var child_record := {"id":"3","serial":1,"activity":"question","parent":"1","title":"/root/workspace_media"}
    var unknown_record := {"id":"4","serial":1,"activity":"think","subagent":true}
    var records := [root_record,other_record,child_record,unknown_record]
    var token := "parent-shortcut"
    var client := {"token":token,"kind":"t3","state":"live","instance":0,
        "agent_activity":{"workers":records},"computer":game.monitors.workspace.computer}
    crew._native_events([client],[])
    for frame in 19: crew.advance(.065)
    var child = crew.workers["app:parent-shortcut:3"]
    var unknown = crew.workers["app:parent-shortcut:4"]
    var navigation := ParentNavigation.new()
    var processing: bool = game.is_processing()
    var polling: bool = game.feeds.is_processing()
    game.set_process(false)
    game.feeds.set_process(false)
    crew.app = navigation

    child.badge.refresh(child,crew._title(child),crew._chat_title(child),true,crew._can_open(child))
    check(child.badge._title.text=="Subagent 3 · /root/workspace_media" and child.badge._title.get_parent().get_child_count()==2,
        "The helper's role stays in front of its title in the two-line bubble")
    unknown.badge.refresh(unknown,crew._title(unknown),crew._chat_title(unknown),true,crew._can_open(unknown))
    crew.open(unknown.name)
    check(unknown.badge._title.text=="Subagent 4" and unknown.badge.disabled and not unknown.badge._talk_key.visible
        and navigation.requested.is_empty() and navigation.opened.is_empty(),"A helper without a parent has an informational bubble")

    crew.open(child.name)
    crew._sessions(client,records)
    await process_frame
    check(navigation.requested==[[token,"1"]] and navigation.opened.is_empty(),
        "The child requests its own parent and waits while an unrelated chat is selected")
    other_record.selected = false
    root_record.selected = true
    crew._sessions(client,records)
    await process_frame
    check(navigation.opened==[token],"Only confirmation of the parent opens the app")
    check(child.wants_attention(),"Opening the parent leaves a helper's unanswered request active")

    navigation.accepts = false
    navigation.opened.clear()
    crew.open(child.name)
    check(navigation.opened.is_empty() and navigation.toasts==["Parent conversation unavailable."],
        "A rejected parent shortcut leaves the island in view")
    crew.app = game
    game.feeds.set_process(polling)
    game.set_process(processing)
    navigation.free()
    crew._native_events([],[])
    for frame in 19: crew.advance(.065)

func exercise():
    await setup_workers()
    crew = game.modules.crew
    wardrobe()
    configured_cast()
    helper_lifecycle()
    await parent_shortcut()
    var clients := []
    var seen := {}
    for kind in ["t3","codex","opencode","codex","claude"]:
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
        if kind=="t3": preview(info,work)
        if seen.has(kind):
            check(seen[kind].id != id and seen[kind].style != actor.style and work.outfit == info.instance,
                "The second Codex instance keeps its own visitor and trim")
            check(work.source == seen[kind].source, "Both visitors use the same unnumbered app name as the dock")
        seen[kind] = {"id":id, "style":actor.style, "source":work.source}
    check(not stage.visitors.otter.has("work"), "An external app never borrows Pip")
    var opencode: Dictionary = clients[2]
    var companion = crew.by_visitor[crew.for_app(opencode.token)]
    crew._follow(companion,true)
    check(crew.external(opencode,"idle",true) and companion.live=="ready" and companion.follows_player()
        and not companion.dismissed and crew.for_app(opencode.token)==companion.name,
        "An idle OpenCode window keeps its chosen companion")
    check(crew.by_visitor.values().filter(func(w):return w.follows_player()).size()==1,
        "Following only applies to the selected conversation")
    crew._follow(companion,false)
    var first: Dictionary = clients.pop_front()
    var rabbit: String = crew.for_app(first.token)
    crew._follow(crew.by_visitor[rabbit],true)
    crew._native_events(clients,[first])
    check(crew.for_app(first.token)==rabbit, "Detaching preserves the same actor")
    crew._native_events(clients,[])
    for frame in 19: crew.advance(.065)
    check(not stage.visitors.has(rabbit) and not crew.for_app(first.token), "Closing removes just that helper, even while following")
    for client in clients:
        var id: String = crew.for_app(client.token)
        var actor = stage.visitors[id].actor
        check(actor.kind==CAST[client.kind], "Other jobs retain their identities")
        check(crew.external(client,"idle",true), "Idle releases the right job")
    for frame in 19: crew.advance(.065)
    check(crew.by_visitor.is_empty(), "All app visitors have left")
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
