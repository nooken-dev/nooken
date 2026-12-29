extends "res://qa/ui_test.gd"
## Use a disposable save and the real viewport, controls and shortcuts.
const TutorialPackage := preload("res://plugins/host/tutorial_package.gd")
const InstallChoice := preload("res://ui/install_choice.gd")
const Launch := preload("res://runtime/launch.gd")
const Platform := preload("res://desktop/platform.gd")
const WindowAppearance := preload("res://desktop/window_appearance.gd")
const ISLAND_LOAD_TIMEOUT_MS := 45000
var Tour := TutorialPackage.entry()
var tour


func exercise() -> void:
    if not Tour:
        printerr("The tutorial suite needs the native tutorial package.")
        quit(2)
        return
    var args := OS.get_cmdline_user_args()
    var test_root := OS.get_environment("NOOKEN_QA_PROFILES")
    var pass_name := args[-1] if not args.is_empty() else ""
    if DisplayServer.get_name()=="headless" or "--test-tutorial" not in args or not test_root.is_absolute_path() \
            or pass_name not in ["onboarding","first","resume","completed","legacy","skip","skipped","agents"]:
        printerr("Run the tutorial suite with scripts/launch/linux.sh --test-tutorial")
        quit(2)
        return
    if pass_name == "onboarding":
        await _onboarding(test_root)
        return
    var profile := test_root.path_join("tutorial-skip" if pass_name in ["skip","skipped"] else "tutorial-journey")
    if pass_name == "agents": profile = test_root.path_join("tutorial-agent-journey")
    await boot(profile)
    tour = game.ui.tutorial
    if tour:
        # Keep the mouse exercises deterministic on hosts with only a touchpad.
        tour._mouse_route = true
        if pass_name == "resume": tour._enter(Tour.Step.ORBIT)
    game.force_input = true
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
                await _finish_setup()
                check(not tour.visible and _full_hud() and not game.monitors.wearing_visor(),
                    "Skipping reveals the normal HUD without changing the player's equipment")
        "skipped": check(not tour and _full_hud(),"Skipping persists across relaunch")
        "agents": await _agent_lessons()
    await done()


