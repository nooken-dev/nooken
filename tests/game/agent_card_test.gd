extends "res://qa/bars_free_layout_qa.gd"
## The bar HUD's agent card for a finished visitor. Right-click opens the card and
## each action, pressed as a real button, takes effect: Follow me, Stop following,
## Settle, Resume, Snooze, Assign character, Archive and Talk. The visitors come
## from replayed app activity, so no agent app or account is needed.
## Needs the Clearline skin: SKIN_ZIP=<zip>. Run headless or rendered.
const TOKEN := "agent-card-t3"
var crew
var work
var worker := ""
var records := [{"id":"1","serial":1,"activity":"search","title":"Tidy the ferry notes"},
    {"id":"2","serial":1,"activity":"think","title":"Check the lighthouse repairs"}]


func send() -> void:
    crew._native_events([{"token":TOKEN,"kind":"t3","state":"live","instance":0,
        "computer":game.monitors.workspace.computer if game.monitors.workspace else "","agent_activity":{"workers":records}}], [])


func _visitor(session: String):
    var visitor = crew.workers.get("app:%s:%s" % [TOKEN, session])
    return visitor if visitor and crew.by_visitor.get(visitor.name) == visitor else null


func exercise():
    if DisplayServer.get_name() != "headless": await _size_window()
    await boot()
    game.force_input = true
    await _skin()
    check(bars.enabled, "The bar HUD is on")
    crew = game.modules.crew
    send()
    await create_timer(4.).timeout
    var first = _visitor("1")
    var second = _visitor("2")
    check(first != null and second != null, "A visitor arrives for each thread")
    if first and second:
        for record: Dictionary in records: record.merge({"serial":2,"activity":"done"}, true)
        send()
        await create_timer(1.).timeout
        check(first.live == "done" and second.live == "done" and _visitor("1") == first and _visitor("2") == second,
            "Both threads finish and stay as Done visitors")
        _use(first)
        await _actions()
        _use(second)
        await _archive()
    await done()


func _use(visitor) -> void:
    work = visitor
    worker = visitor.name


## Open the card the way a right-click does, and return the named button.
func _card(button: String) -> BaseButton:
    game.close_all()
    await create_timer(.15).timeout
    var at: Vector2 = work.badge.get_global_rect().get_center() if is_instance_valid(work.badge) else root.size * .5
    check(crew.options(worker, at), "Right-click opens the options for " + button)
    await create_timer(.2).timeout
    var card: Control = game.ui.overlay.find_child("AgentMenu", true, false)
    check(game.mode == "worker_menu" and card != null and card.is_visible_in_tree(), "The bar card shows for " + button)
    if not card: return null
    var found: BaseButton = card.find_child("Agent" + button, true, false)
    if found and not found.is_visible_in_tree():
        var more: BaseButton = card.find_child("AgentMore", true, false)
        if more:
            await click(more)
            await create_timer(.1).timeout
    check(found != null and found.is_visible_in_tree(), "The card offers Agent" + button)
    return found


func _press(button: String) -> bool:
    var found := await _card(button)
    if not found: return false
    if button == "Settle": await capture("agent-card")
    await click(found)
    await create_timer(.3).timeout
    return true


func _actions() -> void:
    if await _press("Follow"):
        check(work.follow_player and game.mode != "worker_menu", "Follow me makes the visitor follow and closes the card")
    if await _press("StopFollowing"):
        check(not work.follow_player, "Stop following returns the visitor to its usual activity")
    if await _press("Settle"):
        check(work.aside and work.snooze_until == 0 and game.mode != "worker_menu", "Settle walks aside until called")
    if await _press("Resume"):
        check(not work.aside, "Resume brings the visitor back")
    if await _press("Snooze"):
        check(work.aside and work.snooze_until > Time.get_ticks_msec() + 590000, "Snooze rests the visitor for ten minutes")
    if await _press("AssignCharacter"):
        check(game.mode == "settings" and game.args.get("category") == "agents", "Assign character opens Settings › Agents")
    if await _press("Open"):
        check(game.mode != "worker_menu", "Talk leaves the card for the conversation")
    game.close_all()


func _archive() -> void:
    if await _press("Archive"):
        check(work.dismissed, "Archive dismisses the finished visit")
        await create_timer(2.).timeout
        check(not crew.by_visitor.has(worker) or work.passage != null, "The archived visitor leaves the island")
