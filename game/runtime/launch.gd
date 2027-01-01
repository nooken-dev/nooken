extends Node
## Draw a small scene first, then load the game and its shared dependencies.
const Screen := preload("res://ui/launch_screen.gd")
const InstallChoice := preload("res://ui/install_choice.gd")
const Logs := preload("res://ui/debug_console/logs.gd")
const Config := preload("res://config/game_config.gd")
const Platform := preload("res://desktop/platform.gd")
const Windows := preload("res://runtime/window_layout.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const TutorialPackage := preload("res://plugins/host/tutorial_package.gd")
const GAME := "res://runtime/island.gd"
# Island preloads whose dependencies are independent of RESOURCES.
# Stage, sound and the plugin manager reach queued imports. Loading them
# here could block a frame or create a cyclic ResourceLoader wait.
const INDEPENDENT_SCRIPTS := [
    # Split the dock and workspace across frames before loading monitors.gd.
    "res://desktop/desktop_keys.gd", "res://desktop/desktop_palette.gd",
    "res://desktop/flat_window.gd", "res://desktop/dock_layout.gd", "res://desktop/window_dock.gd",
    # The HUD and workspace share app shortcuts.
    "res://ui/hud_shortcuts.gd", "res://desktop/workspace.gd", "res://desktop/monitors.gd",
    "res://runtime/state.gd", "res://ui/hud.gd",
    "res://runtime/build.gd", "res://ui/catalog.gd", "res://desktop/companion_displays.gd"
]
const RESOURCES := [
    # Queue the slowest actor imports first so they can overlap the rest of the batch.
    "res://world/people/bramble.glb","res://world/people/kitt_albedo.jpg","res://world/people/kitt_normal.jpg",
    "res://world/people/player.glb","res://world/people/kitt_portal.glb","res://world/people/otter.glb",
    "res://world/people/auk.glb","res://world/scenery/house.glb","res://world/scenery/shop.glb",
    "res://world/scenery/headland.glb","res://audio/meadow.ogg","res://audio/shore.ogg",
    "res://assets/art/miniatures0.png"
]
var qa_path := ""
var session_profile := ""
var onboarding_profile := ""
var reopen_system_settings := false


func _ready() -> void:
    Logs.start()
    var window := get_window()
    window.title = L10n.text("Nooken")
    if DisplayServer.get_name() == "Wayland" and OS.get_environment("NOOKEN_DEDICATED_DESKTOP") == "1":
        # The island is the tiled desktop. Floating apps must be able to draw above it.
        window.mode = Window.MODE_WINDOWED
        window.borderless = true
    _launch.call_deferred()


func _launch() -> void:
    var tree := get_tree()
    # Keep the experiment independent of island saves, onboarding and asset loading.
    if "--white-sandbox" in OS.get_cmdline_user_args():
        var sandbox: Node = load("res://sandbox/sandbox.tscn").instantiate()
        sandbox.qa_path = qa_path
        tree.root.add_child(sandbox)
        tree.current_scene = sandbox
        queue_free()
        return
    var config := Config.active()
    if not config:
        config = Config.new()
        config.name = "MasterConfig"
    var directory := Platform.session_folder(qa_path,session_profile)
    config.use_profile(onboarding_profile if onboarding_profile else directory)
    if not config.is_inside_tree(): tree.root.add_child(config)
    L10n.start(directory, onboarding_profile)
    get_window().min_size = Windows.configured_minimum()
    var destination := onboarding_profile
    var profile := Platform.profile()
    var normal_launch := qa_path.is_empty() and session_profile.is_empty() and not Platform.diagnostic_profile(qa_path)
    if normal_launch and DisplayServer.get_name() != "headless":
        var host_profile := Platform.host_path(profile)
        var onboarding: bool = not profile.is_empty() and not FileAccess.file_exists(host_profile.path_join("island.json")) \
            and not FileAccess.file_exists(host_profile.path_join("island.last.json")) \
            and not StartupChoices.read(profile).get("onboarding", false)
        var trial: bool = onboarding and Platform.portable_trial() and OS.has_environment("NOOKEN_PORTABLE_CHOICE_FILE") \
            and Config.flag("game.session", "install_prompt_enabled", true)
        if onboarding and Config.flag("game.session", "tutorial_enabled", true) and TutorialPackage.entry():
            destination = profile
            session_profile = profile.path_join("Tutorial")
            L10n.start(session_profile, destination)
        if trial or InstallChoice.should_offer(profile):
            var choice := InstallChoice.new()
            choice.portable = trial
            add_child(choice)
            await choice.finished
            choice.hide()
            choice.queue_free()
    var screen: Screen
    var assets: Array[Resource] = []
    var scripts_ok := true
    if DisplayServer.get_name() != "headless":
        screen = Screen.new()
        add_child(screen)
        await RenderingServer.frame_post_draw
        scripts_ok = await _prefetch(screen, assets)
    # Finish the graph only after all threaded requests have been collected.
    var script := load(GAME) as Script
    if not scripts_ok or not script or not script.can_instantiate():
        if screen: screen.failed(L10n.text("Nooken couldn’t load its game resources."))
        else: get_tree().quit(2)
        return
    var game: Node = script.new()
    game.game_config = config
    game.qa_path = qa_path
    game.session_profile = session_profile
    game.onboarding_destination = destination
    if reopen_system_settings:
        game.started.connect(game.open.bind("settings", {"category":"system"}), CONNECT_ONE_SHOT)
    if screen:
        remove_child(screen)
        game.add_child(screen)
        game.startup = screen
        game.startup_assets = assets
    name = "Launcher"
    game.name = "Nooken"
    tree.root.add_child(game)
    tree.current_scene = game
    queue_free()


func _prefetch(screen: Screen, assets: Array[Resource]) -> bool:
    var pending: Array[String] = []
    var first_update := true
    var next_script := 0
    var scripts_ok := true
    for path: String in RESOURCES:
        if ResourceLoader.load_threaded_request(path) == OK: pending.append(path)
    while not pending.is_empty():
        for index in range(pending.size()-1,-1,-1):
            var path := pending[index]
            if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
            var resource := ResourceLoader.load_threaded_get(path)
            if resource: assets.append(resource)
            pending.remove_at(index)
        screen.progress(L10n.text("Loading game resources…"),.28*(1.-float(pending.size())/RESOURCES.size()))
        if pending.is_empty(): break
        # We enter from frame_post_draw. Let the first progress update draw
        # before starting scripts, then poll again on the next process frame.
        if first_update:
            first_update = false
            await RenderingServer.frame_post_draw
        elif scripts_ok and next_script < INDEPENDENT_SCRIPTS.size():
            # Scripts can initialize shared rendering resources. Warm at most
            # one per process frame on the main thread while imports run.
            var dependency := load(INDEPENDENT_SCRIPTS[next_script]) as Script
            scripts_ok = dependency != null and dependency.can_instantiate()
            next_script += 1
        await get_tree().process_frame
    return scripts_ok