func _onboarding(test_root: String) -> void:
    var profile := Platform.profile()
    if not profile.begins_with(test_root + "/") or FileAccess.file_exists(profile.path_join("island.json")):
        printerr("Onboarding requires a fresh disposable normal-launch profile")
        quit(2)
        return
    var choice_path := test_root.path_join("launch-choice")
    OS.set_environment("NOOKEN_PORTABLE_TRIAL", "1")
    OS.set_environment("NOOKEN_PORTABLE_CHOICE_FILE", choice_path)
    var launch := Launch.new()
    root.add_child(launch)
    var choice: Control
    await _agent_check(func(): return is_instance_valid(launch.find_child("TryWithoutInstalling",true,false)),
        "The portable startup choice appears before the island")
    choice = launch.find_child("TryWithoutInstalling",true,false)
    if not choice:
        quit(1)
        return
    check(not FileAccess.file_exists(profile.path_join("Tutorial/island.json")), "The choice appears before creating a practice save")
    await keyboard(KEY_RIGHT)
    check(root.gui_get_focus_owner().name == "InstallForAccount", "Arrow keys select per-user installation")
    await keyboard(KEY_LEFT)
    await keyboard(KEY_TAB)
    check(root.gui_get_focus_owner().name == "ContinueStartup", "Tab reaches Continue")
    if "--captures" in OS.get_cmdline_user_args(): await capture("tutorial-startup")
    var slow_start := "--slow-startup" in OS.get_cmdline_user_args()
    var slow_frame := func(): OS.delay_msec(45)
    if slow_start: process_frame.connect(slow_frame)
    await keyboard(KEY_ENTER)
    check(FileAccess.get_file_as_string(choice_path).strip_edges() == "trial", "Confirm a temporary launch with the portable player")
    var observed := {"loading":false, "early_tutorial":false}
    await _agent_check(func():
        if not is_instance_valid(current_scene): return false
        var loading: bool = is_instance_valid(current_scene.startup) and current_scene.startup.visible
        observed.loading = observed.loading or loading
        var lesson: Control = current_scene.ui.tutorial
        if is_instance_valid(lesson) and lesson.visible and (loading or not current_scene.initialized):
            observed.early_tutorial = true
        return current_scene.initialized,
        "The trial opens the practice island",ISLAND_LOAD_TIMEOUT_MS)
    if slow_start: process_frame.disconnect(slow_frame)
    if not is_instance_valid(current_scene) or not current_scene.initialized:
        quit(1)
        return
    game = current_scene
    db = game.db
    tour = game.ui.tutorial
    check(observed.loading and not observed.early_tutorial and is_instance_valid(tour) and tour.visible,
        "The tutorial appears after the loading screen and island initialization finish")
    check(db.auto_graphics_quality in [0,1,2], "Automatic quality chooses a startup preset")
    if slow_start:
        check(db.graphics_quality() == 0, "Slow startup frames select Low graphics")
    if not is_instance_valid(tour):
        await done()
        return
    game.force_input = true
    check(db.root == profile.path_join("Tutorial") and not db.objects.has("cottage"),
        "Practice uses its own sparse island")
    check(Tour.U.theme_mode(db.settings) == "light", "A new island defaults to Light")
    await _agent_check(func():return db.settings.get("souvenirs",false), "Practice welcome items are delivered")
    check(db.inside("bag").map(func(item):return item.id) == ["pocket_usb"],
        "The practice island starts with only a USB drive in Pockets")
    var original: Vector2 = db.player
    await _hold(KEY_UP)
    check(db.player.distance_to(original) > .1 and not tour._mouse_route, "Arrow keys walk on the keyboard route")
    tour._enter(Tour.Step.ZOOM)
    var initial_zoom: float = game.stage.zoom
    var first := KEY_EQUAL if tour._zoom_direction < 0 else KEY_MINUS
    var second := KEY_MINUS if first == KEY_EQUAL else KEY_PLUS
    for key: Key in [first, first, second, second]: await keyboard(key)
    check(tour._achieved and is_equal_approx(game.stage.zoom, initial_zoom), "The keyboard completes both directions of zoom")
    game.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
    await process_frame
    check(game.mode == "confirm_quit" and not tour.visible, "A trial exit pauses the completed lesson")
    await keyboard(KEY_ESCAPE)
    check(not game.mode and tour._achieved and tour._card._action.has_focus(),
        "Escape returns keyboard focus to Continue")
    var practice_desk: Dictionary = db.objects.shore.duplicate(true)
    practice_desk.name = "Practice desk"
    check(db.change({"put":[practice_desk]}).is_empty(), "Change an item on the practice island")
    await click(tour._card._skip)
    await _wait_step(Tour.Step.AGENT_SETUP, "Skip tutorial still opens agent setup")
    await click(tour._card._action)
    await _wait_step(Tour.Step.PLUGINS, "Agent setup leads to plugin choices")
    if not is_instance_valid(tour._picker):
        await done()
        return
    var picker: InstallChoice = tour._picker
    var enabled: Array = picker._plugin_choices.keys().filter(func(id): return picker._plugin_choices[id])
    enabled.sort()
    check(enabled == ["nooken.office","nooken.moon","nooken.visor","nooken.watch"],
        "The chooser enables exactly the four requested plugins")
    if "--captures" in OS.get_cmdline_user_args(): await capture("tutorial-plugins")
    await _review_plugins(picker, enabled.size())
    var focus := root.gui_get_focus_owner()
    game.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
    await process_frame
    var cancel := game.ui.overlay.find_child("CancelQuit",true,false) as Button
    check(not picker.visible and cancel and cancel.has_focus(), "A trial exit confirmation takes priority over plugin setup")
    if cancel: await click(cancel)
    await process_frame
    check(picker.visible and not game.mode and root.gui_get_focus_owner() == focus,
        "Stay here restores the same plugin chooser and focus")
    # A missed click should fail immediately. Building the full village can
    # take longer than a UI action, just like the initial practice island.
    var applied := {"finished":false}
    picker.finished.connect(func(): applied.finished = true, CONNECT_ONE_SHOT)
    await click(picker.find_child("ApplyPluginChoices",true,false))
    check(applied.finished, "Enter island confirms the plugin choices")
    if not applied.finished:
        await done()
        return
    await _agent_check(func(): return is_instance_valid(current_scene) and current_scene != game and current_scene.initialized,
        "Applying the choices loads the permanent village",ISLAND_LOAD_TIMEOUT_MS)
    if not is_instance_valid(current_scene) or current_scene == game or not current_scene.initialized:
        quit(1)
        return
    game = current_scene
    db = game.db
    check(db.root == profile and db.objects.has("cottage") and db.objects.has("printshop")
        and db.objects.shore.name != "Practice desk" and db.objects.get("rest",{}).get("area","") == "cottage",
        "The permanent island has a furnished village and preserves the separate practice save")
    check(FileAccess.file_exists(profile.path_join("Tutorial/island.json")) and not game.ui.teaching()
        and game.plugins.plugin("nooken.watch") != null and not game.pages.has("phone") and not game.pages.has("projects"),
        "The game saves the plugin selection and opens the normal island HUD")
    if game.feeds.nested:
        check(game.ui.shortcuts.pins.bottom == ["browser","selected_agent","build"]
            and "system" not in game.monitors.workspace.dock.items,
            "The default HUD pins Browser, Harness and Build and the dock starts without the tray")
    var frame := WindowAppearance.settings()
    check(frame.border_color == Color.BLACK and not frame.show_title_bar,
        "New app windows use a black border and hide the title bar by default")
    await _agent_check(func():return db.settings.get("souvenirs",false), "Village welcome items are delivered")
    check(db.inside("bag").map(func(item):return item.id) == ["pocket_usb"],
        "The village starts with only a USB drive in Pockets")
    if "--captures" in OS.get_cmdline_user_args(): await capture("tutorial-village")
    await done()


