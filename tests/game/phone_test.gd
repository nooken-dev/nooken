extends "res://qa/ui_test.gd"

var radio_requests := {}
var sound_requests: Array[Dictionary] = []
var output := 62
var muted := false


func field(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func press(id: String):
    await RenderingServer.frame_post_draw
    var control := field(id)
    check(control != null and control.is_visible_in_tree(), "Find " + id)
    if control: await click(control)


func radio(kind: String, args: Dictionary, reply: Callable):
    radio_requests[kind] = reply
    check(args.action == "status", "Opening wireless controls reads status only")


func sound(job: String, args: Dictionary, reply: Callable):
    if job != "controls": return
    sound_requests.append(args)
    if args.action == "volume": output = int(args.value)
    if args.action == "mute": muted = args.value
    reply.call_deferred({"available":true, "volume":output, "muted":muted})


func exercise():
    await boot()
    game.force_input = true
    game.modules.options.connections.request = radio
    game.modules.options.system.transport = sound
    game.toast("Files copied to Pockets", "bag")
    await keyboard(KEY_TAB)
    await create_timer(.28).timeout
    check(game.mode == "phone" and field("PhoneUpdates").text == "Updates 1", "Show unread notifications on the phone")
    check(not field("PhoneWeb") and not field("PhoneT3") and not field("PhoneApps"), "No desktop launcher shortcuts")
    var frame := field("IslandPhone")
    var scroll := field("PhoneScroll") as ScrollContainer
    check(root.get_visible_rect().encloses(frame.get_global_rect()), "The phone fits inside the viewport")
    check(frame.get_global_rect().encloses(field("PhoneUpdates").get_global_rect()), "Navigation stays inside the phone")
    radio_requests.wifi.call({"available":true, "powered":true, "networks":[{"name":"Harbor","connected":true}]})
    radio_requests.bluetooth.call({"available":true, "powered":false})
    check(field("PhoneConnections").tooltip_text.ends_with("Harbor"), "Display the connected Wi-Fi network")
    check(field("PhoneBluetooth").tooltip_text.ends_with("Off"), "Show when Bluetooth is off")
    var slider := field("PhoneVolume") as HSlider
    check(slider.visible and slider.value == 62, "Read the actual device volume")
    slider.value = 65
    slider.value = 66
    slider.value = 73
    await create_timer(.26).timeout
    check(output == 73 and sound_requests.filter(func(a):return a.action == "volume").size() == 1,
        "Coalesce volume writes to the latest slider position")
    await press("PhoneMute")
    await process_frame
    check(muted, "Mute the device from the phone")
    await capture("phone_controls")
    await press("PhoneIsland")
    await capture("phone_island")
    await press("PhoneToolBag")
    check(game.mode == "bag", "Open Pockets from Island tools")
    game.back()
    check(game.mode == "phone" and field("PhoneToolBag"), "Back restores the Island tab")
    await press("PhoneUpdates")
    check(field("PhoneUpdates").text == "Updates", "Read notifications and clear the unread count")
    check(field("PhoneUpdates").has_focus(), "Selecting Updates keeps the navigation button focused")
    for i in 30:
        game.toast("Delivery %d arrived at the harbor" % i, "bag")
    check(game.plugins.plugin("puffin.phone").handset._notices.size() == 24, "Cap the history to the most recent 24 notifications")
    await capture("phone_updates")
    scroll = field("PhoneScroll") as ScrollContainer
    scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
    await process_frame
    check(scroll.scroll_vertical > 0 and field("IslandPhone").get_global_rect().encloses(field("PhoneUpdates").get_global_rect()),
        "A full notification list scrolls while the tabs stay inside the bezel")
    scroll.scroll_vertical = 0
    await press("PhoneClear")
    check(game.plugins.plugin("puffin.phone").handset._notices.is_empty(), "Clear the recent notifications")
    check(field("PhoneUpdates").has_focus(), "Clearing updates returns focus to the Updates tab")
    await press("PhoneControls")
    var viewport: Vector2 = game.ui.overlay.size
    game.ui.overlay.size = Vector2(360., 480.)
    await RenderingServer.frame_post_draw
    frame = field("IslandPhone")
    check(Rect2(Vector2.ZERO, game.ui.overlay.size).encloses(frame.get_rect())
        and frame.get_global_rect().encloses(field("PhoneUpdates").get_global_rect()),
        "Fit the bezel and navigation in a narrow viewport")
    game.ui.overlay.size = viewport
    await press("PhoneClose")
    radio_requests.wifi.call({"available":true,"powered":true})
    check(not game.mode, "A late radio response cannot reopen the phone")
    await done()
