extends Node
## Draw a small scene first, then load the game and its shared dependencies.
const Screen := preload("res://ui/launch_screen.gd")
const InstallChoice := preload("res://ui/install_choice.gd")
const Logs := preload("res://ui/debug_console/logs.gd")
const Config := preload("res://config/game_config.gd")
const Platform := preload("res://desktop/platform.gd")
const Windows := preload("res://runtime/window_layout.gd")
const GAME := "res://runtime/island.gd"
const RESOURCES := [
    "res://world/people/player.glb","res://world/people/kitt_portal.glb","res://world/people/otter.glb",
    "res://world/people/puffin.glb","res://world/scenery/house.glb","res://world/scenery/shop.glb",
    "res://world/scenery/headland.glb","res://audio/meadow.ogg","res://audio/shore.ogg",
    "res://assets/art/miniatures0.png"
]
var qa_path := ""
var session_profile := ""


func _ready() -> void:
    Logs.start()
    get_window().title = "GameOS · Puffin Bay"
    _launch.call_deferred()


func _launch() -> void:
    var tree := get_tree()
    var config := Config.active()
    if not config:
        config = Config.new()
        config.name = "MasterConfig"
    config.use_profile(Platform.session_folder(qa_path,session_profile))
    if not config.is_inside_tree(): tree.root.add_child(config)
    get_window().min_size = Windows.configured_minimum()
    if qa_path.is_empty() and session_profile.is_empty() and not Platform.diagnostic_profile(qa_path) \
            and InstallChoice.should_offer(Platform.profile()):
        var choice := InstallChoice.new()
        choice.profile = Platform.profile()
        add_child(choice)
        await choice.finished
        choice.queue_free()
    var screen: Screen
    var assets: Array[Resource] = []
    if DisplayServer.get_name() != "headless":
        screen = Screen.new()
        add_child(screen)
        await RenderingServer.frame_post_draw
        assets = await _prefetch(screen)
    # The script graph initializes shared rendering resources. Keep its
    # initialization on the main thread and prefetch the imported data instead.
    var script := load(GAME) as Script
    if not script or not script.can_instantiate():
        if screen: screen.failed("Puffin Bay couldn’t load its game resources.")
        else: get_tree().quit(2)
        return
    var game: Node = script.new()
    game.game_config = config
    game.qa_path = qa_path
    game.session_profile = session_profile
    if screen:
        remove_child(screen)
        game.add_child(screen)
        game.startup = screen
        game.startup_assets = assets
    name = "Launcher"
    game.name = "PuffinBay"
    tree.root.add_child(game)
    tree.current_scene = game
    queue_free()


func _prefetch(screen: Screen) -> Array[Resource]:
    var pending: Array[String] = []
    var assets: Array[Resource] = []
    for path: String in RESOURCES:
        if ResourceLoader.load_threaded_request(path) == OK: pending.append(path)
    while not pending.is_empty():
        for index in range(pending.size()-1,-1,-1):
            var path := pending[index]
            if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
            var resource := ResourceLoader.load_threaded_get(path)
            if resource: assets.append(resource)
            pending.remove_at(index)
        screen.progress("Loading game resources…",.28*(1.-float(pending.size())/RESOURCES.size()))
        if not pending.is_empty(): await get_tree().process_frame
    return assets