func _review_plugins(picker: InstallChoice, enabled: int) -> void:
    var count := picker.find_child("SetupPluginCount",true,false) as Label
    var hint := picker.find_child("SetupPluginScrollHint",true,false) as Control
    var list := picker.find_child("SetupPluginList",true,false) as ScrollContainer
    var enter := picker.find_child("ApplyPluginChoices",true,false) as Button
    var switches := picker.find_children("SetupPlugin_*","Button",true,false)
    var format := L10n.text("%d of %d enabled")
    var expected := format % [enabled, switches.size()]
    check(count.text == expected and hint.is_visible_in_tree() and list.scroll_vertical == 0,
        "The chooser counts offscreen defaults and indicates more plugins below")
    var start := count.get_global_rect()
    var action := enter.get_global_rect()
    var first: Button = switches.front()
    var changed := enabled + (-1 if first.text == L10n.text("On") else 1)
    await keyboard(KEY_SPACE)
    check(first.has_focus() and count.text == format % [changed, switches.size()],
        "Space updates the enabled count without moving focus")
    await keyboard(KEY_ENTER)
    for i in range(1, switches.size()): await keyboard(KEY_TAB)
    check(switches.back().has_focus() and list.scroll_vertical > 0 and not hint.is_visible_in_tree(),
        "Tab reveals the last plugin and clears the scroll prompt")
    check(count.text == expected and count.get_global_rect() == start and enter.get_global_rect() == action,
        "The plugin count and Enter island stay in place while scrolling")
    await keyboard(KEY_TAB)
    check(enter.has_focus(), "Tab reaches Enter island after the choices")


func _finish_setup() -> void:
    await _wait_step(Tour.Step.AGENT_SETUP,"Skipping the tour opens agent setup")
    if tour._card.skip_step.visible: await click(tour._card.skip_step)
    else: await click(tour._card._action)
    await _wait_step(Tour.Step.PLUGINS,"Finishing agent setup opens plugin choices")
    if is_instance_valid(tour._picker):
        await click(tour._picker.find_child("ApplyPluginChoices",true,false))
    await _wait_step(Tour.Step.DONE,"Applying plugin choices completes the tutorial")

