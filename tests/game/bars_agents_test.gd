extends "res://qa/bars_free_layout_qa.gd"
## The bar HUD's Agents card with agents that run in their own app: their live
## activity decides what it says. Needs the Clearline skin: SKIN_ZIP=<zip>.
const TOKEN := "bars-agents-t3"
var records := [{"id":"1","serial":1,"activity":"command","title":"Tidy the README"},
    {"id":"2","serial":1,"activity":"think","title":"Plan the harbour map"}]


func report(at: int, activity: String) -> void:
    records[at].merge({"serial":int(records[at].serial) + 1,"activity":activity}, true)
    send()


func send() -> void:
    game.modules.crew._native_events([{"token":TOKEN,"kind":"t3","state":"live","instance":0,
        "computer":game.monitors.workspace.computer if game.monitors.workspace else "","agent_activity":{"workers":records}}], [])


func row(session: String) -> Dictionary:
    for entry: Dictionary in bars._agent_rows():
        if entry.title.ends_with("#" + session): return entry
    return {}


## Every word on the card, as the player reads it.
func words() -> String:
    if not is_instance_valid(bars._agents) or bars._agents.is_queued_for_deletion(): return ""
    return " | ".join(bars._agents.find_children("*", "Label", true, false).map(func(l): return l.text))


func exercise():
    await _size_window()
    await boot()
    game.force_input = true
    await _skin()
    check(bars.enabled, "The bar HUD is on")
    if not bars.enabled:
        await done()
        return
    check(not words(), "No Agents card while nobody works")
    step("Two T3 Code threads start")
    send()
    await create_timer(4.).timeout
    check(row("1").get("state") == "run" and row("2").get("state") == "run", "Both threads count as working " + str(bars._agent_rows()))
    check(words().contains("2 working") and words().contains("Running a command") and words().count("Working") == 2,
        "The card appears by itself and says so: " + words())
    await capture("bars-agents-working")
    step("A thread changes tool")
    var card: Control = bars._agents
    report(0, "edit")
    await create_timer(1.6).timeout
    check(is_instance_valid(card) and bars._agents == card and words().contains("Editing files"),
        "Its line changes in place, without rebuilding the card")
    step("One finishes, then asks, then both finish")
    report(1, "done")
    await create_timer(1.6).timeout
    check(row("2").get("state") == "done" and words().contains("1 working") and words().contains("Done"), "A finished thread says Done: " + words())
    await capture("bars-agents-one-done")
    report(1, "question")
    await create_timer(1.6).timeout
    check(row("2").get("state") == "ask" and words().contains("Needs you"), "A thread that asks needs you: " + words())
    report(0, "done")
    report(1, "done")
    await create_timer(3.).timeout
    check(words().contains("Done") and not words().contains("working"), "The card stays a moment after the last one finishes: " + words())
    await create_timer(11.).timeout
    check(not words(), "Then the card leaves by itself")
    await done()
