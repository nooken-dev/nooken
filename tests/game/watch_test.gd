extends "res://qa/managed_windows.gd"
## An isolated island and live machine readings. Never load a player's save.
const Readings = preload("res://plugins/bundled/watch/watch_readings.gd")
const WatchFace = preload("res://plugins/bundled/watch/watch_face.gd")
const Actions = preload("res://desktop/agent_game.gd")
const ID := "puffin.watch"


func test_readings() -> void:
    var r := Readings.new()
    r.read({"serial":1,"cpu_percent":null,"disk_available_bytes":8,"disk_total_bytes":0},10)
    check(r.levels == Vector3.ONE * -1. and r.value(0) == "—" and r.gpu_value() == "—" and
        r.hud_value("ram_available") == "—" and r.hud_memory_detail().is_empty(),
        "Unknown and unavailable readings aren’t shown as zero")
    var packet := {"serial":2,"memory_total_bytes":1000,"memory_available_bytes":300,
        "cpu_percent":31.5,"disk_total_bytes":2048,"disk_available_bytes":512,"gpu_percent":42.3,
        "gpu_temperature_c":63.7,"vram_bytes":1024,"vram_total_bytes":4096,"logical_cpus":16}
    r.read(packet,1010)
    check(r.levels.is_equal_approx(Vector3(.315,.7,.25)) and r.value(2) == "512 B" and r.gpu_value() == "42%",
        "CPU, memory used, free disk and GPU use the right units")
    check(r.hud_value("gpu_temperature") == "64 °C" and r.hud_value("vram") == "1.0 KiB" and
        r.hud_value("disk_used") == "75%" and r.hud_value("logical_cpus") == "16" and r.hud_level("vram") == .25,
        "Additional Watch metrics use the right units and ratios")
    check(r.hud_memory_detail() == "700 / 1000 B", "The HUD prints a shared memory unit once")
    check(not r.read(packet,1050) and r.history.size() == 2,"Native samples are plotted only once")
    packet.serial += 1
    packet.memory_available_bytes = 1536
    packet.memory_total_bytes = 2048
    r.read(packet, 1090)
    check(r.hud_memory_detail() == "512 B / 2 KiB", "The HUD keeps both units for mixed memory capacities")
    for i in 100:
        packet.serial += 1
        r.read(packet,2010+1000*i)
    check(r.history.size() <= 61,"Minute history is bounded")
    packet.serial += 1
    packet.gpu_percent = 101.
    packet.gpu_temperature_c = null
    packet.erase("vram_bytes")
    r.read(packet,400000)
    check(r.history.size() == 1 and r.gpu_value() == "—" and r.hud_value("gpu_temperature") == "—" and
        r.hud_value("vram") == "—", "Discard stale history and unavailable GPU readings")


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
    var watch = game.plugins.plugin(ID)
    check(watch != null,"The bundled Watch loads as a plugin")
    if not watch: return
    var actor = game.stage.player
    check(watch.supported and not watch.worn and watch._timer.is_stopped(),"Unequipped watch has no background sampler")
    game.open("devices")
    await pause(.3)
    var launch: Control = game.ui.find_child("DeviceWatch",true,false)
    if launch:
        var parent := launch.get_parent()
        while parent:
            if parent is ScrollContainer:
                parent.ensure_control_visible(launch)
                launch = parent
            parent = parent.get_parent()
    if not await tap_named(game.ui,"DeviceWatch"): return
    var settings := game.ui.find_child("DeviceSettings",true,false) as ScrollContainer
    check(game.mode == "devices" and settings and settings.find_child("WearWatch",true,false), "The Watch controls appear in Devices")
    settings.ensure_control_visible(settings.find_child("OpenDeviceWatch",true,false))
    if not await tap_named(game.ui,"OpenDeviceWatch"): return
    await pause(2.4)
    check(watch.readings.serial >= 2 and watch.readings.levels.min_axis_index() >= 0 and
        watch.readings.levels[watch.readings.levels.min_axis_index()] >= 0., "Preview receives all three native readings")
    check(not actor.get_accessory(ID) and not watch.worn,"Preview keeps current outfit")
    var face := game.ui.find_child("WatchFace", true, false) as WatchFace
    check(face and face._screen_color().get_luminance() < .3, "The dark Watch face uses dark glass")
    game.modules.options.set_theme_index(1)
    await pause(.28)
    check(face and face.is_visible_in_tree() and face._screen_color().get_luminance() > .75 and
        WatchFace.Art.foreground().get_luminance() < .4, "The open Watch updates to light glass and dark text")
    await shot("watch-face-light")
    game.modules.options.set_theme_index(0)
    await pause(.28)
    check(face and face._screen_color().get_luminance() < .3, "The same Watch face can return to dark appearance")
    await shot("watch-face")
    if not await tap_named(game.ui,"WatchDisk"): return
    if not await tap_named(game.ui,"Band1"): return
    check(watch.band == 0,"Trying colors before wearing changes no saved settings")
    if not await tap_named(game.ui,"WearWatch"): return
    if game.mode == "devices":
        await keyboard(KEY_ESCAPE)
        await pause(.3)
    var device: Node3D = actor.get_accessory(ID)
    check(device and device.is_visible_in_tree() and watch._widget.visible and game.ui.clock.visible
        and watch._widget.size.x == game.ui.clock.size.x, "Wear the watch alongside the full-width island clock")
    check(db.prefs("settings").get("watch",false) and db.prefs("settings").get("watch_band") == 1,"Saved band and wear state")
    await shot("watch-hud")
    await keyboard(KEY_H)
    await pause(.65)
    check(game.mode == "watch" and game.stage.player_action == "inspect_wrist","H raises the wrist")
    if not await tap_named(game.ui,"WatchMemory"): return
    await shot("watch-detail")
    await keyboard(KEY_H)
    await pause(.65)
    if device: await wrist_detail(device)
    check(game.mode == "" and watch.worn,"H returns to the island")
    game.open("style")
    if not await tap_named(game.ui,"PreviewWatch"): return
    if not await tap_named(game.ui,"DiscardLook"): return
    check(watch.worn and actor.get_accessory(ID) != null,"Cancelling a fitting preserves the watch")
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
    check(not result.has("error") and watch.band == 3 and result.get("watch_band") == "Graphite","Outfit tool uses the same watch")
    var invalid := Actions.call_tool(game,"puffin_set_outfit",{"watch":false,"watch_band":"unknown"})
    check(invalid.has("error") and watch.worn,"Invalid choices do not change the outfit")
    game.open("watch")
    var sampler: Timer = watch._timer
    check(game.plugins.set_enabled(ID,false).is_empty(),"The Watch can be disabled while its page is open")
    await process_frame
    check(game.plugins.plugin(ID) == null and not game.pages.has("watch") and game.mode != "watch", "Disabling removes the Watch page and instance")
    check(not is_instance_valid(sampler) or sampler.is_stopped(),"Disabling stops the sampler")
    check(not actor.get_accessory(ID) and game.ui.clock.visible and not game.ui.find_child("WatchWidget",true,false),
        "Disabling removes the mesh and Watch widget while keeping the island clock")
    await keyboard(KEY_H)
    check(game.mode != "watch","The Watch shortcut stays inactive while disabled")
    check(game.plugins.set_enabled(ID,true).is_empty(),"The Watch can be re-enabled live")
    watch = game.plugins.plugin(ID)
    check(watch != null and watch.worn and watch.band == 3 and actor.get_accessory(ID) != null,"Re-enabling restores the saved outfit and band")
    if not watch: return
    game.open("settings",{"category":"appearance"})
    await pause(.3)
    await shot("settings")
    if not await tap_named(game.ui,"app_theme1"): return
    check(db.prefs("settings").get("app_theme") == "light","App theme persists independently of graphics and time")
    if not await tap_named(game.ui,"app_theme0"): return
    if not await tap_named(game.ui,"CloseOptions"): return
    space.launch("editor",computer_profile("shore"))
    var ed := await ready_slot("editor",computer_profile("shore"))
    if ed < 0: return
    await keyboard(KEY_H)
    await pause(.25)
    check(game.mode != "watch" and feeds.active == ed,"H stays in a native app")
    if not await tap_named(space,"DockWatch"): return
    await shot("watch-desk")
    check(feeds.active == ed and space.dock.menu != null,"Shelf glance keeps the working app focused")
    check(game.plugins.set_enabled(ID,false).is_empty(),"Disable the Watch while its shelf menu is open")
    await process_frame
    check(space.dock.menu == null and not space.dock.find_child("DockWatch",true,false) and feeds.active == ed,"Disabling clears the shelf glance without changing app focus")
    check(game.plugins.set_enabled(ID,true).is_empty(),"Restore the shelf Watch live")
    watch = game.plugins.plugin(ID)
    if not watch or not await tap_named(space,"DockWatch"): return
    await keyboard(KEY_ESCAPE)
    await pause(.2)
    check(space.dock.menu == null and feeds.active == ed,"Esc dismisses the shelf glance")
    space.toggle_fullscreen(ed)
    await pause(.3)
    check(not space.dock.visible,"Fullscreen has no watch overlay")
    space.toggle_fullscreen(ed)
    await pause(.35)
    if not await tap_named(space,"DockWatch"): return
    if not await tap_named(space,"WearWatch"): return
    check(not watch.worn and watch._timer.is_stopped() and feeds.active == ed,"Take off from the shelf without losing app focus")
    await keyboard(KEY_BACKSPACE)