func _agent_lessons() -> void:
    var fixture := OS.get_environment("NOOKEN_AGENT_TEST_FIXTURE")
    var runtime := OS.get_environment("XDG_RUNTIME_DIR")
    var private_runtime := FileAccess.get_file_as_string(fixture.path_join("runtime")).strip_edges()
    check(fixture.is_absolute_path() and runtime.begins_with("/tmp/pb-agent.") and runtime == private_runtime,
        "Agent lessons use a private provider and game connection")
    if failures: return
    check(db.objects.has("shore") and not db.objects.has("cottage") and not db.objects.has("printshop"),
        "The first landing has a working desk and space for an agent to build")
    var bridge = load("res://desktop/agent_bridge.gd").new()
    game.add_child(bridge)
    bridge.setup(game)
    check(bridge.inbox != null,"The isolated game provides its real MCP inbox")
    tour._enter(Tour.Step.AGENT_SETUP)
    check(tour.step==Tour.Step.AGENT_SETUP and not tour._card._action.visible,"Pick a provider before continuing")
    if tour.step!=Tour.Step.AGENT_SETUP: return
    await _capture("agent-picker")
    await click(tour._card._providers["codex"])
    await _agent_check(func(): return tour._agents.status=="signin","An unsigned Codex needs sign-in")
    if tour._agents.status!="signin": return
    await _capture("agent-sign-in")
    await _agent_picker_layouts()
    var before: int = db.revision
    check(not tour.agent_build_ready() and tour._card._action.text=="Sign in to Codex",
        "The island build is locked before sign-in")
    await click(tour._card._action)
    await _agent_check(func(): return FileAccess.file_exists(fixture.path_join("signed-in")),
        "The sign-in button opens the provider command in a real terminal")
    game.monitors.leave()
    await _agent_check(func(): return tour._agents.status=="ready","The provider's status unlocks Continue")
    if tour._agents.status!="ready": return
    await click(tour._card._action)
    await _wait_step(Tour.Step.PLUGINS,"A signed-in provider opens the plugin chooser")
    check(db.settings.tutorial_agent == "codex" and game.ui.shortcuts.actions.selected_agent[0] == "Codex",
        "The connected provider becomes the agent shortcut")
    await click(tour._picker.find_child("ApplyPluginChoices",true,false))
    await _wait_step(Tour.Step.DONE,"The private fixture completes the new tour")
    check(game.ui.shortcuts.pins.bottom.has("selected_agent"),"The chosen agent is on the default HUD")
    game.ui.replay_tutorial()
    tour = game.ui.tutorial
    tour._enter(Tour.Step.AGENT_BUILD)
    await _pause(.3)
    await _capture("agent-request")
    await click(tour._card._action)
    await _agent_check(func(): return FileAccess.file_exists(fixture.path_join("previewed")),
        "The provider's chat connects to the live game and validates the lot")
    check(db.revision==before and not tour._achieved,"A preview leaves the island and tutorial progress alone")
    var commit := FileAccess.open(fixture.path_join("build"),FileAccess.WRITE)
    if commit: commit.close()
    await _agent_check(func(): return FileAccess.file_exists(fixture.path_join("saved")),
        "The provider saves the furnished house through MCP")
    game.monitors.leave()
    await _wait_done("The tutorial waits for the saved cottage")
    var home: String = Tour.WorldTools.STARTER_HOME
    check(db.objects.get(home,{}).get("name")=="Shell Cottage" and db.objects.has("shore")
        and db.objects.has(home+"_pc") and db.revision==before+1,
        "One transaction saves the starter cottage, interior and keeps the original desk")
    check(db.tiles.has("bay:-5:2") and db.tiles.has("bay:-2:3") and db.tiles.has("bay:-1:3"),
        "The entrance path joins the front steps to the landing trail")
    var result: Dictionary = bridge._call_tool("nooken_build_starter_village",{})
    check(result.get("already_built",false) and db.revision==before+1,"Retrying the agent request keeps one house")
    await _capture("agent-built")
    await _next(Tour.Step.PLUGINS)
    await click(tour._picker.find_child("ApplyPluginChoices",true,false))
    game.open("agent_access")
    await _pause(.25)
    var reopen = game.ui.overlay.find_child("OpenTutorialAgent",true,false)
    check(is_instance_valid(reopen) and reopen.text=="Open Codex","Agent access can reopen the selected provider after the tour")


