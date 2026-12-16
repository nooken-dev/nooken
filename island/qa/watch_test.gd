extends "res://qa/managed_windows.gd"
## An isolated island and live machine readings. Never load a player's save.
const Readings = preload("res://devices/watch_readings.gd")
const Actions = preload("res://desktop/agent_game.gd")


func test_readings() -> void:
    var r := Readings.new()
    r.read({"serial":1,"cpu_percent":null,"disk_available_bytes":8,"disk_total_bytes":0},10)
    check(r.levels == Vector3.ONE * -1. and r.value(0) == "—","Unknown and unavailable readings aren’t shown as zero")
    var packet := {"serial":2,"memory_total_bytes":1000,"memory_available_bytes":300,
        "cpu_percent":31.5,"disk_total_bytes":2048,"disk_available_bytes":512}
    r.read(packet,1010)
    check(r.levels.is_equal_approx(Vector3(.315,.7,.25)) and r.value(2) == "512 B","CPU, memory used and free disk use the right units")
    check(not r.read(packet,1050) and r.history.size() == 2,"Native samples are plotted only once")
    for i in 100:
        packet.serial += 1
        r.read(packet,2010+1000*i)
    check(r.history.size() <= 61,"Minute history is bounded")
    packet.serial += 1
    r.read(packet,400000)
    check(r.history.size() == 1,"Pauses leave no invented trend")


func wrist_detail(device: Node3D) -> void:
    var camera := Camera3D.new()
    root.add_child(camera)
    camera.near = .012
    camera.fov = 54.
    camera.make_current()
    for i in 5:
        camera.global_position = device.to_global(Vector3(-.172, .009, .007))
        camera.look_at(device.to_global(Vector3(-.062,0.,0.)),device.global_basis.y)
        await process_frame
    await shot("wrist")
    game.stage.camera.make_current()
    camera.queue_free()


func run_desks():
    test_readings()
    var watch = game.modules.watch
    var actor = game.stage.player
    check(watch.supported and not watch.worn and watch._timer.is_stopped(),"Unequipped watch has no background sampler")
    if not await tap_named(game.ui,"OpenWatch"): return
    await pause(2.4)
    check(watch.readings.serial >= 2 and watch.readings.levels.min_axis_index() >= 0 and
        watch.readings.levels[watch.readings.levels.min_axis_index()] >= 0., "Preview receives all three native readings")
    check(not actor.watch_equipped and not watch.worn,"Preview keeps current outfit")
    await shot("watch-face")
    if not await tap_named(game.ui,"WatchDisk"): return
    if not await tap_named(game.ui,"Band1"): return
    check(watch.band == 0,"Trying colors before wearing changes no saved settings")
    if not await tap_named(game.ui,"WearWatch"): return
    var device = actor._part.PuffinWatch
    check(actor.watch_equipped and device.is_visible_in_tree() and watch._clock.visible and not game.ui.clock.visible,"Wearing the watch equips the mesh and clock")
    check(db.prefs("settings").get("watch",false) and db.prefs("settings").get("watch_band") == 1,"Saved band and wear state")
    await shot("watch-hud")
    await keyboard(KEY_H)
    await pause(.65)
    check(game.mode == "watch" and game.stage.player_action == "watch","H raises the wrist")
    if not await tap_named(game.ui,"WatchMemory"): return
    await shot("watch-detail")
    await keyboard(KEY_H)
    await pause(.65)
    await wrist_detail(device)
    check(game.mode == "" and watch.worn,"H returns to the island")
    game.open("style")
    if not await tap_named(game.ui,"PreviewWatch"): return
    if not await tap_named(game.ui,"DiscardLook"): return
    check(watch.worn and actor.watch_equipped,"Cancelling a fitting preserves the watch")
    game.open("style")
    if not await tap_named(game.ui,"PreviewWatch"): return
    if not await tap_named(game.ui,"Wear"): return
    check(not watch.worn and watch._timer.is_stopped() and watch.readings.history.is_empty(),"Taking it off in Outfit stops and forgets samples")
    game.open("style")
    if not await tap_named(game.ui,"PreviewWatch"): return
    await shot("watch-fit")
    if not await tap_named(game.ui,"Wear"): return
    check(watch.worn and watch.band == 1,"Wardrobe puts the same watch back on")
    var result := Actions.call_tool(game,"puffin_set_outfit",{"watch":true,"watch_band":"Graphite"})
    check(not result.has("error") and watch.band == 3 and actor.watch_band == 3,"Outfit tool uses the same watch")
    var invalid := Actions.call_tool(game,"puffin_set_outfit",{"watch":false,"watch_band":"unknown"})
    check(invalid.has("error") and watch.worn,"Invalid choices do not change the outfit")
    game.open("settings")
    await pause(.3)
    await shot("settings")
    if not await tap_named(game.ui,"app_theme1"): return
    check(db.prefs("settings").get("app_theme") == "light","App theme persists independently of graphics and time")
    if not await tap_named(game.ui,"app_theme0"): return
    if not await tap_named(game.ui,"DoneSettings"): return
    space.launch("editor","shore")
    var ed := await ready_slot("editor","shore")
    if ed < 0: return
    await keyboard(KEY_H)
    await pause(.25)
    check(game.mode != "watch" and feeds.active == ed,"H stays in a native app")
    if not await tap_named(space,"DockWatch"): return
    await shot("watch-desk")
    check(feeds.active == ed and space.dock.menu != null,"Shelf glance keeps the working app focused")
    await keyboard(KEY_ESCAPE)
    await pause(.2)
    check(space.dock.menu == null and feeds.active == ed,"Esc dismisses the shelf glance")
    space.toggle_fullscreen(ed)
    await pause(.3)
    check(not space.dock.bar.is_visible_in_tree(),"Fullscreen has no watch overlay")
    space.toggle_fullscreen(ed)
    await pause(.35)
    if not await tap_named(space,"DockWatch"): return
    if not await tap_named(space,"WearWatch"): return
    check(not watch.worn and watch._timer.is_stopped() and feeds.active == ed,"Take off from the shelf without losing app focus")
    await keyboard(KEY_BACKSPACE)
