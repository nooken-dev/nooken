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
            db.settings.erase("tutorial_step")
        "legacy": check(not tour and _full_hud(),"An existing island without a marker keeps normal startup after updating")
        "skip":
            check(tour and tour.step==Tour.Step.WALK,"A different fresh island gets its own tutorial")
            if tour:
                await click(tour._skip)
                await _wait_step(Tour.Step.DONE,"Skip tutorial works before the first action")
                check(not tour.visible and _full_hud() and not game.monitors.wearing_visor(),
                    "Skipping reveals the normal HUD without changing the player's equipment")
        "skipped": check(not tour and _full_hud(),"Skipping persists across relaunch")
    await done()


func _first_launch() -> void:
    check(tour != null,"The very first launch starts the tutorial")
    if not tour:
        return
    check(tour.step==Tour.Step.WALK and tour.visible and tour._skip.is_visible_in_tree(),
        "A fresh island opens with a visible marker and Skip tutorial")
    check(not game.ui.phone_btn.visible and not game.ui.corner_btn.visible and not game.ui.quickbar.visible
        and not game.ui.clock.visible and not is_instance_valid(game.ui.shortcuts.button_for("visor")),
        "The island starts without the advanced HUD")
    if "--captures" in OS.get_cmdline_user_args(): await capture("tutorial-walk")
    await _walk()


func _lessons() -> void:
    check(tour and tour.step==Tour.Step.ORBIT,"Returning to an unfinished island resumes its lesson")
    if not tour:
        return
    await _orbit()
    await _wait_step(Tour.Step.ZOOM,"Right dragging rotates the camera and advances the tutorial")
    await hit(tour.point,MOUSE_BUTTON_WHEEL_UP)
    await _wait_step(Tour.Step.POCKETS,"Using the wheel zooms the island and reveals pockets")
    check(game.ui.quickbar.visible and not game.ui.phone_btn.visible,"The numbered pockets appear before the phone")
    await _panel("bag",Tour.Step.PHONE)
    check(game.ui.phone_btn.visible and not game.ui.corner_btn.visible,"The phone arrives before work corners")
    await keyboard(KEY_TAB)
    await _pause(.27)
    check(game.mode=="phone" and is_instance_valid(tour._target) and tour._target.name=="PhoneClose",
        "The real Tab binding opens the phone and points at its close button")
    if "--captures" in OS.get_cmdline_user_args(): await capture("tutorial-phone")
    await keyboard(KEY_ESCAPE)
    await _wait_step(Tour.Step.CORNERS,"Escape closes the phone and introduces work corners")
    await _panel("projects",Tour.Step.VISOR)
    await keyboard(KEY_V)
    await _wait_step(Tour.Step.DONE,"The headset shortcut completes the tutorial")
    check(game.monitors.wearing_visor() and not tour.visible and _full_hud(),"Completion reveals the full HUD")


func _walk() -> void:
    var at := tour.point
    var start: Vector2 = db.player
    var valid: bool = at.is_finite() and tour._ground.is_finite() and not game.stage.pick(at)
    check(valid,"The marker points to clickable ground")
    if not valid: return
    await hit(at)
    await _wait_step(Tour.Step.ORBIT,"Clicking the marker walks there and advances the lesson")
    check(db.player.distance_to(start) > .82,"The character actually walked")


func _orbit() -> void:
    var start := root.get_visible_rect().get_center()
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
        await process_frame


func _panel(page: String, next: int) -> void:
    var target := tour._target
    check(is_instance_valid(target) and target.is_visible_in_tree(),"The guide points at the real " + page + " button")
    if not is_instance_valid(target): return
    await click(target)
    await _pause(.28)
    var close := tour._target
    check(game.mode==page and is_instance_valid(close) and close.name=="WindowClose",
        "The " + page + " panel opens and cues its close button")
    if is_instance_valid(close): await click(close)
    await _wait_step(next,"Closing " + page + " reveals the next tool")


func _full_hud() -> bool:
    return (game.ui.phone_btn.visible and game.ui.corner_btn.visible and game.ui.quickbar.visible
        and game.ui.shortcuts._top.visible and game.ui.shortcuts._bottom.visible)


func _wait_step(expected: int, description: String) -> void:
    var deadline := Time.get_ticks_msec() + 5500
    while tour.step != expected and Time.get_ticks_msec() < deadline: await process_frame
    await _pause(.26)
    check(tour.step==expected,description)


func _pause(seconds: float) -> void:
    await create_timer(seconds).timeout