func _agent_picker_layouts() -> void:
    var card = tour._card
    check(card._providers.size()==7 and card._providers.has("t3"),"The tutorial offers seven apps including T3 Code")
    var start_size := root.size
    for size in [Vector2i(1920,1080),Vector2i(1000,654)]:
        root.size = size
        for appearance in ["light","dark"]:
            Tour.U.apply_theme(appearance)
            await create_timer(.25).timeout
            var bounds: Rect2 = root.get_visible_rect()
            check(bounds.encloses(card.get_global_rect()),"Agent picker fits at %s in %s" % [size,appearance])
            for button: Button in card._providers.values():
                var icon := button.find_children("*","TextureRect",true,false)[0] as TextureRect
                check(_has_badge_art(icon.texture) and bounds.encloses(button.get_global_rect())
                    and button.get_global_rect().encloses(icon.get_global_rect()) and not button.accessibility_name.is_empty(),
                    button.tooltip_text+" has a visible application icon and an accessible name")
            if "--captures" in OS.get_cmdline_user_args():
                await capture("tutorial-agent-picker-%d-%s" % [size.x,appearance])
    root.size = start_size
    Tour.U.apply_theme(Tour.U.theme_mode(db.settings))
    await create_timer(.25).timeout


func _has_badge_art(texture: Texture2D) -> bool:
    if not texture or texture.get_width() < 192 or texture.get_height() < 192: return false
    var image := texture.get_image()
    if not image: return false
    var colors := {}
    var transparent := false
    var colored := false
    for y in range(0,image.get_height(),4):
        for x in range(0,image.get_width(),4):
            var pixel := image.get_pixel(x,y)
            if pixel.a > .99:
                colored = colored or pixel.s > .1
                colors[pixel.to_html(false)] = true
                if colors.size() > 1: return true
            elif pixel.a < .01:
                transparent = true
    return transparent and colored


func _agent_check(condition: Callable, description: String, timeout_ms := 16000) -> void:
    var until := Time.get_ticks_msec()+timeout_ms
    while not condition.call() and Time.get_ticks_msec()<until: await process_frame
    check(condition.call(),description)


func _first_launch() -> void:
    check(tour != null,"The very first launch starts the tutorial")
    if not tour:
        return
    check(tour.step==Tour.Step.WALK and tour.visible and tour._card._skip.is_visible_in_tree(),
        "A fresh island opens with a visible marker and Skip tutorial")
    check(not is_instance_valid(game.ui.pocket_btn) and not game.ui.quickbar.visible
        and not game.ui.clock.visible and not is_instance_valid(game.ui.shortcuts.button_for("visor")),
        "The island starts without the advanced HUD")
    check(db.objects.size()<180 and db.objects.has("shore"),"The new island has a clear lawn and a working desk")
    await _blocked_shortcuts()
    if "--captures" in OS.get_cmdline_user_args():
        tour.set_process(false)
        tour.hide()
        var hidden := []
        for control in game.ui.screen.get_children():
            if control is CanvasItem and control.visible:
                hidden.append(control)
                control.hide()
        await capture("tutorial-landing")
        for control in hidden: control.show()
        tour.show()
        tour.set_process(true)
    await _capture("walk")
    await _walk()
    await _capture("orbit")
    _check_arrows()


func _check_arrows() -> void:
    var art: RefCounted = tour._card.artwork
    var bevel: String = Tour.U.color(&"tutorial.enamel_edge").to_html(false)
    for arrow: Texture2D in [art.arrow_left,art.arrow_right,art.arrow_up,art.arrow_down]:
        var pixels := arrow.get_image()
        # Check the lower edge of the shaft, or the tip for the down arrow.
        var at := Vector2(.5,.88)
        if arrow == art.arrow_left: at = Vector2(.75,.62)
        if arrow == art.arrow_right: at = Vector2(.25,.62)
        var p := Vector2i(Vector2(pixels.get_size())*at)
        check(pixels.get_pixelv(p).to_html(false)==bevel,"The amber edge stays below the arrow face")


