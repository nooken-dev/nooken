extends "res://qa/managed_windows.gd"
## Run with a fresh NOOKEN_WORKSPACE_QA directory (see managed_windows.gd)
## and tests/linux/screen_share.html copied to its page.html. No external site,
## host desktop, real accounts, camera, microphone or automatic grants.

const FIXTURE_TITLE := "Nooked share "

var caller := -1
var source := -1

func run_desks():
    game.force_input = true
    source = await _launch_chrome(false)
    if source < 0: return
    await keyboard(KEY_S)
    if not await _expect(source,"source"): return
    caller = await _launch_chrome(true)
    if caller < 0: return
    space.set_layout("tiled")
    await pause(.8)
    check(caller != source and feeds.info(caller).token != feeds.info(source).token,
        "Two independent in-game Chrome windows")

    if not await _open_picker(false): return
    if not await tap_named(game.share_picker,"CancelShare"): return
    check(not is_instance_valid(game.share_picker),"Declining the request closes the game picker")
    # Chrome leaves its own chooser open to let the caller try another tab.
    await _chrome_click(145,580)
    if not await _expect(caller,"denied NotAllowedError"): return
    if not await _share(true): return
    await _share(false)

func _launch_chrome(extra: bool) -> int:
    if not space.launch("chrome",computer_profile("shore"),extra):
        check(false,"Open Chrome on the test desk")
        return -1
    var slot := await ready_slot("chrome",computer_profile("shore"))
    if slot < 0 or not await _expect(slot,"ready"): return -1
    return slot

func _expect(slot: int, status: String) -> bool:
    var found := await title_has(slot,FIXTURE_TITLE + status)
    check(found,"Chrome fixture reports " + status)
    if not found: await shot("share-unexpected-" + str(checks))
    return found

func _chrome_click(offset_x: int, y: int):
    # Native Chrome chooser in client pixels at the default QA scale. The
    # dialog is anchored to the bottom of the address bar and centered.
    var x := int(feeds.info(caller).width) * .5 + offset_x
    await hit(desk.point_for(caller,Vector2(x,y)))

func _open_picker(window: bool) -> bool:
    await _chrome_click(0,340)
    if not await _expect(caller,"waiting"): return false
    await pause(.45)
    await _chrome_click(0 if window else 180,179)
    var until := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < until:
        if is_instance_valid(game.share_picker) and game.share_picker.choosing:
            var picker: Node = game.share_picker
            var confirm: Button = picker.find_child("ConfirmShare",true,false)
            check(confirm != null and confirm.disabled,"No sharing without an explicit choice")
            check(not picker.find_child("ShareWindow"+str(caller),true,false),
                "The requesting window cannot select itself")
            check(not picker.find_child("ShareScreen" if window else "ShareWindow"+str(source),true,false),
                "Only the source type requested in Chrome is offered")
            return true
        await pause(.1)
    check(false,"Chrome opened Nooked's sharing picker")
    await shot("share-no-picker")
    return false

