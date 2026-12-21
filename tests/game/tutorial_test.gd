extends "res://qa/ui_test.gd"
## Use a disposable save and the real viewport, controls and shortcuts.
const Tour := preload("res://ui/tutorial.gd")
var tour: Tour


func exercise() -> void:
    var args := OS.get_cmdline_user_args()
    var test_root := OS.get_environment("PUFFIN_QA_PROFILES")
    var pass_name := args[-1] if not args.is_empty() else ""
    if DisplayServer.get_name()=="headless" or "--test-tutorial" not in args or not test_root.is_absolute_path() \
            or pass_name not in ["first","resume","completed","legacy","skip","skipped"]:
        printerr("Run the tutorial suite with scripts/launch/linux.sh --test-tutorial")
        quit(2)
        return
    var profile := test_root.path_join("tutorial-skip" if pass_name in ["skip","skipped"] else "tutorial-journey")
    await boot(profile)
    tour = game.ui.tutorial
    match pass_name:
        "first": await _first_launch()
        "resume": await _lessons()
        "completed":
            check(not tour and _full_hud(),"Completion persists across relaunch")
            await _replay()
            db.settings.erase("tutorial_step")
        "legacy": check(not tour and _full_hud(),"An existing island without a marker keeps normal startup after updating")
        "skip":
            check(tour and tour.step==Tour.Step.WALK,"A different fresh island gets its own tutorial")
            if tour:
                await click(tour._card._skip)
                await _wait_step(Tour.Step.DONE,"Skip tutorial works before the first action")
                check(not tour.visible and _full_hud() and not game.monitors.wearing_visor(),
                    "Skipping reveals the normal HUD without changing the player's equipment")
        "skipped": check(not tour and _full_hud(),"Skipping persists across relaunch")
    await done()


func _first_launch() -> void:
    check(tour != null,"The very first launch starts the tutorial")
    if not tour:
        return
    check(tour.step==Tour.Step.WALK and tour.visible and tour._card._skip.is_visible_in_tree(),
        "A fresh island opens with a visible marker and Skip tutorial")
    check(not game.ui.phone_btn.visible and not game.ui.corner_btn.visible and not game.ui.quickbar.visible
        and not game.ui.clock.visible and not is_instance_valid(game.ui.shortcuts.button_for("visor")),
        "The island starts without the advanced HUD")
    check(db.objects.size()<180 and db.objects.has("shore"),"The new island has a clear lawn and a working desk")
    await _blocked_shortcuts()
    await _capture("walk")
    await _walk()
    await _capture("orbit")


func _capture(lesson: String) -> void:
    var card = tour._card
    var bird: Rect2 = card._puffin.get_global_rect()
    var seam: float = card.get_global_rect().position.y + Tour.U.px(Tour.U.SELECT)*.5
    check(absf(bird.position.y + bird.size.y*(66./90.) - seam) < 1.,
        "The puffin rests on the rim of the "+lesson+" card")
    if "--captures" in OS.get_cmdline_user_args(): await capture("tutorial-"+lesson)


func _blocked_shortcuts() -> void:
    for key in [KEY_TAB,KEY_I,KEY_1,KEY_B,KEY_E,KEY_F1,KEY_F8,KEY_C,KEY_V,KEY_ESCAPE]:
        await keyboard(key)
    await keyboard(KEY_J,true)
    await keyboard(KEY_SPACE,false,false,true)
    check(game.mode.is_empty() and db.hand.is_empty() and not game.monitors.is_focused()
        and not game.monitors.wearing_visor(),"Unrelated menus, apps, pocket and equipment shortcuts stay quiet")