func _capture(lesson: String) -> void:
    var card = tour._card
    var mark: Rect2 = card._mark.get_global_rect()
    var seam: float = card.get_global_rect().position.y + Tour.U.px(Tour.U.SELECT)*.5
    check(mark.size.x == mark.size.y and mark.position.y < seam and mark.end.y > seam,
        "The Nooken mark sits on the rim of the "+lesson+" card")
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
    tour._mouse_route = true
    check(game.mode.is_empty() and db.revision==before,"Replay leaves the island and its placed items intact")
    await click(tour._card._action)
    await _wait_done("Walk to pin sends the player to the actual goal")
    await _next(Tour.Step.ORBIT)
    await _orbit(tour._card._strip.get_global_rect().get_center())
    await _wait_done("Dragging directly on the illustration also turns the camera")
    var original: float = game.stage.zoom
    var near_limit: float = game.stage.clamp_zoom(0.) * 1.02
    game.stage.zoom = near_limit
    tour._enter(Tour.Step.ZOOM)
    tour._wheel(1)
    check(tour._notches==1 and not tour._second,"A close replay starts by zooming out and still needs two scrolls")
    tour._wheel(1)
    tour._wheel(-1)
    tour._wheel(-1)
    check(tour._achieved and game.stage.zoom==near_limit,"The return scroll restores the exact starting distance")
    game.stage.zoom = original
    await RenderingServer.frame_post_draw
    var card: Rect2 = tour._card.get_global_rect()
    check(tour._card._skip.is_visible_in_tree() and tour._card._action.is_visible_in_tree()
        and card.encloses(tour._card._skip.get_global_rect()) and card.encloses(tour._card._action.get_global_rect()),
        "The completed zoom card contains Skip tutorial and Continue")
    await click(tour._card._skip)
    await _finish_setup()
    await keyboard(KEY_B)
    check(game.mode=="build" and not game.args.has("tutorial_piece"),"Finishing restores regular shortcuts and the full Builder")
    game.close_all()
    game.ui.replay_tutorial()
    tour = game.ui.tutorial
    tour._mouse_route = true
    tour._enter(Tour.Step.BUILD)
    await _pause(.3)
    await click(tour._card._action)
    await _pause(.3)
    check(game.mode=="build" and game.args.get("tutorial_piece",false),"The Build lesson offers a practice placement")
    await click(tour._card._skip)
    await _finish_setup()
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
        await _finish_setup()


func _lessons() -> void:
    check(tour and tour.step==Tour.Step.ORBIT,"Returning to an unfinished island resumes its lesson")
    if not tour:
        return
    check("right mouse button" in tour._card._cue.text and "release" in tour._card._cue.text,
        "The second step explicitly explains the button, drag and release")
    await _blocked_shortcuts()
    await _orbit(Vector2.INF,Vector2(18,0))
    await _orbit(Vector2.INF,Vector2(0,34))
    await _hold(KEY_Q)
    check(not tour._achieved and tour.step == Tour.Step.ORBIT and tour._card._meter.value < .25,
        "A small drag, pitch or keyboard turn cannot satisfy the mouse lesson")
    await _orbit(Vector2.INF,Vector2(160,-34))
    await _wait_done("A substantial right drag followed by release meets the goal")
    check(tour.step == Tour.Step.ORBIT,"The success cue waits for Continue")
    await _next(Tour.Step.KEYS)
    await _capture("keys")
    await _hold(KEY_R)
    check(not tour._second and not tour._achieved and tour._card._held_key==-1,"The second key springs back without completing the first turn")
    await _hold(KEY_Q)
    check(tour._second and not tour._achieved and tour._card._active_key==1 and "R" in tour._card._cue.text,"Q turns left and prompts R")
    await _capture("keys-right")
    await _hold(KEY_R)
    await _wait_done("R turns the other way")
    check(tour._card._active_key==-1 and tour._card._held_key==-1,"The demonstration stops once both keys are released")
    await _next(Tour.Step.ZOOM)
    await _capture("zoom")
    var center := root.get_visible_rect().get_center()
    await hit(center,MOUSE_BUTTON_WHEEL_UP)
    check(not tour._achieved and tour._notches==1,"One scroll cannot finish zoom")
    await hit(center,MOUSE_BUTTON_WHEEL_UP)
    await hit(center,MOUSE_BUTTON_WHEEL_DOWN)
    await hit(center,MOUSE_BUTTON_WHEEL_DOWN)
    await _wait_done("The wheel zooms in and returns to the starting view")
    await _next(Tour.Step.POCKETS)
    check(game.ui.pocket_btn.visible,"Only the bag appears for the pocket lesson")
    await _capture("pockets")
    check(tour._card._key is PanelContainer and tour._card._key.get_child(0).text==game.ui.key_hint("bag","I"),
        "Shortcuts beside buttons use the standard compact key label")
    await _panel("bag",Tour.Step.FILE)
    await _drops()
    if tour.step != Tour.Step.BUILD: return
    await keyboard(KEY_B)
    await _pause(.4)
    check(game.mode=="build" and game.builder.kind=="flowers","Builder opens with the first plant ready to place")
    await _capture("build")
    await keyboard(KEY_ESCAPE)
    await _pause(.3)
    check(tour.step==Tour.Step.BUILD and not tour._achieved and not game.mode,"Closing Builder is a retry, never a placement")
    await keyboard(KEY_B)
    await _pause(.52)
    var planted: String = game.builder.seed
    await hit(_open_pixel("flowers"))
    await _wait_done("A valid placement returns to the island")
    await _next(Tour.Step.APPS)
    check(db.objects.has(planted) and db.objects[planted].kind=="flowers","The planted flowers are real island furniture")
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
    await _finish_setup()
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
    check(tour._card._key.get_child(0).text==tour._windows.hint(),"Window switching uses one compact shortcut label")
    await keyboard(KEY_F8,true)
    await _wait_step(Tour.Step.RETURN,"The switching shortcut moves focus")
    check(game.monitors.selected==browser,"The browser gets keyboard focus again")
    await click(tour._card._action)
    await _wait_step(Tour.Step.SETTINGS,"Return to island closes the lesson without quitting the apps")
    check(not game.monitors.is_focused() and space.layout_name==original and space.pages.members().size()==2,
        "Both windows stay open and the previous layout is restored")