func _share(window: bool) -> bool:
    var label := "window" if window else "game"
    if not await _open_picker(window): return false
    if window:
        var picker: Node = game.share_picker
        var list := picker.find_child("ShareWindowList",true,false) as ScrollContainer
        var row := picker.find_child("ShareWindow"+str(source),true,false) as Button
        check(list and row and list.get_global_rect().encloses(row.get_global_rect())
            and not list.get_v_scroll_bar().visible,"A single shareable window fits without a scrollbar")
        check(row and row.accessibility_name == FIXTURE_TITLE + "source. Chrome",
            "The window caption identifies the share choice before its app name")
    await shot("share-picker-" + label)
    if not await tap_named(game.share_picker,"ShareWindow"+str(source) if window else "ShareScreen"): return false
    if not await tap_named(game.share_picker,"ConfirmShare"): return false
    if not is_instance_valid(game.share_picker) or not game.share_picker.sharing:
        check(false,"Sharing indicator appears after consent")
        return false
    # Chrome first previews the approved stream, then requests it again via
    # the portal's restore token after the user clicks Chrome's Share button.
    var preview: int = game.share_picker.get_instance_id()
    await pause(1.3)
    await shot("share-preview-" + label)
    await _chrome_click(241,580)
    var restored := false
    var deadline := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < deadline:
        var picker: Node = game.share_picker
        if is_instance_valid(picker) and picker.sharing and picker.get_instance_id() != preview:
            restored = true
            break
        await pause(.12)
    if not restored:
        check(false,"Chrome restored the approved source after preview")
        await shot("share-handoff-" + label)
        return false
    # Refocus the requesting page after Chrome creates its share toolbar.
    await _chrome_click(-250,245)
    var marker: CanvasLayer
    if not window: marker = _game_marker()
    var received := await _expect(caller,"received " + label)
    await shot("share-active-" + label)
    if marker: marker.queue_free()
    if not is_instance_valid(game.share_picker):
        check(false,"Sharing stays active until stopped")
        return false
    if window:
        await _check_indicator()
        await leave_hosted_app()
        var before := int(feeds.info(source).frames)
        await pause(.75)
        check(source in space.covered_slots() and int(feeds.info(source).frames) > before,
            "The native pump keeps the approved source live while its desktop is hidden")
        desk.focus_screen(caller)
        await pause(.3)
        if not await tap_named(game.share_picker,"StopSharing"): return false
        if not await _expect(caller,"ended " + label): return false
    else:
        await keyboard(KEY_X)
        if not await _expect(caller,"stopped " + label): return false
    await pause(.7)
    check(not is_instance_valid(game.share_picker),"Stopping " + label + " releases the stream")
    return received


func _check_indicator() -> void:
    var picker: Node = game.share_picker
    var banner := picker.find_child("SharingIndicator",true,false) as Control
    var center := root.get_visible_rect().get_center().y
    var dock: Rect2 = space.dock.resting_rect()
    check(banner.get_global_rect().get_center().y > center and not banner.get_global_rect().intersects(dock),
        "Auto keeps the sharing banner opposite the top dock")
    game.ui.set_sharing_position("top")
    await pause(.15)
    check(banner.get_global_rect().get_center().y < center and not banner.get_global_rect().intersects(dock),
        "Top moves the active banner without covering the dock")
    var motion := InputEventMouseMotion.new()
    motion.position = dock.get_center()
    check(not picker.routes_pointer(motion),"Sharing leaves the dock able to receive pointer input")
    game.open("settings",{"category":"desktop"})
    await pause(.35)
    var page := game.ui.overlay.find_child("OptionsPage",true,false) as Control
    check(page and not banner.get_global_rect().intersects(page.get_global_rect()),
        "The active sharing banner clears Desktop settings")
    game.back()
    desk.focus_screen(caller)
    await pause(.25)
    game.ui.set_sharing_position("auto")
    space.set_dock_position("bottom")
    await pause(.3)
    dock = space.dock.resting_rect()
    check(banner.get_global_rect().get_center().y < center and not banner.get_global_rect().intersects(dock),
        "Auto follows a dock moved to the bottom during the same share")
    space.set_dock_position("top")
    await pause(.3)


func _game_marker() -> CanvasLayer:
    # Different from both browser windows. Sample the actual composited
    # game viewport across several changing frames.
    var layer := CanvasLayer.new()
    layer.layer = 85
    root.add_child(layer)
    var rect := ColorRect.new()
    rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
    rect.size = Vector2(80,80)
    rect.position = root.get_visible_rect().get_center() - rect.size * .5
    layer.add_child(rect)
    var tween := rect.create_tween().set_loops()
    for color in [Color.YELLOW,Color.MAGENTA]:
        tween.tween_callback(rect.set_color.bind(color))
        tween.tween_interval(.22)
    return layer