func _replay() -> void:
    var before = db.revision
    game.open("settings",{"category":"controls"})
    await _pause(.3)
    var replay = game.ui.overlay.find_child("ReplayTutorial",true,false)
    check(is_instance_valid(replay),"Controls offers Replay tutorial")
    if not replay: return
    await click(replay)
    tour = game.ui.tutorial
    if not tour:
        check(false,"Replay creates a tutorial")
        return
    await _wait_step(Tour.Step.WALK,"Replay starts on the saved island")
    check(game.mode.is_empty() and db.revision==before,"Replay leaves the island and its placed items intact")
    await click(tour._card._action)
    await _wait_step(Tour.Step.ORBIT,"Next step bypasses a gesture")
    await _orbit(tour._card._strip.get_global_rect().get_center())
    await _wait_step(Tour.Step.ZOOM,"Dragging directly on the illustration also turns the camera")
    await click(tour._card._skip)
    await keyboard(KEY_B)
    check(game.mode=="build" and not game.args.has("tutorial_piece"),"Finishing restores regular shortcuts and the full Builder")
    game.close_all()
    game.ui.replay_tutorial()
    tour = game.ui.tutorial
    tour._enter(Tour.Step.BUILD)
    await _pause(.3)
    await click(tour._card._action)
    await _pause(.3)
    check(game.mode=="build" and game.args.get("tutorial_piece",false),"The Build lesson offers a practice placement")
    await click(tour._card._skip)
    await _wait_step(Tour.Step.DONE,"Skipping while placing ends the tour")
    check(game.mode.is_empty() and not game.stage.editing and db.revision==before,
        "Skipping closes the practice tool without planting anything")
    if game.feeds.nested:
        game.ui.replay_tutorial()
        tour = game.ui.tutorial
        tour._enter(Tour.Step.BROWSER)
        await _pause(.27)
        await click(tour._card.skip_windows)
        await _wait_step(Tour.Step.SETTINGS,"Skipping window practice still teaches Settings")
        check(not game.monitors.is_focused() and game.monitors.workspace.pages.members().is_empty(),
            "Skipping window practice launches no apps")
        await click(tour._card._skip)


func _lessons() -> void:
    check(tour and tour.step==Tour.Step.ORBIT,"Returning to an unfinished island resumes its lesson")
    if not tour:
        return
    check("right mouse button" in tour._card._cue.text and "release" in tour._card._cue.text,
        "The second step explicitly explains the button, drag and release")
    await _blocked_shortcuts()
    await _orbit()
    await _wait_step(Tour.Step.ZOOM,"Right dragging rotates the camera and advances the tutorial")
    await _capture("zoom")
    await hit(root.get_visible_rect().get_center(),MOUSE_BUTTON_WHEEL_UP)
    await _wait_step(Tour.Step.POCKETS,"Using the wheel zooms the island and reveals pockets")
    check(game.ui.pocket_btn.visible and not game.ui.phone_btn.visible,"Only the bag appears for the pocket lesson")
    await _capture("pockets")
    await _panel("bag",Tour.Step.PHONE)
    check(game.ui.phone_btn.visible and not game.ui.corner_btn.visible,"The phone arrives before work corners")
    await keyboard(KEY_TAB)
    await _pause(.27)
    check(game.mode=="phone" and is_instance_valid(tour._target) and tour._target.name=="PhoneClose",
        "The real Tab binding opens the phone and points at its close button")
    await _capture("phone")
    await keyboard(KEY_ESCAPE)
    await _wait_step(Tour.Step.BUILD,"Escape closes the phone and introduces Builder")
    await keyboard(KEY_B)
    await _pause(.4)
    check(game.mode=="build" and game.builder.kind=="flowers","Builder opens with the first plant ready to place")
    await _capture("build")
    var planted: String = game.builder.seed
    var ground: Vector2 = db.player + Vector2(-1.5,-1.5)
    await hit(game.stage.camera.unproject_position(Vector3(ground.x,0,ground.y)))
    await _wait_step(Tour.Step.CORNERS,"One placement returns to the island")
    check(db.objects.has(planted) and db.objects[planted].kind=="flowers","The planted flowers are real island furniture")
    await _panel("projects",Tour.Step.APPS)
    var apps := "app_library" if game.feeds.nested else "quick_find"
    await _panel(apps,Tour.Step.BROWSER if game.feeds.nested else Tour.Step.SETTINGS,"CloseLibrary" if game.feeds.nested else "DismissPalette")
    if game.feeds.nested:
        await _windows()
        if tour.step!=Tour.Step.SETTINGS: return
    await keyboard(KEY_ESCAPE)
    await _pause(.35)
    check(game.mode=="settings" and game.args.category=="controls" and tour._target.name=="CloseOptions",
        "Escape opens Settings on Controls and points to the real close button")
    await _capture("settings")
    await keyboard(KEY_ESCAPE)
    await _wait_step(Tour.Step.VISOR,"Closing Settings introduces the optional headset")
    await keyboard(KEY_V)
    await _wait_step(Tour.Step.DONE,"The headset shortcut completes the tutorial")
    check(game.monitors.wearing_visor() and not tour.visible and _full_hud(),"Completion reveals the full HUD")