func _walk() -> void:
    var at: Vector2 = tour.point
    var start: Vector2 = db.player
    var valid: bool = at.is_finite() and tour._ground.is_finite() and not game.stage.pick(at)
    check(valid,"The marker points to clickable ground")
    if not valid: return
    var goal: Vector2 = tour._ground
    var away: Vector2 = db.player + Vector2(-1.,-.45)
    game.stage.footpath.go(away,true)
    await wait_for_walk()
    await _pause(.4)
    check(db.player.distance_to(start)>.65 and tour.step==Tour.Step.WALK and not tour._achieved,
        "Walking the wrong way does not pass")
    check(tour._ground==goal,"Walking away keeps the original destination")
    var saved: Array = db.settings.tutorial_destination
    check(Vector2(saved[1],saved[2])==goal,"The original pin survives a save")
    await hit(tour.point-Vector2(0,62))
    await _wait_done("Clicking the pin walks all the way to the destination")
    check(db.player.distance_to(goal)<=Tour.PIN_RADIUS,"Only arriving in the ring passes")
    await _next(Tour.Step.ORBIT)


func _next(expected: int) -> void:
    if not tour._achieved: return
    await click(tour._card._action)
    await _wait_step(expected,"Continue starts lesson "+str(expected))


func _wait_done(description: String) -> void:
    var deadline := Time.get_ticks_msec()+7200
    while not tour._achieved and Time.get_ticks_msec()<deadline: await process_frame
    await _pause(.2)
    check(tour._achieved and tour._card._action.visible,description)


func _hold(key: Key) -> void:
    for down in [true,false]:
        var event := InputEventKey.new()
        event.keycode = key
        event.physical_keycode = key
        event.pressed = down
        Input.parse_input_event(event)
        await _pause(.44 if down else .16)
        if down and tour.step==Tour.Step.KEYS:
            check(tour._card._held_key==(0 if key==KEY_Q else 1) and not tour._achieved,"The illustrated key remains down until physical release")
            if key==KEY_Q: await _capture("held-key")


func _open_pixel(kind: String) -> Vector2:
    var stage = game.stage
    for offset in [Vector2(1.6,-1.2),Vector2(-1.4,-1.3),Vector2(-2.,.1),Vector2(1.5,.25),Vector2(0,-2.8)]:
        var at: Vector2 = db.player+offset.rotated(-stage.yaw)
        var pixel: Vector2 = stage.camera.unproject_position(Vector3(at.x,0.,at.y))
        if not root.get_visible_rect().grow(-70.).has_point(pixel) or tour._card.get_global_rect().grow(48.).has_point(pixel) or stage.pick(pixel,"drop"): continue
        if game.mode == "build":
            game.builder.motion(pixel)
            if game.builder.reason or not game.builder.patch: continue
        elif db.change({"put":[db.create(kind,"",at)]},false,true): continue
        return pixel
    check(false,"A clear practice spot is available")
    return root.get_visible_rect().get_center()


