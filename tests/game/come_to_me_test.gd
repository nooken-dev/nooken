extends "res://qa/ui_test.gd"
## Settings › Agents › Come and find me: which agent moments bring a worker over,
## and that those visits wait while the player is in Flat desktop.
const Runner := preload("res://world/worker_walk.gd")
const ComeToMe := preload("res://world/come_to_me.gd")
const TOKEN := "come-to-me-t3"
var crew


func report(serial: int, activity: String) -> void:
    crew._native_events([{"token":TOKEN,"kind":"t3","state":"live","instance":0,
        "computer":game.monitors.workspace.computer if game.monitors.workspace else "",
        "agent_activity":{"workers":[{"id":"1","serial":serial,"activity":activity,"title":"Tidy the ferry notes"}]}}], [])


func distance(who: String) -> float:
    var at: Vector3 = game.stage.visitors[who].actor.position
    return Vector2(at.x, at.z).distance_to(db.player)


func exercise():
    rules()
    await boot()
    game.force_input = true
    crew = game.modules.crew
    await settings_rows()
    await finished_visit()
    await done()


## Pure rules, without the island.
func rules() -> void:
    check(ComeToMe.read({}) == ComeToMe.DEFAULTS, "Defaults: question and fails on, finishes and starts off")
    var saved := {}
    check(ComeToMe.store(saved, "finishes", true) and saved.come_to_me.finishes == true, "A choice is stored in the profile")
    var probe = Runner.new()
    var was: Dictionary = Runner.come_to_me
    Runner.come_to_me = ComeToMe.DEFAULTS.duplicate()
    Runner.hold_visits = false
    probe.push("think")
    check(not probe.wants_attention(), "A working agent stays at work by default")
    probe.push("question", true)
    check(probe.wants_attention(), "A question still brings the agent over")
    probe.push("done")
    check(not probe.wants_attention(), "Finishing stays quiet while Finishes is off")
    Runner.come_to_me.finishes = true
    check(probe.wants_attention(), "Finishing brings the result over when Finishes is on")
    Runner.hold_visits = true
    check(not probe.wants_attention(), "A finished visit waits while the player is in Flat desktop")
    Runner.hold_visits = false
    probe.quiet_until = Time.get_ticks_msec() + 60000
    check(not probe.wants_attention(), "Quiet for now is respected")
    probe.quiet_until = 0
    probe.dismissed = true
    check(not probe.wants_attention(), "A dismissed agent never comes over")
    probe.push("failed")
    check(probe.wants_attention(), "A failure comes to show what went wrong")
    probe.visited = true
    check(not probe.wants_attention(), "Once seen, the failure visit ends")
    Runner.come_to_me.starts = true
    probe.push("ready")
    probe.push("start")
    check(probe.wants_attention(), "Starts on: picking up a task brings a short visit")
    probe.push("search")
    check(probe.wants_attention(), "Progress within the task keeps the same visit")
    Runner.come_to_me = was
    Runner.hold_visits = false


func settings_rows() -> void:
    game.open("settings", {"category": "agents"})
    await create_timer(.6).timeout
    var section: Control = game.ui.overlay.find_child("ComeToMe", true, false)
    check(section != null and section.is_visible_in_tree(), "Settings › Agents shows Come and find me")
    var finishes: Control = game.ui.overlay.find_child("ComeToMe_finishes", true, false)
    var toggle: Button = null
    if finishes:
        for b: Button in finishes.find_children("*", "Button", true, false): toggle = b
    check(toggle != null and toggle.text == "Off", "Finishes starts off")
    if toggle:
        toggle.pressed.emit()
        await create_timer(.1).timeout
        check(toggle.text == "On" and ComeToMe.read(db.settings).finishes, "Turning Finishes on saves the choice")
    game.close_all()
    await create_timer(.7).timeout
    check(Runner.come_to_me.finishes, "Workers pick up the new choice within a second")


## A thread finishes while the player stands away from it: the worker walks over.
func finished_visit() -> void:
    report(1, "search")
    await create_timer(4.).timeout
    var work = crew.workers.get("app:%s:1" % TOKEN)
    check(work != null and crew.by_visitor.get(work.name) == work, "A worker takes the task")
    if not work or crew.by_visitor.get(work.name) != work: return
    var worker: String = work.name
    game.stage.arrive("bay", Vector2(.16, 10.25), 0.)
    await create_timer(1.).timeout
    var start := distance(worker)
    game.work_focus.active = true
    report(2, "done")
    await create_timer(1.2).timeout
    check(work.live == "done" and not work.seeking, "While in Flat desktop the finished worker waits")
    game.work_focus.active = false
    await create_timer(2.4).timeout
    if DisplayServer.get_name() != "headless": await capture("come-to-me")
    var now := distance(worker)
    check(work.seeking and now < start - .5, "Back on the island, the finished worker walks over (%.2f → %.2f m)" % [start, now])
    await create_timer(5.).timeout
    check(work.visited or distance(worker) < 2.2, "The worker reaches the player")