func _windows() -> void:
    var space = game.monitors.workspace
    await _capture("browser")
    await click(tour._card._action)
    await _wait_step(Tour.Step.CALCULATOR,"Opening a browser focuses its real window",22000)
    if tour.step!=Tour.Step.CALCULATOR: return
    var browser: int = game.monitors.selected
    var original: String = space.layout_name
    await keyboard(KEY_W,false,false,true)
    check(space.pages.members().has(browser),"The window-close shortcut is guarded while practicing")
    await keyboard(KEY_Q,false,true,true)
    await _wait_step(Tour.Step.TILED,"The app shortcut opens Calculator beside the browser",14000)
    if tour.step!=Tour.Step.TILED: return
    check(space.pages.members(false).size()==2,"Both windows are on the current workspace")
    await click(tour._card._action)
    await _wait_step(Tour.Step.NIRI,"The layout button arranges two tiles")
    check(space.layout_name=="tiled","Tiled uses the real layout")
    await _capture("tiled")
    if space.keys.alternate():
        for down in [true,false]:
            var event := InputEventKey.new()
            event.pressed = down
            event.keycode = KEY_L
            event.physical_keycode = KEY_L
            event.ctrl_pressed = true
            event.alt_pressed = true
            root.push_input(event,true)
            await process_frame
    else:
        await keyboard(KEY_L,false,false,true)
    await _wait_step(Tour.Step.SWITCH,"The layout shortcut cycles to Niri")
    check(space.layout_name=="niri","Niri uses horizontal columns")
    await _capture("niri")
    await keyboard(KEY_F8,true)
    await _wait_step(Tour.Step.RETURN,"The switching shortcut moves focus")
    check(game.monitors.selected==browser,"The browser gets keyboard focus again")
    await click(tour._card._action)
    await _wait_step(Tour.Step.SETTINGS,"Return to island closes the lesson without quitting the apps")
    check(not game.monitors.is_focused() and space.layout_name==original and space.pages.members().size()==2,
        "Both windows stay open and the previous layout is restored")


func _walk() -> void:
    var at := tour.point
    var start: Vector2 = db.player
    var valid: bool = at.is_finite() and tour._ground.is_finite() and not game.stage.pick(at)
    check(valid,"The marker points to clickable ground")
    if not valid: return
    await hit(at-Vector2(0,62))
    await _wait_step(Tour.Step.ORBIT,"Clicking the marker walks there and advances the lesson")
    check(db.player.distance_to(start) > .82,"The character actually walked")


func _orbit(start := Vector2.INF) -> void:
    if not start.is_finite(): start = root.get_visible_rect().get_center()
    for down in [true,false]:
        var button := InputEventMouseButton.new()
        button.button_index = MOUSE_BUTTON_RIGHT
        button.pressed = down
        button.position = start if down else start + Vector2(94,0)
        button.global_position = button.position
        root.push_input(button,true)
        if down:
            var motion := InputEventMouseMotion.new()
            motion.relative = Vector2(94,0)
            motion.position = start + motion.relative
            motion.global_position = motion.position
            motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
            root.push_input(motion,true)
        # A timer can send the drag after _process, just before the current draw.
        await process_frame
        await RenderingServer.frame_post_draw
        if down:
            check(tour.step==Tour.Step.ORBIT and "Release" in tour._card._cue.text,
                "The guide acknowledges the drag before release · "+tour._card._cue.text)


func _panel(page: String, next: int, close_name := "WindowClose") -> void:
    var target := tour._target
    check(is_instance_valid(target) and target.is_visible_in_tree(),"The guide points at the real " + page + " button")
    if not is_instance_valid(target): return
    await click(target)
    await _pause(.28)
    var close := tour._target
    check(game.mode==page and is_instance_valid(close) and close.name==close_name,
        "The " + page + " panel opens and cues its close button")
    await _capture(page)
    if is_instance_valid(close): await click(close)
    await _wait_step(next,"Closing " + page + " reveals the next tool")


func _full_hud() -> bool:
    return (game.ui.phone_btn.visible and game.ui.corner_btn.visible and game.ui.quickbar.visible
        and game.ui.shortcuts._top.visible and game.ui.shortcuts._bottom.visible)


func _wait_step(expected: int, description: String, timeout := 5500) -> void:
    var deadline := Time.get_ticks_msec() + timeout
    while tour.step != expected and Time.get_ticks_msec() < deadline: await process_frame
    await _pause(.26)
    check(tour.step==expected,description)


func _pause(seconds: float) -> void:
    await create_timer(seconds).timeout
