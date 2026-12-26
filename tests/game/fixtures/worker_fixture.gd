extends "res://qa/ui_test.gd"
## Synthetic desktop app reports keep the island animation and input live.
var crew
var stage
var worker: String
var clients: Array[Dictionary] = []

func advance(seconds: float):
    await create_timer(seconds).timeout
    await process_frame
    await process_frame

func photo(tag: String):
    if DisplayServer.get_name() != "headless":
        await capture("worker_" + str(root.size.x) + "_" + tag)

func setup_workers():
    await boot()
    game.force_input = true
    stage = game.stage
    crew = game.modules.crew

func launch(corner: String) -> String:
    game.open_project(corner)
    var owner: String = ""
    for item: Dictionary in db.objects.values():
        if game.feeds.nested and item.kind == "computer" and item.get("project") == corner:
            owner = computer_profile(item.id)
            break
    var info := {"token":"fixture-worker-" + str(clients.size() + 1), "kind":"t3",
        "state":"live", "instance":0, "computer":owner}
    clients.append(info)
    # Native desktops track the approved window through its screen binding.
    if not game.feeds.nested: game.feeds.clients[clients.size() - 1] = info
    if clients.size() == 1:
        game.feeds.agent_snapshot.disconnect(crew._native_events)
        game.feeds.desktop_command_override = func(action, _slot, _argument):
            return {"windows":clients} if action == "list" else null
    db.settings.agent_characters = [{"app":"t3", "characters":["otter"]}]
    crew.external(info,"think",true)
    await advance(.12)
    return crew.for_app(info.token)

func report(slot: int, activity: String, browser := ""):
    crew.external(clients[slot - 1],activity,true,browser)

func close_worker(slot: int):
    if not game.feeds.nested: game.feeds.clients.erase(slot - 1)
    crew._forget(clients[slot - 1].token,"")

func ask_worker(slot: int, prompt: String) -> String:
    return crew.confirm(clients[slot - 1],prompt,"").get("request","")

func answer_state(slot: int, request: String) -> String:
    return crew.confirm(clients[slot - 1],"",request).get("state","")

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