func _drag_item(at: Vector2) -> void:
    var start: Vector2 = tour._card.sample.get_global_rect().get_center()
    for down in [true,false]:
        var button := InputEventMouseButton.new()
        button.pressed = down
        button.button_index = MOUSE_BUTTON_LEFT
        button.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        button.position = start if down else at
        button.global_position = button.position
        root.push_input(button,true)
        if down:
            var motion := InputEventMouseMotion.new()
            motion.position = at
            motion.global_position = at
            motion.relative = at-start
            motion.button_mask = MOUSE_BUTTON_MASK_LEFT
            root.push_input(motion,true)
            await _pause(.22)
            check(game.carry.dragging and game.builder.lines.visible,"Dragging a sample reveals the placement grid")
        await _pause(.35)


func _drops() -> void:
    var before = db.revision
    await _capture("file")
    check(tour._card.sample.get_global_rect().end.x<=tour._card._cue.get_global_rect().position.x,
        "The draggable tile leaves room for the instructions")
    await click(tour._card.sample)
    check(not game.carry.source and not tour._achieved,"A click cannot count as a drop")
    await _drag_item(tour._card._title.get_global_rect().get_center())
    check(not tour._achieved and not tour._sample and not game.builder.lines.visible,"An invalid drop invites a retry")
    await _drag_item(_open_pixel("paper"))
    await _wait_done("Pip.txt lands on valid open ground")
    if not tour._achieved: return
    await _next(Tour.Step.PARCEL)
    await _drag_item(_open_pixel("chair"))
    check(tour._sample.get("packed",false) and not tour._achieved,"A furniture drop makes a box, not a finished chair")
    if not tour._sample: return
    await _capture("parcel")
    await hit(tour._sample_point)
    await _pause(.48)
    check(game.mode=="build" and game.builder.kind=="chair","Clicking the practice box opens Builder")
    await keyboard(KEY_ESCAPE)
    await _pause(.36)
    check(not game.mode and not tour._achieved and tour._sample.get("packed",false),"Cancelling restores the practice box")
    await click(tour._card._action)
    await _pause(.5)
    await hit(_open_pixel("chair"))
    await _wait_done("Place a full-size practice chair")
    await _next(Tour.Step.BUILD)
    check(db.revision==before and not game.builder.ghosts.visible,"Sample drops leave the save and personal files alone")


func _orbit(start := Vector2.INF, movement := Vector2(152,0)) -> void:
    if not start.is_finite(): start = root.get_visible_rect().get_center()
    for down in [true,false]:
        var button := InputEventMouseButton.new()
        button.button_index = MOUSE_BUTTON_RIGHT
        button.pressed = down
        button.position = start if down else start + movement
        button.global_position = button.position
        root.push_input(button,true)
        if down:
            var motion := InputEventMouseMotion.new()
            motion.relative = movement
            motion.position = start + motion.relative
            motion.global_position = motion.position
            motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
            root.push_input(motion,true)
        # A timer can send the drag after _process, just before the current draw.
        await process_frame
        await RenderingServer.frame_post_draw
        if down and movement.x>130:
            check(tour.step==Tour.Step.ORBIT and "Release" in tour._card._cue.text,
                "The guide acknowledges the drag before release · "+tour._card._cue.text)


func _panel(page: String, next: int, close_name := "WindowClose") -> void:
    var target: Control = tour._target
    check(is_instance_valid(target) and target.is_visible_in_tree(),"The guide points at the real " + page + " button")
    if not is_instance_valid(target): return
    await click(target)
    await _pause(.28)
    var close: Control = tour._target
    check(game.mode==page and is_instance_valid(close) and close.name==close_name,
        "The " + page + " panel opens and cues its close button")
    await _capture(page)
    if is_instance_valid(close): await click(close)
    await _wait_step(next,"Closing " + page + " reveals the next tool")


func _full_hud() -> bool:
    return (game.ui.quickbar.visible
        and game.ui.shortcuts._top.visible and game.ui.shortcuts._bottom.visible)


func _wait_step(expected: int, description: String, timeout := 5500) -> void:
    var deadline := Time.get_ticks_msec() + timeout
    while tour.step != expected and Time.get_ticks_msec() < deadline: await process_frame
    await _pause(.26)
    check(tour.step==expected,description)


func _pause(seconds: float) -> void:
    await create_timer(seconds).timeout
