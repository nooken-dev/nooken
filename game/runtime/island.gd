extends Node
## One application owns all native handles. A scene swap
## replaces only the visible props, never desktop app or playback sessions.
const U=preload("res://ui/paint.gd")
const Links=preload("res://features/board/cards.gd")
const Props=preload("res://world/props.gd")
const AppSessions=preload("res://desktop/app_sessions.gd")
const Files=preload("res://desktop/file_picker.gd")
const SharePicker=preload("res://desktop/share_picker.gd")
const Screenshots=preload("res://desktop/screenshot.gd")
const LaunchScreen := preload("res://ui/launch_screen.gd")
const Platform := preload("res://desktop/platform.gd")
const Config := preload("res://config/game_config.gd")
const MenuBook := preload("res://ui/menu_book.gd")
const IslandInput := preload("res://runtime/island_input.gd")
const GraphicsLab := preload("res://ui/graphics_lab.gd")
const GraphicsEffects := preload("res://world/graphics_effects.gd")
const HOST_APP_PAGES := ["app_library", "linux_apps", "linux_app", "linux_window",
    "linux_agent", "mac_finder", "mac_terminal", "browser", "editor", "t3"]
const SYSTEM_FILE_EXTENSIONS := ["pdf", "csv", "tsv", "xls", "xlsx", "xlsm", "ods", "numbers"]
var game_config: Config
var shell_open_browser: Callable = OS.shell_open
var shell_open_file: Callable = _launch_system_file
var db=preload("res://runtime/state.gd").new()
var feeds=preload("res://desktop/feeds.gd").new()
var monitors=preload("res://desktop/monitors.gd").new()
var windows=preload("res://runtime/window_layout.gd").new()
var displays := preload("res://runtime/display_outputs.gd").new()
var companions := preload("res://desktop/companion_displays.gd").new()
var battery_saver := preload("res://runtime/battery_saver.gd").new()
var world_rendering := preload("res://runtime/world_rendering.gd").new()
var work_focus=preload("res://desktop/work_focus.gd").new()
var stage=preload("res://world/stage.gd").new()
var ui=preload("res://ui/hud.gd").new()
var graphics_lab: GraphicsLab
var _graphics_dirty := false
var carry=preload("res://runtime/carry.gd").new()
var builder=preload("res://runtime/build.gd").new()
var build_ui=preload("res://ui/catalog.gd").new()
var service=preload("res://runtime/services.gd").new()
var sound=preload("res://audio/sound.gd").new()
var plugins := preload("res://plugins/host/manager.gd").new()
var locations := preload("res://runtime/locations.gd").new()
var catalog:Dictionary
var pages:Dictionary={}
var modules:Dictionary={}
var mode:=""
var args:Dictionary={}
var trail:Array=[]
var busy:=false
var initialized:=false
var auto_save:=0.
var _auto_save_seconds:=18.
var _session_audio_gain := 1.
var _clock_seconds:=30.
var _keyboard_orbit_rate:=1.92
var orbit_drag_threshold:=5.
var qa_path:=""
var session_profile:=""
var onboarding_destination := ""
var focus_id:=""
var mouse_id:=""
var _resting_cursor:=Vector2.INF
var _pointer:=Vector2.INF
var moving_view:=false
var view_start:=Vector2.ZERO
var drag_total:=0.
var mini_camera:=false
var force_input:=false
var _app_drop:Dictionary={}
var quittable:=false
var checking_quit:=false
var errors:=[]
var power_time:=0.
var wall_clock_mode:="Day"
var last_rect:=Vector2.ZERO
var startup:LaunchScreen
var startup_assets: Array[Resource] = []
var file_picker
var share_picker
var _screenshots
signal screen_change(previous:String,next:String)
signal started
signal tick(delta:float)
signal applied_settings
signal item_used(kind:String)

func _ready():
    preload("res://ui/debug_console/logs.gd").start()
    if not game_config: game_config = Config.new()
    game_config.use_profile(onboarding_destination if onboarding_destination else Platform.session_folder(qa_path,session_profile))
    if not game_config.is_inside_tree(): add_child(game_config)
    L10n.start(Platform.session_folder(qa_path,session_profile), onboarding_destination)
    _configure_gameplay()
    Config.watch(self,["game.session","world.camera","world.time"],_configure_gameplay)
    get_tree().auto_accept_quit=false
    var win=get_window()
    win.title=L10n.text("Nooken Trial") if Platform.trial() else L10n.text("Nooken")
    win.min_size=windows.configured_minimum()
    if not startup and DisplayServer.get_name()!="headless":
        startup = LaunchScreen.new()
        add_child(startup)
    _boot.call_deferred()

func _boot():
    await _loading(L10n.text("Opening your island…"),.30)
    var mac_check:bool=OS.get_name()=="macOS" and "--verify-mac-window" in OS.get_cmdline_user_args()
    var diagnostic := Platform.diagnostic_profile(qa_path)
    if diagnostic:
        var temp=OS.get_environment("NOOKEN_WAYLAND_QA") if preload("res://desktop/platform.gd").hosted() else OS.get_environment("TEMP")
        if temp.is_empty():temp=OS.get_user_data_dir()
        qa_path=temp.path_join("NookenChecks").path_join(str(Time.get_unix_time_from_system())+"-"+str(randi()))
        print("Diagnostic profile ",qa_path)
    var directory := Platform.session_folder(qa_path,session_profile)
    var practice := not onboarding_destination.is_empty()
    game_config.use_profile(onboarding_destination if practice else directory)
    var test_practice := not qa_path.is_empty() and "--test-tutorial" in OS.get_cmdline_user_args()
    var problem:String=db.setup(directory, practice or test_practice)
    if problem and session_profile and not practice:
        push_error(problem)
        session_profile = ""
        game_config.use_profile(_main_profile())
        db = preload("res://runtime/state.gd").new()
        problem = db.setup(_main_profile())
        if not problem: db.warning = "Couldn’t open the test save. Returned to your main save."
    if problem:
        if startup: startup.failed(problem)
        printerr(problem)
        if diagnostic or not startup: get_tree().quit(2)
        return
    if not practice:
        L10n.apply(db.settings)
    U.apply_theme(U.theme_mode(db.settings),U.accent_mode(db.settings))
    get_window().theme = U.theme()
    catalog=db.catalog
    locations.setup(self)
    windows.setup(get_window(),db.settings,not qa_path.is_empty())
    set_vsync(db.vsync_enabled())
    await _loading(L10n.text("Building the island…"),.45)
    add_child(sound)
    sound.setup()
    U.audio=weakref(sound)
    stage.sound=sound
    add_child(stage)
    stage.setup(db)
    stage.footpath.blocked.connect(func(message:String):toast(message,"location"))
    await _loading(L10n.text("Preparing tools and controls…"),.66)
    add_child(service)
    service.setup(db,not qa_path.is_empty())
    displays.setup(self)
    if not service.qa: await displays.restore()
    var native_wayland: bool = not service.qa and OS.get_name() == "Linux" and DisplayServer.get_name() == "Wayland" \
            and not OS.has_environment("NOOKEN_WSLG") and not OS.has_environment("WSL_DISTRO_NAME") \
            and not OS.has_environment("WSL_INTEROP") and not OS.has_environment("SSH_CONNECTION")
    if native_wayland:
        battery_saver.setup(service.request)
    service.notice.connect(_arrival)
    service.landed.connect(_landed)
    add_child(builder)
    builder.setup(self)
    build_ui.setup(self)
    apply_settings()
    add_child(ui)
    carry.setup(self)
    ui.setup(self)
    add_child(feeds)
    feeds.setup(self)
    add_child(monitors)
    monitors.setup(self,feeds)
    add_child(companions)
    companions.setup(self)
    install("devices","res://ui/devices.gd")
    install("computer","res://ui/computer.gd")
    install("ambience", "res://audio/ambience.gd")
    add_child(plugins)
    plugins.setup(self)
    if feeds.nested:install("app_library","res://desktop/app_library.gd")
    install("pockets","res://ui/pockets.gd")
    install("debug_console","res://ui/debug_console/panel.gd")
    install("display","res://ui/display.gd")
    install("organize","res://ui/organize.gd")
    install("archive","res://ui/archive.gd")
    install("workshop","res://ui/workshop.gd")
    install("plans","res://ui/plans.gd")
    install("drawer","res://ui/project_drawer.gd")
    install("board","res://ui/board.gd")
    install("travel","res://ui/travel.gd")
    install("location_directory","res://ui/location_directory.gd")
    install("screens","res://ui/screens.gd")
    install("conference_tv","res://features/objects/furniture/conference_tv.gd")
    install("island_view","res://ui/island_view.gd")
    install("t3","res://ui/t3_desk.gd")
    install("media","res://runtime/playback.gd")
    install("options","res://ui/options.gd")
    install("quick_find","res://ui/quick_find.gd")
    install("crew","res://world/crew.gd")
    work_focus.setup(self)
    locations.restore()
    plugins.changed.connect(ui.reveal_hud)
    # Resolve saved app IDs before a shortcut or corner can open a profile.
    if feeds.nested and modules.app_library.pending:await modules.app_library.indexed
    startup_assets.clear()
    if startup:
        await _loading(L10n.text("Warming graphics…"),.86)
        await _prepare_startup_graphics()
        await startup.finish()
        startup = null
    get_window().files_dropped.connect(receive_files)
    get_viewport().size_changed.connect(_resized)
    world_rendering.setup(get_viewport())
    stage.regenerated.connect(_wake_rendering)
    db.changed.connect(func(_ids: Array, _tiles: Array): _wake_rendering())
    db.link_icons.loaded.connect(func(_site: String, _icon: Texture2D): _wake_rendering())
    Config.watch(self,["world.rendering"],_reload_world_rendering)
    initialized=true
    var collection_poll := Timer.new()
    collection_poll.wait_time = 1.0
    collection_poll.ignore_time_scale = true
    collection_poll.timeout.connect(refresh_shared_objects)
    add_child(collection_poll)
    collection_poll.start()
    Config.watch(self,["preferences.world","preferences.display","preferences.sound",GraphicsEffects.SECTION,"world.time","profile"],_reload_preferences)
    Config.watch(self,["display.window"],_reload_window_settings)
    windows.apply_minimum()
    _reload_preferences()
    if native_wayland and db.native.has_method("session_lock_state"):
        var session_pause := preload("res://desktop/session_pause.gd").new()
        session_pause.setup(self, db.native.session_lock_state, db.native.session_lock_render_idle)
        add_child(session_pause)
    if DisplayServer.get_name() != "headless" and (
            "--test-tutorial" in OS.get_cmdline_user_args() or (qa_path.is_empty() and Config.flag("game.session","tutorial_enabled",true))):
        ui.start_tutorial()
    ui.shortcuts.start()
    if qa_path.is_empty() and "--desktop-lab" in OS.get_cmdline_user_args():
        monitors.prepare_screens()
        if not ui.teaching():
            if feeds.nested:
                toast(L10n.text("Ctrl + Alt + Space opens Launcher    ·    Ctrl + Alt + / shows shortcuts") if monitors.workspace.keys.alternate() else L10n.text("Super + Space opens Launcher    ·    Super + K shows shortcuts"), "keyboard")
            else:
                var hints := plugins.call_hook(&"desktop_start_hint")
                var hint: Array = hints.front() if not hints.is_empty() else ["F8 opens apps and windows.", "desktop_browser"]
                toast(hint[0], hint[1])
    if qa_path.is_empty() and preload("res://desktop/platform.gd").wayland():
        var agent_bridge = load("res://desktop/agent_bridge.gd").new()
        add_child(agent_bridge)
        agent_bridge.setup(self)
    print("Nooken island ready (save revision %d)"%db.revision)
    started.emit()
    if OS.get_name()=="macOS" and (qa_path.is_empty() or (mac_check and "--native-desktop" in OS.get_cmdline_user_args())):
        monitors.start_mac_desktop()
    var first_window := Config.text("display.window","fullscreen_at_start","auto",["auto","on","off"])
    if qa_path.is_empty():
        if first_window != "auto": windows.fullscreen(first_window == "on")
        elif OS.get_name()=="macOS" and db.settings.get("fullscreen",true): windows.fullscreen(true)
    if diagnostic:
        var test=load("res://runtime/diagnostic.gd").new()
        add_child(test)
        if mac_check: test.mac_window.call_deferred(self)
        else: test.run.call_deferred(self)
    if db.warning:toast(db.warning,"help")
    elif db.debug_console_delivery:toast(L10n.text("Debug Console delivered to ")+db.title(db.debug_console_delivery),"bag")
    var player_ready := OS.get_environment("NOOKEN_PLAYER_READY")
    if not player_ready.is_empty():
        var ready := FileAccess.open(player_ready,FileAccess.WRITE)
        if ready: ready.store_string(OS.get_environment("NOOKEN_BUILD_REVISION"))
    if DisplayServer.get_name() != "headless" and not practice:
        _open_welcome_once()

func _open_welcome_once() -> void:
    if not db.settings.get("welcome_pending", false): return
    # Save before handing off to the browser so the next launch cannot open it again.
    db.settings.welcome_pending = false
    if not db.persist("settings", db.settings):
        db.settings.welcome_pending = true
        return
    var language: String = {"pt_BR": "pt/", "zh_CN": "zh/"}.get(TranslationServer.get_locale(), "")
    var url := "https://nooken.dev/" + language + "welcome/"
    if feeds.nested and not Platform.trial():
        open("browser", {"url": url})
    else:
        _open_default_browser(url)

func _open_default_browser(url: String) -> void:
    if shell_open_browser.call(url) != OK:
        toast(L10n.text("Could not open your default web browser."), "help")

func _loading(message: String, progress: float) -> void:
    if not startup: return
    startup.progress(message,progress)
    await get_tree().process_frame
    await RenderingServer.frame_post_draw

func _prepare_startup_graphics() -> void:
    await _warm_graphics()
    if not qa_path.is_empty() or db.graphics_quality_setting() != -1: return
    db.auto_graphics_quality = db.graphics_quality()
    if db.auto_graphics_quality == 0: return
    var target_fps := 60.
    var refresh := DisplayServer.screen_get_refresh_rate(get_window().current_screen)
    if refresh > 0. and db.vsync_enabled(): target_fps = minf(target_fps,refresh)
    if db.frame_limit() > 0: target_fps = minf(target_fps,db.frame_limit())
    # Allow a little headroom for display scheduling and isolated short spikes.
    var budget_ms := 1200. / target_fps
    while db.auto_graphics_quality > 0:
        if (await _startup_frame_time()) <= budget_ms: break
        await get_tree().process_frame
        db.auto_graphics_quality -= 1
        stage.apply_graphics()
        await RenderingServer.frame_post_draw

func _startup_frame_time() -> float:
    var frames: Array[float] = []
    var last := Time.get_ticks_usec()
    var deadline := last + 250000
    for _frame in range(6):
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        frames.append((now-last)*.001)
        last = now
        if now >= deadline: break
    frames.sort()
    return frames[floori(frames.size()*.5)]

func _warm_graphics() -> void:
    var rack: Node3D = stage.prepare_travel()
    plugins.call_hook(&"warm_graphics",[rack])
    var paths: Node3D = stage.footpath.prepare_draw()
    stage.weather.prepare_draw()
    var display := preload("res://desktop/monitor_surface.gd").new()
    rack.add_child(display)
    display.setup(0,db.area,func(_info):return null)
    display.scale = Vector3.ONE * .085
    display.position = Vector3(-.34,-.12,0.)
    var sample := preload("res://assets/badges/game.svg")
    display.warm(sample)
    var flat := TextureRect.new()
    flat.name = "StartupWindow"
    flat.texture = sample
    flat.size = sample.get_size()
    var clip := ShaderMaterial.new()
    clip.shader = preload("res://desktop/window_corners.gdshader")
    clip.set_shader_parameter("half_size",flat.size*.5)
    clip.set_shader_parameter("radius",12.)
    flat.material = clip
    ui.screen.add_child(flat)
    # The renderer needs a real draw with the current device and preset.
    # Remove samples before the curtain becomes translucent.
    await RenderingServer.frame_post_draw
    flat.queue_free()
    rack.queue_free()
    paths.queue_free()
    await get_tree().process_frame
    await RenderingServer.frame_post_draw

func install(key:String,path:String):
    if not ResourceLoader.exists(path):return
    var script=load(path)
    var instance=script.new()
    modules[key]=instance
    add_child(instance)
    instance.setup(self)

func desktop_workspace() -> String:
    return AppSessions.DESKTOP

func open_project(key: String, page := "", values := {}) -> void:
    if not db.projects.has(key): return
    if page in HOST_APP_PAGES and not allow_host_apps(): return
    close_all()
    if db.active!=key:
        db.active=key
        db.remember()
        ui.refresh_bar()
    if page: open(page,values,false)

func sync_world_render() -> void:
    _wake_rendering()
    if graphics_lab and (work_focus.active or monitors.is_focused()): close_graphics_lab()
    # A frameless app draws an opaque backing over the entire canvas,
    # including any letterboxing. Only Work Focus pauses audio and simulation.
    var space = monitors.workspace
    var showing: bool = space != null and space.showing
    stage.light.set_desktop(showing)
    var covered: bool = showing and space.covers_world()
    get_viewport().disable_3d = covered or work_focus.active or mode in [
        "t3","cinema"]
    battery_saver.set_world_visible(not get_viewport().disable_3d)


func _resized():
    if not initialized:return
    _wake_rendering()
    stage.light.resize_world()
    if graphics_lab: graphics_lab.refresh()
    last_rect=get_viewport().get_visible_rect().size
    carry.cancel()
    if mode=="display":modules.display.cancel()
    if mode=="build":build_ui.queue()

func set_vsync(enabled: bool) -> void:
    windows.set_vsync(enabled)

func _configure_gameplay() -> void:
    _auto_save_seconds = Config.number("game.session","autosave_seconds",18.,1.,600.)
    _clock_seconds = Config.number("world.time","update_seconds",30.,1.,600.)
    _keyboard_orbit_rate = Config.number("world.camera","keyboard_orbit_rate",1.92,0.,12.)
    orbit_drag_threshold = Config.number("world.camera","orbit_drag_threshold",5.,0.,64.)

func _reload_preferences() -> void:
    apply_settings()
    set_vsync(db.vsync_enabled())
    configure_battery_saver()

func _reload_window_settings() -> void:
    windows.apply_minimum()
    configure_battery_saver()

func configure_battery_saver() -> void:
    battery_saver.configure(Config.preferred(db.settings,"preferences.display","battery_saver",true),
        Config.integer("display.window","battery_frame_cap",60,30,120), db.frame_limit())

func _reload_world_rendering() -> void:
    world_rendering.configure()
    battery_saver.set_idle_poll_cap(0)


func _wake_rendering() -> void:
    world_rendering.wake()
    battery_saver.set_idle_poll_cap(0)


func _view_is_idle(free: bool, move: Vector2, outdoors: bool) -> bool:
    if not free or mode or graphics_lab or carry.dragging or moving_view or move or ui.teaching(): return false
    if get_viewport().disable_3d or get_viewport().get_camera_3d() != stage.camera:
        return false
    if monitors.workspace and monitors.workspace.showing: return false
    if not stage.view_at_rest(outdoors): return false
    if modules.conference_tv.projecting(): return false
    var media = modules.media
    if media.pip_visible or (media.is_movie and stage.nodes.has(media.device) and media.ready() and not media.waiting()):
        return false
    for screen in monitors.screens.values():
        if screen.is_visible_in_tree() and screen.panel.visible: return false
    return true


func configured_lighting() -> String:
    var mode := Config.text("preferences.world","lighting","saved").strip_edges().to_lower()
    for choice: String in ["Day","Sunset","Night","Local time"]:
        if choice.to_lower() == mode: return choice
    return ""

func apply_settings():
    _wake_rendering()
    U.reduced_motion = Config.preferred(db.settings,"preferences.display","reduced_motion",false)
    var lighting := configured_lighting()
    wall_clock_mode=lighting if lighting else db.settings.get("lighting","Day")
    var value=daylight()
    if absf(stage.night-value)>.002:stage.lighting(value)
    stage.apply_graphics()
    if graphics_lab: graphics_lab.refresh()
    stage.weather.set_weather(Config.preferred(db.settings,"preferences.world","weather","Clear",["Clear","Rain","Snow"]))
    apply_sound_settings()
    applied_settings.emit()

func apply_sound_settings() -> void:
    var mix := "preferences.sound"
    _apply_master_volume()
    sound.placement.enabled=Config.preferred(db.settings,mix,"directional",true)
    sound.footsteps=clampf(Config.preferred(db.settings,mix,"footsteps",1.),0.,1.)
    sound.set_mix(Config.preferred(db.settings,mix,"effects",.73),Config.preferred(db.settings,mix,"ambience",.57))
    plugins.call_hook(&"sound_settings")

func set_session_audio_gain(value: float) -> void:
    _session_audio_gain = value
    _apply_master_volume()
    if is_instance_valid(modules.get("media")): modules.media.set_session_gain(value)


func _apply_master_volume() -> void:
    # Work Focus owns the mute flag. The desktop lock scales the saved fader.
    var master := clampf(Config.preferred(db.settings,"preferences.sound","master",1.),0.,1.)
    AudioServer.set_bus_volume_linear(0,master * _session_audio_gain)


func daylight()->float:
    match wall_clock_mode:
        "Sunset":return Config.number("world.time","sunset_darkness",.53,0.,1.)
        "Night":return Config.number("world.time","night_darkness",.98,0.,1.)
        "Local time":
            var moment=Time.get_time_dict_from_system()
            var h:float=moment.hour+moment.minute/60.
            var dawn := Config.vector2("world.time","dawn_hours",Vector2(4.9,8.1))
            var dusk := Config.vector2("world.time","dusk_hours",Vector2(16.3,20.1))
            if not (0. <= dawn.x and dawn.x < dawn.y and dawn.y <= dusk.x and dusk.x < dusk.y and dusk.y <= 24.):
                dawn = Vector2(4.9,8.1)
                dusk = Vector2(16.3,20.1)
            return 1.-smoothstep(dawn.x,dawn.y,h)+smoothstep(dusk.x,dusk.y,h)
        _:return 0.

func _process(dt:float):
    if not initialized:return
    battery_saver.poll()
    ui.tick(dt)
    tick.emit(dt)
    auto_save+=dt
    power_time+=dt
    db.poll_preferences()
    if auto_save>_auto_save_seconds and not stage.flight.active and not db.settings_autosaving:
        save(true)
        auto_save=0.
    if work_focus.active:
        modules.crew.advance(dt,false)
        return
    if power_time>_clock_seconds:
        power_time=0.
        if wall_clock_mode=="Local time":stage.lighting(daylight())
    var menu_open:bool=feeds.nested and (monitors.workspace.palette.visible or monitors.workspace.dock.menu_has_focus())
    var free:bool=not busy and not _choosing_file() and not monitors.is_focused() and not menu_open and not monitors.spatial.busy() and (mode in ["","build","wire"])
    var move=Vector2.ZERO
    var owner=get_viewport().gui_get_focus_owner()
    if (free or stage.walking_travel()) and not carry.dragging and not (owner is LineEdit or owner is TextEdit or modules.debug_console.has_text_focus()) and (get_window().has_focus() or force_input) and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT) and not Input.is_key_pressed(KEY_META):
        var bindings = monitors.workspace.keys.bindings if feeds.nested else null
        var turn := 0.
        var arrows: bool = not graphics_lab or not graphics_lab.has_control_focus()
        if bindings:
            move = Vector2(float(bindings.walking("right",arrows)) - float(bindings.walking("left",arrows)),
                float(bindings.walking("backward",arrows)) - float(bindings.walking("forward",arrows)))
            turn = float(bindings.held("orbit_left")) - float(bindings.held("orbit_right"))
        else:
            var right := _held_stock_key("walk_right",KEY_D) or (arrows and Input.is_key_pressed(KEY_RIGHT))
            var left := _held_stock_key("walk_left",KEY_A) or (arrows and Input.is_key_pressed(KEY_LEFT))
            var backward := _held_stock_key("walk_backward",KEY_S) or (arrows and Input.is_key_pressed(KEY_DOWN))
            var forward := _held_stock_key("walk_forward",KEY_W) or (arrows and Input.is_key_pressed(KEY_UP))
            move = Vector2(float(right) - float(left),float(backward) - float(forward))
            turn = float(_held_stock_key("orbit_left",KEY_Q))-float(_held_stock_key("orbit_right",KEY_R))
        if free and ui.teaching():
            if not ui.tutorial.practicing(ui.Tutorial.Step.WALK): move = Vector2.ZERO
            elif move != Vector2.ZERO: ui.tutorial.use_keyboard()
            if not ui.tutorial.practicing(ui.Tutorial.Step.KEYS): turn = 0.
        if free and not stage.editing:
            var angle: float = dt * _keyboard_orbit_rate * turn
            stage.orbit += angle
            if ui.teaching() and not mode: ui.tutorial.keyboard_turn(angle)
    modules.crew.advance(dt)
    stage.tick(dt,move,Input.is_key_pressed(KEY_SHIFT))
    stage.footpath.perform()
    modules.crew.render()
    if world_rendering.enabled():
        var outdoors: bool = db.outdoors(db.area)
        battery_saver.set_idle_poll_cap(world_rendering.pace(_view_is_idle(free,move,outdoors),outdoors))
    if carry.dragging:
        carry.follow()
        return
    if free:
        var p=get_viewport().get_mouse_position()
        var over_control:=blocks_pointer()
        if mode=="build":
            if builder.dragging:p=builder.stroke_pointer
            elif builder.marquee.active and _pointer.is_finite():p=_pointer
            builder.motion(p,over_control and not builder.dragging)
        elif mode=="wire":
            modules.workshop.point(p,over_control or moving_view)
        elif stage.ride:
            mouse_id=""
            focus_id=stage.ride.id
            stage.interest=""
            ui.hover("",focus_id,p)
        elif mode=="":
            if monitors.hovering(p):
                mouse_id=""
                focus_id=""
                stage.interest=""
                ui.hover("","",p)
                return
            if p.distance_squared_to(_resting_cursor)>4.:_resting_cursor=Vector2.INF
            mouse_id="" if over_control or moving_view or _resting_cursor.is_finite() else stage.pick(p)
            focus_id=stage.nearby()
            stage.interest=interaction_target()
            ui.hover(mouse_id if stage.interest==mouse_id else "",focus_id,p)

## The screenshot tool, made the first time it is used.
func screenshots():
    if not _screenshots:
        _screenshots=Screenshots.new()
        add_child(_screenshots)
        _screenshots.setup(self)
    return _screenshots

func blocks_pointer()->bool:
    var control=get_viewport().gui_get_hovered_control()
    return control!=null and control.mouse_filter!=Control.MOUSE_FILTER_IGNORE

# The live preview belongs to the play HUD. Carry only the editor's selection
# out of the menu. Values are already in the shared graphics preferences.
func open_graphics_lab() -> void:
    if graphics_lab or not initialized or busy or stage.flight.active: return
    var selection := args if mode == "visual_effects" else {}
    if mode: close_all()
    _wake_rendering()
    graphics_lab = GraphicsLab.new()
    ui.floating.add_child(graphics_lab)
    graphics_lab.close_requested.connect(close_graphics_lab)
    graphics_lab.values_changed.connect(set_graphics_effects)
    graphics_lab.compare_changed.connect(_preview_graphics_preset)
    stage.regenerated.connect(graphics_lab.refresh)
    graphics_lab.setup(self,selection)

func set_graphics_effects(overrides: Dictionary) -> void:
    if overrides.is_empty(): db.settings.erase(GraphicsEffects.KEY)
    else: db.settings[GraphicsEffects.KEY] = overrides
    _graphics_dirty = true
    stage.apply_graphics()

func _preview_graphics_preset(show_preset: bool) -> void:
    stage.preview_preset = show_preset
    stage.apply_graphics()

func close_graphics_lab() -> void:
    if not graphics_lab: return
    stage.regenerated.disconnect(graphics_lab.refresh)
    graphics_lab.hide()
    graphics_lab.queue_free()
    graphics_lab = null
    if stage.preview_preset: _preview_graphics_preset(false)
    _save_graphics_effects()

func _save_graphics_effects() -> void:
    # Autosave sees the live values. Avoid a disk write on every slider step.
    if _graphics_dirty:
        db.remember(true)
        _graphics_dirty = false

func set_visor(equipped:bool,save_now:=true) -> bool:
    return monitors.request_spatial_view(equipped,save_now)

func open_desktop():
    if not initialized or busy:return
    if not allow_host_apps():return
    var space = monitors.workspace
    var owner: String = space.launch_owner() if space else ""
    # F8 manages the same windows as the island dock and headset. With no
    # active desk it still opens personal apps, as does the regular launcher.
    if space and not mode and not space.ids(space.computer).is_empty(): owner = space.computer
    if mode:close_all()
    if space: space.pick(owner)
    else: monitors.open_desktop()

func allow_host_apps() -> bool:
    if not Platform.trial(): return true
    if mode != "trial_apps": open("trial_apps")
    return false

## Travel suspends the hosted client's keyboard while keeping its surface visible.
## Its controls need the same priority for drawing and for input.
func travel_over_app() -> bool:
    return feeds.nested and monitors.mode == monitors.Mode.USE and mode in work_focus.TRAVEL_PANELS

func _input(event:InputEvent):
    if not event is InputEventMouseMotion or not event.relative.is_zero_approx():
        _wake_rendering()
    if event is InputEventMouse:_pointer=event.position
    if is_instance_valid(share_picker) and share_picker.routes_pointer(event):return
    if _screenshots and _screenshots.routes(event):
        get_viewport().set_input_as_handled()
        return
    # A drag that started on bare ground owns its release, even over a
    # window or the HUD. Never turn an app or inventory drag into a walk.
    if initialized and stage.footpath.held:
        if busy or mode or moving_view or _choosing_file() or monitors.is_focused() or work_focus.active or (feeds.nested and monitors.workspace.palette.visible):
            stage.footpath.cancel()
        elif event is InputEventMouseMotion:
            if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
                if not blocks_pointer():stage.footpath.drag(event.position)
            else:stage.footpath.release()
            consume()
            return
        elif event is InputEventMouseButton:
            if event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
                stage.footpath.release(Vector2.INF if blocks_pointer() else event.position)
                consume()
                return
            if event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:stage.footpath.release(Vector2.INF,false)
    if initialized and stage.flight.active:
        if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
            stage.flight.finish()
        consume()
        return
    if not initialized:return
    if companions.primary_input(event):
        consume()
        return
    if busy:
        if stage.walking_travel() and stage.travel_director.travel_input(event): consume()
        return
    if _choosing_file():return
    var custom: bool = feeds.nested and monitors.workspace.keys.bindings != null
    if graphics_lab:
        if event is InputEventMouse and not moving_view and not carry.source and graphics_lab.contains_point(event.position):
            return
        if event is InputEventKey:
            if graphics_lab.dropdown_open(): return
            if graphics_lab.has_control_focus() and event.keycode in [KEY_TAB,KEY_SPACE,KEY_ENTER,KEY_KP_ENTER,
                    KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN,KEY_HOME,KEY_END,KEY_PAGEUP,KEY_PAGEDOWN]:
                # A rebound preview shortcut can share a key with slider or focus navigation.
                if not custom or monitors.workspace.keys.bindings.lookup(event) != "graphics_lab": return
    if ui.teaching():
        if ui.tutorial.gui_input_only(event):return
        if ui.tutorial.blocks_shortcut(event):
            consume()
            return
    if event is InputEventKey and ui.shortcuts.overflow_open():
        if event.is_action_pressed("ui_cancel"):
            ui.shortcuts.close_overflow()
            consume()
        return
    if event is InputEventKey and modules.debug_console.route_key(event):return
    var travel_panel := travel_over_app()
    if feeds.nested:
        var workspace = monitors.workspace
        if event is InputEventKey and workspace.dock.menu_has_focus():
            # Releases paired with a press already sent to the app belong
            # to that app. handle() filters out unmatched key releases.
            if not event.pressed and monitors.app_has_keyboard(): monitors.handle(event)
            if event.is_action_pressed("ui_cancel"):
                workspace.dock.close_focused_menu()
                consume()
            return
        if workspace.keys.handle(event):
            consume()
            return
        if mode=="quick_find":
            if event is InputEventKey and event.pressed and modules.quick_find.shortcut(event):consume()
            return
        if workspace.palette.visible or (work_focus.active and not mode and not monitors.is_focused()):return
        if event is InputEventKey:
            # The desktop has arbitrated its shortcuts. A focused Wayland
            # client owns the remaining keys, including both edges of Escape.
            if not travel_panel and monitors.app_has_keyboard():
                if monitors.handle(event):consume()
                return
            if custom:
                event = workspace.keys.island_event(event)
                if not event:return
            elif not mode and workspace.keys.altgr(event):return
    if not mode and event is InputEventKey and event.pressed and not event.echo and not event.is_command_or_control_pressed() and not event.alt_pressed:
        if true in plugins.call_hook(&"before_desktop_shortcut",[event]):
            consume()
            return
        if not custom and event.keycode==KEY_F8:
            open_desktop()
            consume()
            return
        if not custom and event.keycode==KEY_F9:
            feeds.toggle_stats()
            consume()
            return
    if not travel_panel:
        if monitors.handle(event):
            consume()
            return
        if monitors.is_focused():return
    if mode=="display" and modules.display.input(event):
        consume()
        return
    if carry.input(event):
        consume()
        return
    if event is InputEventMouseButton:
        if not event.pressed and event.button_index==MOUSE_BUTTON_RIGHT and moving_view:
            moving_view=false
            var tapped:=drag_total<orbit_drag_threshold and view_start.distance_to(event.position)<orbit_drag_threshold
            if tapped and mode=="" and not ui.teaching():
                var id=stage.pick(event.position)
                var character: Dictionary = stage.interactive_character(id)
                if character:
                    use_world(id)
                    consume()
                elif id.begins_with("@") and modules.crew.options(id.substr(1),event.position):
                    consume()
                elif db.objects.has(id):
                    open_world_context(id)
                    consume()
            elif tapped and mode=="build":
                if builder.only_place:close_all()
                else:builder.reset()
        if mode=="build" and not event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
            var captured=builder.dragging or builder.drag_move or builder.hold_candidate or builder.strokes.active or builder.marquee.active
            builder.release(event.position,blocks_pointer())
            if captured:consume()
    elif mode=="build" and event is InputEventMouseMotion and builder.dragging:
        builder.stroke_pointer=event.position
    elif mode=="build" and event is InputEventMouseMotion and builder.hold_candidate and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
        builder.drag(event.position)
    elif event is InputEventMouseMotion and moving_view:
        drag_total+=event.relative.length()
        var before: float = stage.orbit
        stage.manipulate_view(event.relative)
        if ui.teaching(): ui.tutorial.mouse_turn(stage.orbit - before)
        consume()
    if event is InputEventKey and event.pressed:
        var key=event.keycode
        if mode=="app_library" and modules.app_library.shortcut(event):
            consume()
            return
        if mode=="quick_find" and modules.quick_find.shortcut(event):
            consume()
            return
        if true in plugins.call_hook(&"early_panel_shortcut", [event]):
            consume()
            return
        if event.echo and key not in [KEY_BRACKETLEFT,KEY_BRACKETRIGHT]:return
        if mode == "visual_effects":
            var preview: bool = monitors.workspace.keys.bindings.lookup(event) == "graphics_lab" if custom else (
                key == KEY_F7 and not event.get_modifiers_mask())
            if preview:
                open_graphics_lab()
                consume()
                return
        if not custom and event.ctrl_pressed and event.alt_pressed and key==KEY_K and not event.shift_pressed and (not feeds.nested or not monitors.workspace.keys.altgr(event)):
            modules.quick_find.toggle()
            consume()
            return
        # Windows maps AltGr text input to Ctrl+Alt, including @ and braces.
        if event.ctrl_pressed and event.alt_pressed and event.unicode>=32:return
        if mode=="t3" and event.ctrl_pressed and event.shift_pressed and key==KEY_Q:
            close_all()
            consume()
            return
        if mode=="archive" and modules.archive.shortcut(event):
            consume()
            return
        if mode=="organize" and modules.organize.shortcut(event):
            consume()
            return
        if mode in ["cinema","media","photo"] and modules.has("media") and modules.media.shortcut(event):
            consume()
            return
        if true in plugins.call_hook(&"panel_shortcut",[event]):
            consume()
            return
        var focused=get_viewport().gui_get_focus_owner()
        var typing:bool=focused is LineEdit or focused is TextEdit
        if key==KEY_ESCAPE:
            if graphics_lab: close_graphics_lab()
            elif mode=="build" and (builder.only_place or args.get("tutorial_piece",false)):close_all()
            elif mode=="build" and builder.marquee.active:builder.marquee.finish(false)
            elif mode=="build" and builder.section=="Find" and (typing or (builder.mode=="select" and not builder.selected)):build_ui.close_search()
            elif mode=="build" and (builder.mode!="select" or builder.selected) and not builder.only_place:builder.reset()
            elif mode:back(true)
            elif stage.ride:stage.dismount()
            elif stage.footpath.active:stage.footpath.cancel()
            elif db.hand:equip("")
            elif stage.sit:stage.stand()
            else:open("settings")
            consume()
            return
        var paste_modifier:bool=event.ctrl_pressed if not event.meta_pressed else OS.get_name()=="macOS" and not event.ctrl_pressed
        if key==KEY_V and paste_modifier and mode in ["","build","bag","storage","computer"] \
                and not typing and not event.alt_pressed and not event.shift_pressed \
                and not carry.source and not moving_view and not _app_drop and not work_focus.active \
                and (mode!="build" or not builder.has_gesture()):
            var point:=_pointer if _pointer.is_finite() else get_viewport().get_mouse_position()
            modules.pockets.clipboard.paste_here(_file_destination(point,true,true))
            consume()
            return
        if event.ctrl_pressed:
            if not mode and key==KEY_T and not event.alt_pressed and not event.shift_pressed:
                open("t3")
                consume()
                return
            if mode=="build":
                if key==KEY_F:
                    build_ui.start_search()
                    consume()
                    return
                if typing:return
                if key==KEY_A and not event.alt_pressed and not event.shift_pressed and not event.meta_pressed:
                    builder.select_all()
                    consume()
                    return
                if key in [KEY_D,KEY_S]:
                    builder.copy_selection(key==KEY_S)
                    consume()
                    return
                if key==KEY_Z or key==KEY_Y:
                    builder.history(key==KEY_Z and not event.shift_pressed)
                    consume()
                    return
            if not typing:
                match key:
                    KEY_L:open("browser")
                    KEY_K:open("editor")
                    KEY_O:import_here()
                    KEY_F:open("search")
                    _:return
                consume()
            return
        if typing:return
        if true in plugins.call_hook(&"island_shortcut",[event]):
            consume()
            return
        if mode=="build":
            match key:
                KEY_B:close_all()
                KEY_G:builder.cycle_grid()
                KEY_H:builder.cycle_roofs()
                KEY_M:builder.moving()
                KEY_R:builder.rotate(event.shift_pressed)
                KEY_DELETE:builder.erase_selected()
                KEY_BRACKETLEFT:builder.raise_by(-.05)
                KEY_BRACKETRIGHT:builder.raise_by(.05)
                KEY_C:builder.tint_to((builder.tint+1)%6)
                _:return
            consume()
        elif mode=="":
            match key:
                KEY_E:use_hover()
                KEY_F:
                    var target=mouse_id if mouse_id else focus_id
                    if db.objects.has(target):open("item",{"id":target})
                KEY_I:open("bag")
                KEY_B:open("build")
                KEY_X:
                    if db.hand:open("build",{"id":db.hand,"only":true})
                    elif db.objects.has(mouse_id):approach(mouse_id,open.bind("build",{"id":mouse_id}))
                KEY_SPACE:
                    if db.hand:open("item",{"id":db.hand})
                    else:use_hover()
                KEY_F1:open("help")
                KEY_F7:
                    if event.get_modifiers_mask(): return
                    if graphics_lab: close_graphics_lab()
                    else: open_graphics_lab()
                KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6,KEY_7,KEY_8,KEY_9,KEY_0:
                    if event.alt_pressed:return
                    hotkey(9 if key==KEY_0 else key-KEY_1)
                KEY_T:open("islands")
                KEY_HOME:stage.home()
                _:return
            consume()
        elif key==KEY_I and mode=="bag":close_all();consume()

func consume():
    get_viewport().set_input_as_handled()

func _held_stock_key(id: String, key: Key) -> bool:
    return Input.is_key_pressed(key) and (not feeds.nested or monitors.workspace.app_keys.stock_action_enabled(id))

func _unhandled_input(event:InputEvent):
    if not initialized or busy or _choosing_file() or monitors.is_focused() or mode not in ["","build","wire"]:return
    if work_focus.active or (feeds.nested and monitors.workspace.palette.visible):return
    if graphics_lab and event is InputEventMouse and graphics_lab.contains_point(event.position):return
    var zoom := IslandInput.zoom_direction(event)
    var focus := get_viewport().gui_get_focus_owner()
    if zoom and not (focus is LineEdit or focus is TextEdit):
        stage.dolly(zoom)
        consume()
        return
    if event is InputEventMouseButton and event.pressed:
        match event.button_index:
            MOUSE_BUTTON_RIGHT:
                moving_view=true
                view_start=event.position
                drag_total=0.
            MOUSE_BUTTON_WHEEL_UP:stage.dolly(-1)
            MOUSE_BUTTON_WHEEL_DOWN:stage.dolly(1)
            MOUSE_BUTTON_MIDDLE:
                stage.orbit=0.
                if stage.editing:
                    # Preserve the current plot under the camera, even far
                    # from the player, and leave the walking view untouched.
                    builder.reset_camera()
                else:
                    stage.reset_walking_view()
            MOUSE_BUTTON_LEFT:
                if mode=="build":
                    builder.down(event.position,false,event.get_modifiers_mask())
                elif mode=="wire":modules.workshop.wire_click(stage.pick(event.position))
                elif mode=="":
                    var hit=stage.pick(event.position)
                    if stage.ride:
                        if hit==stage.ride.id:stage.dismount()
                    elif ui.teaching():
                        if ui.tutorial.step==ui.Tutorial.Step.WALK and not hit:stage.footpath.press(event.position)
                    elif hit:
                        if not carry.arm_world(hit,event.position):click_world(hit,event.position)
                    elif db.hand:open("build",{"id":db.hand,"only":true})
                    elif not moving_view:stage.footpath.press(event.position)
            _:return
        consume()


func open(page:String,params:Dictionary={},remember:=true):
    if not initialized or busy:return
    if page in HOST_APP_PAGES and not allow_host_apps():return
    if page=="system_panel" and not pages.has(page):return
    if ui.teaching() and not mode:
        if page=="build" and ui.tutorial.step in [ui.Tutorial.Step.BUILD,ui.Tutorial.Step.PARCEL]:
            var practice: bool = ui.tutorial.step==ui.Tutorial.Step.PARCEL
            params={"tutorial_piece":true,"practice_chair":practice,"kind":"chair" if practice else ("flowers" if db.outdoors(db.area) else "floor_plant")}
        elif page=="settings" and ui.tutorial.step==ui.Tutorial.Step.SETTINGS:
            params={"category":"controls"}
    if page=="launcher":page="quick_find"
    if page=="editor" and opens_in_default_app(params.get("relative", "")):
        service.request("project_file_path", {"project": db.project().path, "relative": params.relative}, _open_system_file_reply)
        return
    if page=="browser":
        var url: String = params.get("url", "")
        if not url.is_empty() and not Links.bookmark_url_ok(url):
            toast(L10n.text("Use an HTTP or HTTPS address."), "help")
            return
        if not feeds.nested:
            _open_default_browser(url if url else "https://duckduckgo.com/")
            return
    if OS.get_name()=="macOS":
        if page=="app_library":
            open_desktop()
            return
        var kind: String = {"mac_finder":"finder","mac_terminal":"terminal"}.get(page,"")
        if page=="t3":kind=params.get("native","t3")
        if kind=="browser":kind="chrome"
        if page=="editor" and not params.has("relative"):kind="code"
        if kind:
            if mode:close_all()
            monitors.open_mac(kind,params.get("url",""))
            return
    if feeds.nested:
        var space = monitors.workspace
        if page in work_focus.RETURN_PANELS and mode!="quick_find" and (monitors.is_focused() or (work_focus.active and not mode and page!="quick_find")):
            params=params.duplicate()
            if not monitors.is_focused():
                params.return_launcher=true
            elif monitors.mode==monitors.Mode.USE:
                params.return_window=feeds.info(monitors.selected).get("token","")
                params.return_flat=monitors.close_up
            elif monitors.mode==monitors.Mode.PICK:params.return_picker=space.computer
        var owner: String = space.launch_owner()
        # Physical computer buttons carry an object ID. Restoring a profile
        # (including a former desk) carries its immutable session ID instead.
        if params.has("owner"): owner = params.owner
        elif params.has("computer"): owner = space.sessions.for_desk(params.computer)
        elif mode=="computer": owner = space.sessions.for_desk(args.id)
        if page=="app_library":
            params = params.duplicate()
            params.owner = owner
        if page=="quick_find" and not params.has("owner"):
            params = params.duplicate()
            params.owner = owner
        if page=="linux_apps":
            if mode:close_all()
            space.pick(owner)
            return
        if page in ["linux_app","linux_window"]:
            space.launch(params.kind,owner,false,-1,params)
            return
        if page=="linux_agent" or (page=="t3" and params.get("native","t3")=="t3"):
            space.launch("opencode" if page=="linux_agent" else "t3",owner)
            return
        if page=="browser" or (page=="t3" and params.get("native") in ["browser","edge","chrome"]):
            space.launch("chrome" if params.get("native") == "chrome" else space.browser(owner),owner,false,-1,params)
            return
        if page=="editor":
            space.launch("editor",owner,false,-1,params)
            return
    if page=="editor":
        if params.has("relative"):
            service.request("open_project_text", {"project":db.project().path,"relative":params.relative},
                func(result): toast(result.get("error",L10n.text("Opening text editor")),"help" if result.has("error") else "launch"))
        elif OS.get_name()=="Windows":
            modules.computer.launch_native("editor")
        else:
            toast(L10n.text("Open a text editor from your desktop."),"help")
        return
    if page=="":
        close_all()
        return
    if page != "build" and not pages.has(page):
        toast(L10n.text("No app registered for ")+page+".","help")
        return
    if page=="build" or not remember:trail.clear()
    elif mode and page!=mode:
        # Related Settings editors can link to each other. Returning to the
        # previous one restores its view instead of extending the trail.
        if trail and trail.back()[0]==page and params.is_empty() and MenuBook.OWNERS.has(mode) \
                and MenuBook.OWNERS.has(page) and MenuBook.category_for(mode,args)==MenuBook.category_for(page,trail.back()[1]):
            var origin:=get_viewport().gui_get_focus_owner()
            back(origin!=null and origin.has_focus(true))
            return
        # The work apps link to one another. Keep one entry per surface so
        # a long editing session is still only a few Back presses from home.
        if page in ["t3","computer"]:
            for i in range(trail.size()-1,-1,-1):
                if trail[i][0]==page:trail.remove_at(i)
        var previous := [mode,builder.suspended() if mode=="build" else args]
        var book = ui.menu_book()
        if book: previous.append(book.location())
        trail.append(previous)
        if trail.size()>24:trail.pop_front()
    _navigate(page,params)

func _navigate(page:String,params:Dictionary,refresh_pockets:=true):
    if mode == "visual_effects": _save_graphics_effects()
    close_graphics_lab()
    carry.cancel()
    stage.footpath.cancel()
    moving_view=false
    var was=mode
    if page:stage.dismount()
    # A dismissed panel can leave the cursor over a distant prop. Wait
    # for pointer movement before showing its hint. Clicks still pick it.
    if was and not page:_resting_cursor=get_viewport().get_mouse_position()
    if stage.editing and page!="build":
        builder.leave()
    if was=="storage":stage.open_case("")
    if work_focus.active and page and page not in work_focus.DESKTOP_PANELS:
        monitors.workspace.set_focus(false)
    mode=page
    args=params
    sync_world_render()
    screen_change.emit(was,mode)
    ui.wipe()
    if refresh_pockets:ui.refresh_bar(true)
    stage.player_action=""
    if was!=mode and mode!="":
        match mode:
            "bag":sound.cue("satchel")
            "storage":
                if db.objects.get(params.get("id",""),{}).get("kind","") in ["case","basket","shelf","tea_table"]:sound.cue("latch")
            "t3","cinema","media","help":pass
            _:sound.cue("open" if was=="" else "page")
    match mode:
        "":
            sound.cue("close")
        "build":
            builder.enter(params.get("id",""),params.get("kind",""),params.get("only",false),params)
            if params.has("restore"):builder.restore(params.restore)
            if params.has("layout"):builder.reuse(params.layout)
        _:
            pages[mode].call(params)
    if was != page and mode == page: ui.animate_page(was.is_empty())

func back(restore_settings_focus := false):
    if mode=="device_edit" and modules.devices.cancel_removal():return
    if mode=="devices" and modules.devices.close_details():return
    if mode in work_focus.RETURN_PANELS and feeds.nested and (args.has("return_window") or args.has("return_picker") or args.has("return_launcher")):
        var from=args
        close_all()
        if from.has("return_launcher"):
            open("launcher",{"owner":monitors.workspace.computer})
            return
        if from.has("return_picker"):
            monitors.workspace.pick(from.return_picker)
            return
        var id:int=monitors.workspace.slot_for(from.return_window)
        if id>=0 and feeds.info(id).get("state") in ["live","starting"]:
            if monitors.mode==monitors.Mode.USE and monitors.selected==id:
                monitors.restore_launcher_input()
            else:
                monitors.focus_screen(id,from.get("return_flat",true))
        return
    if mode == "plugin_install" and not trail:
        close_all()
        return
    if trail:
        var prev=trail.pop_back()
        _navigate(prev[0],prev[1])
        var book = ui.menu_book()
        if book and mode==prev[0]:
            book.restore_location.call_deferred(prev[2] if prev.size()>2 else {},restore_settings_focus)
    elif MenuBook.OWNERS.has(mode):
        var origin := &"OpenVisualEffects" if mode == "visual_effects" else &""
        _navigate("settings",{"category":MenuBook.category_for(mode,args)})
        if restore_settings_focus and mode=="settings":modules.options.restore_settings_focus(origin)
    else:close_all()

func refresh_shared_objects(collection := "") -> void:
    object_art_changed(db.refresh_shared_objects(collection))

func publish_shared_objects(collection: String, ticket: String) -> Dictionary:
    var result: Dictionary = db.shared_objects.publish(collection, ticket)
    if result.has("error"): return result
    db.apply_shared_objects(result.changed)
    object_art_changed(result.changed)
    return result.collection

func object_art_changed(kinds: Array[String]) -> void:
    if kinds.is_empty(): return
    builder.shared_objects_changed(kinds)
    build_ui.collections_changed()

func redraw():
    if not mode or mode=="build":return
    if pages.has(mode):
        U.clear(ui.overlay)
        pages[mode].call(args)

func close_all(refresh_pockets:=true):
    trail.clear()
    _navigate("",{},refresh_pockets)

# Keep arrival sounds quiet while a player is working or playing media.
var _last_arrival:=-3000

func _arrival(_message:String,glyph:String):
    if not initialized or mode or busy or glyph not in ["bag","agent"]:return
    var now:=Time.get_ticks_msec()
    if now-_last_arrival<1600:return
    _last_arrival=now
    if not sound.media_ducked:sound.cue("notification")
    if not work_focus.active and not db.hand and not carry.dragging:stage.player.gesture("message")

func toast(text:String,glyph:="check"):
    _wake_rendering()
    if is_instance_valid(ui) and ui.is_inside_tree():ui.toast(text,glyph)

func hotkey(index:int):
    if index<0 or index>=ui.quick.size():return
    var id:String=ui.quick[index]
    if not id:import_files("bag",false,index);return
    if not db.item_available(id):return
    if db.hand==id:open("item",{"id":id})
    else:equip(id)

func equip(id:String):
    if id and (not db.item_available(id) or db.objects[id].holder!="bag"):return
    stage.stand()
    db.hand=id
    stage._hold(true)
    stage.player.gesture("pickup" if id else "stow")
    if mode:close_all()
    sound.cue("pickup" if id else "drop")
    ui.refresh_bar()
    db.remember()

func label_for(id:String) -> String:
    if id=="@exit":return "Return to Island" if db.location_areas.has(db.area) else "Step outside"
    var character: Dictionary = stage.interactive_character(id)
    if character: return character.label
    if id.begins_with("@") and modules.crew.by_visitor.has(id.substr(1)):
        var worker = modules.crew.by_visitor[id.substr(1)]
        return worker.interaction_label if worker.interaction_label else "Talk to "+worker.source
    if id=="@otter":return "Pip"
    if id=="@auk":return "Skipper · Island guide"
    if not db.objects.has(id):return ""
    var o:Dictionary=db.objects[id]
    if o.get("packed",false) and not o.holder:return "Build "+db.title(id)
    if db.hand and db.accepts(id,db.objects[db.hand]):
        return "Insert "+db.title(db.hand) if db.spec(id).capacity==1 else "Store in "+db.title(id)
    if stage.sit==id:return "Stand up"
    if db.spec(id).get("file",false) and o.get("asset",""):return "Open "+db.title(id)
    var action := plugins.object_action(id)
    if action.get("world_label",""):return action.world_label
    if db.spec(id).get("room",false):return "Enter "+db.title(id)
    if db.spec(id).get("seat",false):return "Sit down"
    var view := plugins.item_view(o.kind)
    if view:return view.label
    match o.kind:
        "door","gate":return "Close" if o.open else "Open"
        "display_rack":return "Arrange display"
        "debug_console":return "Use Debug Console"
        "keyboard":return "Customize keys"
        "cabinet":return "Archive "+db.title(db.hand) if modules.archive.can_archive(db.hand) else "Island archive"
        "sorter":return "Sort deliveries"
        "plotter":return "Print photo"
        "nas":return "Network storage"
        "toolbox":return "Craft a workstation"
        "lamp_desk","wall_light","fan":return "Switch off" if o.get("lit",o.kind!="fan") else "Switch on"
        "mailbox":return "Deliveries"
        "board":return "Research board"
        "computer":return "Open desktop"
        "link":return "Open "+db.title(id)
        "code_pin":return "Edit "+db.title(id)
        _:return db.title(id)

func open_source(o:Dictionary):
    if not db.projects.has(o.project):
        toast(L10n.text("This source pin’s project is unavailable."),"help")
        return
    open_project(o.project,"editor",{"relative":o.relative,"cursor":{"line":o.line,"column":o.column}})

static func opens_in_default_app(filename: String) -> bool:
    return filename.get_extension().to_lower() in SYSTEM_FILE_EXTENSIONS


static func _launch_system_file(path: String) -> int:
    # GIO recognizes the desktop MIME association for TSV even on generic Linux sessions.
    if OS.get_name() == "Linux" and opens_in_default_app(path) and FileAccess.file_exists("/usr/bin/gio"):
        return OK if OS.create_process("/usr/bin/gio", ["open", path]) > 0 else ERR_CANT_OPEN
    return OS.shell_open(path)


func open_system_file(path: String) -> bool:
    var target := Platform.host_path(path)
    if OS.get_name() == "Windows":
        target = "\\\\" + target.substr(8) if target.begins_with("\\\\?\\UNC\\") else target.trim_prefix("\\\\?\\")
    if shell_open_file.call(target) == OK:
        return true
    toast(L10n.text("Couldn’t open %s. Check the default app for this file type.") % path.get_file(), "help")
    return false


func _open_system_file_reply(reply: Dictionary) -> void:
    if reply.has("error"):
        toast(reply.error, "help")
    elif open_system_file(reply.path):
        sound.cue("paper")


func open_file(id: String) -> void:
    if not allow_host_apps(): return
    var item: Dictionary = db.objects.get(id,{})
    if not db.spec(id).get("file",false) or not item.get("asset",""):
        toast(L10n.text("The island copy is unavailable."),"help")
        return
    if mode=="item" and args.get("id")==id:back()
    if opens_in_default_app(item.get("filename", "")):
        service.request("open_file", {"asset": item.asset}, _open_system_file_reply)
        return
    service.request("open_file",{"asset":item.asset},func(reply: Dictionary):
        if reply.has("error"):
            toast(reply.error,"help")
        elif feeds.nested:
            monitors.workspace.open_path(reply.path)
        elif OS.get_name()=="Windows":
            open_system_file(reply.path)
    )

func interaction_target()->String:
    if stage.ride:return stage.ride.id
    # A stationary mouse may point at a distant prop after the camera moves.
    # E answers the nearby worker. Clicking still picks the object under it.
    if not db.hand and focus_id.begins_with("@") and not mouse_id.begins_with("@"):
        var work=modules.crew.by_visitor.get(focus_id.substr(1))
        if (work and work.seeking) or stage.interactive_character(focus_id).get("seeking",false):return focus_id
    return mouse_id if mouse_id else focus_id

func use_hover():
    if stage.ride:
        stage.dismount()
        return
    if db.objects.get(db.hand,{}).get("kind")=="debug_console":
        use(db.hand)
        return
    var id=interaction_target()
    if id:use_world(id)
    elif db.hand:open("item",{"id":db.hand})
    else:open("bag")

# Shared by ordinary insertions and pointer drops. The prop has already
# moved in the same validated transaction that returned the old contents.
func inserted(current:String,id:String,dragged:=false):
    sound.inserted(db.objects[current].kind)
    var gesture:="hang" if db.spec(id).get("wall",false) else "place"
    stage.player.gesture(gesture,stage.boxes.get(id,{}).get("center",Vector3.INF))
    db.remember()
    toast("%s  ·  %s"%[db.title(current),db.title(id)],"check")
    var kind:String=db.objects[id].kind
    if kind in db.PLAYERS:
        if not dragged or db.objects[current].kind!="photo":modules.media.play(id,true)
    elif kind=="sorter":service.arrived.emit(id,[db.objects[current]])
    elif kind=="plotter":open("machine",{"id":id})
    elif kind in ["frame","wall_frame"] and not dragged:open("photo",{"id":current,"frame":id})

# Physical interaction belongs to the island. Desktop commands and files
# already in Pockets have their own direct entry points.
func approach(id:String,action:Callable,point:=Vector2.INF,preferred_seat:=-1,keep_window:=false):
    if busy:return
    stage.dismount()
    stage.footpath.cancel()
    if not id.begins_with("@"):
        if not db.objects.has(id):return
        if db.stored(id) or stage.sit==id or db.area==id:
            action.call()
            return
        while db.objects[id].holder:
            action=_while_held.bind(id,db.objects[id].holder,action)
            id=db.objects[id].holder
    var leave_menu:=close_all if mode and not keep_window and not modules.island_view.showing else Callable()
    stage.footpath.interact(id,action,leave_menu,point,preferred_seat)

func _while_held(id:String,holder:String,action:Callable):
    if db.objects.get(id,{}).get("holder","")==holder:action.call()
    else:toast(L10n.text("That item has moved."),"help")

# Preserve the single atomic move and its undo record. A cancelled trip
# leaves the source and any items it would have replaced exactly as they were.
func deliver(id:String,into:String,action:Callable,point:=Vector2.INF,keep_window:=false):
    var commit:=_finish_delivery.bind(db.revision,action)
    if into=="bag":
        approach(id,commit)
        return
    approach(id,_deliver_to.bind(id,into,point,db.revision,commit,keep_window),Vector2.INF,-1,keep_window)

func _deliver_to(id:String,into:String,point:Vector2,revision:int,commit:Callable,keep_window:bool):
    if db.revision!=revision:
        toast(L10n.text("Move cancelled. The island changed."),"help")
        return
    approach(into,commit,point,-1,keep_window)
    if stage.footpath.approaching():stage.footpath.carry(id)

func _finish_delivery(revision:int,action:Callable):
    if db.revision!=revision:
        toast(L10n.text("Move cancelled. The island changed."),"help")
        return
    action.call()

enum WorldAction { DETAILS, APPROACH, VIEW, BUILD }

func open_world_context(id:String):
    open("storage" if modules.pockets.opens_storage(id) else "item",{"id":id})

# Resolve the action before pathfinding. Decorations have details but no
# primary action, so a stray click must not queue a trip to their menu.
func _world_action(id:String)->WorldAction:
    # Working agents are shortcuts. A worker coming to ask for input can
    # move out of a walking route before the player reaches its old position.
    if id.begins_with("@"):
        return WorldAction.VIEW if modules.crew.by_visitor.has(id.substr(1)) else WorldAction.APPROACH
    if not db.objects.has(id):return WorldAction.DETAILS
    if db.objects[id].get("packed",false) and not db.objects[id].holder:return WorldAction.BUILD
    # Inserting media, framing a photo and pinning a document require hands.
    if db.hand and db.accepts(id,db.objects[db.hand]):return WorldAction.APPROACH
    var kind:String=db.objects[id].kind
    if db.spec(id).get("room",false) or db.spec(id).get("seat",false):return WorldAction.APPROACH
    if plugins.item_view(kind):return WorldAction.VIEW
    if db.spec(id).has("storage_fixture"):return WorldAction.APPROACH
    if db.spec(id).get("file",false) and db.objects[id].get("asset",""):return WorldAction.VIEW
    if modules.has("devices") and modules.devices.handles(id):return WorldAction.APPROACH
    var action := plugins.object_action(id)
    if action.get("world_label",""):
        return WorldAction.VIEW if action.get("in_reach",false) else WorldAction.APPROACH
    match kind:
        "board":
            if db.hand and (db.spec(db.hand).get("file",false) or db.objects[db.hand].kind=="link"):
                return WorldAction.APPROACH
            return WorldAction.VIEW if pages.has("board") else WorldAction.DETAILS
        "frame","wall_frame":
            return WorldAction.APPROACH if db.inside(id).is_empty() else WorldAction.VIEW
        "computer","display_rack","code_pin","link","photo","meeting_tv":
            return WorldAction.VIEW
        "door","gate","lamp_desk","wall_light","fan",\
        "keyboard","debug_console",\
        "cabinet","sorter","plotter",\
        "nas","toolbox","mailbox","usb","shelf","basket","case","tea_table","workbench",\
        "book_divider","tv","wall_cinema","radio":
            return WorldAction.APPROACH
    return WorldAction.DETAILS

func click_world(id:String,mouse:=Vector2.INF,view:Camera3D=null):
    use_world(id,false,stage.seat_slot_at(id,mouse,view))

func use_world(id:String,allow_details:=true,preferred_seat:=0):
    if busy:return
    if stage.ride:
        if id==stage.ride.id:stage.dismount()
        return
    var character: Dictionary = stage.interactive_character(id)
    if character:
        stage.footpath.cancel()
        character.open.call()
        return
    match _world_action(id):
        WorldAction.BUILD:
            use(id)
        WorldAction.VIEW:
            var item: Dictionary = db.objects.get(id,{})
            if db.spec(id).get("file",false) and item.get("asset",""):
                stage.footpath.cancel()
                item_used.emit(item.kind)
                open_file(id)
            else:use(id)
        WorldAction.APPROACH:
            if db.spec(id).get("seat",false) and stage.nodes.has(id) and stage.sit!=id:
                approach(id,func(slot:int):use(id,slot),Vector2.INF,preferred_seat)
            else:approach(id,use.bind(id))
        WorldAction.DETAILS:
            if allow_details and db.objects.has(id):open("item",{"id":id})

func use(id:String,seat_slot:=0):
    stage.footpath.cancel()
    if id=="@exit":enter_room(db.region_of(db.area));return
    if id.begins_with("@"):
        var guest=stage.visitors.get(id.substr(1))
        if not guest:return
        guest.wave=1.4
        stage.player.gesture("greet",guest.actor.global_position+Vector3.UP*.95)
        sound.greet(guest.actor.kind)
        if modules.crew.open(id.substr(1)):return
        open("help")
        return
    if not db.item_available(id):return
    if db.objects[id].get("packed",false) and not db.objects[id].holder:
        open("build",{"id":id,"only":true})
        return
    item_used.emit(db.objects[id].kind)
    if db.hand and db.accepts(id,db.objects[db.hand]):
        var current:String=db.hand
        var problem:String=db.transfer(current,id,true)
        if problem:toast(problem,"help");return
        inserted(current,id)
        return
    var o:Dictionary=db.objects[id]
    if opens_in_default_app(o.get("filename", "")):
        open_file(id)
        return
    if db.spec(id).get("file",false) and plugins.file_viewers.open_file(id):return
    if modules.devices.handles(id):
        open("device_detail",{"id":id})
        return
    var action := plugins.object_action(id)
    if action.get("world_label",""):
        if action.has("use"):action.use.call()
        else:open(action.page,{"id":id})
        return
    if db.spec(id).get("room",false):
        enter_room(id)
        return
    if db.spec(id).get("seat",false):
        ui.current=""
        if stage.sit==id:
            stage.stand()
        else:
            stage.settle(id,true,seat_slot)
            if stage.sit==id:
                var computer := stage.computer_at_seat(id)
                if computer: open("computer",{"id":computer})
        return
    var view := plugins.item_view(o.kind)
    if view:
        open(view.page,{"id":id})
        return
    if db.spec(id).has("storage_fixture"):
        open("storage",{"id":id})
        return
    match o.kind:
        "door","gate","lamp_desk","wall_light","fan":
            var issue:String=stage.toggle(id)
            if issue:toast(issue,"help")
            elif not stage.nodes.has(id):
                var state:="Updated"
                if o.kind in ["door","gate"]:state="Open" if db.objects[id].get("open",false) else "Closed"
                toast(db.title(id)+"   ·   "+state,"check")
            else:
                sound.cue("door" if o.kind in ["door","gate"] else "switch")
                stage.player.gesture("tap",stage.boxes.get(id,{}).get("center",Vector3.INF))
            ui.current=""
        "board":
            if modules.has("board") and db.hand and (db.spec(db.hand).get("file",false) or db.objects[db.hand].kind=="link"):
                if modules.board.pin_item(db.hand,Props.Boards.project_for(db,o)):stage.player.gesture("place")
            elif pages.has("board"):open("board",{"id":id})
            else:open("item",{"id":id})
        "computer":open("computer",{"id":id})
        "display_rack":open("display",{"id":id})
        "meeting_tv":open("conference_tv",{"id":id})
        "debug_console":open("debug_console",{"id":id})
        "keyboard":open("customize",{"id":id})
        "cabinet":
            if stage.nodes.has(id):Props.Cabinet.file(stage.nodes[id])
            stage.player.gesture("place",stage.boxes.get(id,{}).get("center",Vector3.INF))
            if modules.archive.can_archive(db.hand):modules.archive.single(db.hand)
            else:open("archive")
        "sorter","plotter","nas","toolbox":open("machine",{"id":id})
        "link":open("browser",{"url":o.get("url","https://duckduckgo.com/")})
        "code_pin":open_source(o)
        "mailbox":open("bag",{"deliver":true})
        var storage_kind when storage_kind in modules.pockets.STORAGE_KINDS:open("storage",{"id":id})
        "tv","wall_cinema","radio":
            if db.inside(id):modules.media.play(id,true)
            else:open("storage",{"id":id})
        "photo":open("photo",{"id":id})
        "frame","wall_frame":
            var contents:Array=db.inside(id)
            if contents:open("photo",{"id":contents[0].id,"frame":id})
            else:open("storage",{"id":id})
        _:open("item",{"id":id})

func enter_room(where:String,landing:Dictionary={}):
    if db.location_areas.has(db.area) and where==db.area:
        locations.choose("island")
        return
    if busy or where==db.area:return
    var leaving:bool=db.outdoors(where) or db.location_areas.has(where)
    var house:String=db.area if leaving else where
    # Locate can enter another room from anywhere. The destination may
    # have no local facade. Validate it before blocking navigation.
    if not db.objects.has(house) or not db.spec(house).get("room",false) or db.objects[house].holder:
        toast(L10n.text("This entrance is unavailable."),"help")
        return
    if leaving and db.objects[house].area!=where:return
    stage.dismount()
    if mode:close_all()
    busy=true
    sound.cue("door")
    var transition=ui.fade
    if not leaving and stage.nodes.has(house):
        var obj=stage.nodes[house]
        obj.create_tween().set_trans(Tween.TRANS_SINE).tween_method(stage.open_door.bind(obj,house),0.,1.,.29)
        await get_tree().create_timer(.11).timeout
    await transition.create_tween().tween_property(transition,"modulate:a",1.,.23).finished
    if landing:
        stage.land(landing)
    elif not leaving:
        stage.arrive(where,stage.entrance(where),PI)
    else:
        var o=db.objects[house]
        var dest=Vector2(o.x,o.z)+Vector2(0.,3.).rotated(-o.yaw)
        stage.arrive(o.area,dest,o.yaw)
        if stage.nodes.has(house):
            var obj=stage.nodes[house]
            stage.open_door(1.,obj,house)
            obj.create_tween().set_trans(Tween.TRANS_SINE).tween_method(stage.open_door.bind(obj,house),1.,0.,.46)
    await transition.create_tween().tween_property(transition,"modulate:a",0.,.26).finished
    busy=false
    toast(db.title(db.area),"home")

func _landed(id:String):
    if not db.objects.has(id):return
    var o:Dictionary=db.objects[id]
    if not mode and not busy:
        sound.cue("drop")
        if not db.hand and not carry.dragging:
            stage.player.gesture("place",stage.boxes.get(id,{}).get("center",Vector3.INF))
    var where:String=db.title(o.on if o.on else o.area)
    var keys:="Esc, then Ctrl + Z" if monitors.is_focused() else "Ctrl + Z"
    toast(db.title(id)+"   ·   "+where+"   ·   "+keys,"check")

func receive_files(paths:PackedStringArray):
    _drop_at(paths,get_viewport().get_mouse_position())

func _drop_at(paths:PackedStringArray,point:Vector2):
    if not initialized or busy or _choosing_file():return
    var destination:=_file_destination(point,false)
    var dirs:=[]
    var files:=PackedStringArray()
    for path in paths:
        if DirAccess.dir_exists_absolute(path):dirs.append(path.replace("\\","/"))
        else:files.append(path)
    if files:service.queue_import(files,destination.holder,"import",destination.spot)
    if dirs:toast(L10n.text("Drop individual files to bring them onto the island."),"folder")

# Capture the destination and camera ray at button-up, before the app writes
# its offer or the import worker touches disk.
func app_content_drag(slot:int,point:Vector2,release:bool)->bool:
    if not initialized or busy or mode or _app_drop or _choosing_file() or work_focus.active:return false
    if not Rect2(Vector2.ZERO,ui.screen.size).has_point(point):return false
    if blocks_pointer() and not ui.pocket_rect().has_point(point) and carry._quick_at(point)<0:return false
    if not release:return feeds.native.desktop_drag_over_island(slot)
    var job:String=feeds.native.desktop_drop_on_island(slot)
    if not job:return false
    _app_drop=_file_destination(point,true)
    service.watch(job,_app_drop_received)
    return true

func _app_drop_received(data:Dictionary):
    feeds.native.desktop_finish_island_drop()
    var destination:=_app_drop
    _app_drop={}
    modules.pockets.clipboard.receive_offer(data,destination,"Dropped text.txt")

func _file_destination(point:Vector2,from_app:bool,pasting:=false)->Dictionary:
    var landing:String="bag" if from_app else service.inbox()
    var target:=""
    var spot:={}
    if mode in ["storage","computer"]:target=args.get("id","")
    elif mode=="bag":
        landing="bag"
        for tile in modules.pockets.grid.get_children():
            if tile.has_meta("empty_pocket") and tile.get_global_rect().has_point(point):
                spot={"pocket":tile.get_meta("empty_pocket")}
                break
    elif (mode=="" or (pasting and mode=="build")) and Rect2(Vector2.ZERO,ui.screen.size).has_point(point):
        var slot:int=carry._quick_at(point)
        if ui.pocket_rect().has_point(point):landing="bag"
        elif slot>=0:
            landing="bag"
            if slot<ui.quick.size():target=ui.quick[slot]
            if not target:spot={"pocket":slot}
        elif not blocks_pointer():
            target=stage.pick(point,"drop")
            # Direct drops onto a container retain priority. Loose files
            # follow a project's sorter when one is configured.
            if landing=="bag" and not db.spec(target).get("capacity",0):
                spot=preload("res://runtime/landing.gd").aim(stage,point,target)
    if db.item_available(target) and db.objects[target].kind=="computer":
        return {"holder":"bag","spot":{}}
    if db.item_available(target) and db.spec(target).get("capacity",0)>0:
        landing=target
    elif pasting and mode in ["","build"] and not spot and not ui.pocket_rect().has_point(point) and carry._quick_at(point)<0:
        # A cursor over the avatar, sky or a toolbar has no floor ray.
        spot={"area":db.area,"yaw":stage.yaw,"floor":db.player+Vector2.DOWN.rotated(-db.heading)*1.15}
    if pasting and spot.has("floor"):spot.paste=true
    return {"holder":landing,"spot":spot}

func _choosing_file()->bool:
    return is_instance_valid(file_picker)

func _stop_file_picker():
    if is_instance_valid(share_picker) and share_picker.choosing:share_picker.shutdown()
    if file_picker is Files:file_picker.shutdown()

func portal_picker(request:Dictionary):
    if not feeds.running:return
    if request.get("mode")=="screencast":SharePicker.portal(self,request)
    else:Files.portal(self,request)

func picker_home()->String:
    var scratch:=OS.get_environment("NOOKEN_WORKSPACE_QA")
    if OS.is_debug_build() and scratch.is_absolute_path() and qa_path==scratch.path_join("island"):
        return scratch.path_join("home")
    return OS.get_environment("HOME")

func file_dialog(action:int,title:String,callback:Callable,filename:="",filters:=PackedStringArray(),folder:="",portal:={}):
    if _choosing_file():return
    file_picker=Files.new()
    var host: Node = companions.dialog_parent(portal.slot) if portal.has("slot") else self
    host.add_child(file_picker)
    file_picker.open(self,action,title,callback,filename,filters,folder,portal)

func import_here():
    var target:="bag"
    if mode=="storage":
        target=modules.pockets.storage_import_target(args.get("id",""))
        if not target:
            toast(L10n.text("Open Pockets to import files."),"help")
            return
    import_files(target)

func import_files(holder:="bag",archive:=false,slot:=-1):
    var filters=PackedStringArray(["*.zip ; Portable drive"]) if archive else PackedStringArray()
    var spot:={"pocket":slot} if slot>=0 else {}
    file_dialog(FileDialog.FILE_MODE_OPEN_FILES,L10n.text("Import files into ")+db.title(holder),service.queue_import.bind(holder,"unpack" if archive else "import",spot),"",filters)

func save(automatic := false):
    if not initialized:return
    if windows.enabled:
        windows.remember(windows.MAIN, get_window())
        windows.remember(windows.FILM, modules.media.pip_window)
    plugins.call_hook(&"save_preferences")
    if not stage.editing and not stage.free_cam:
        db.settings.pitch=stage.pitch
        db.settings.zoom=stage.zoom
        db.settings.view=stage.orbit
    db.remember(automatic)

func _notification(what):
    if what==NOTIFICATION_WM_CLOSE_REQUEST:request_quit()
    elif what==NOTIFICATION_APPLICATION_FOCUS_OUT:
        moving_view=false
        _pointer=Vector2.INF
        if initialized:
            modules.pockets.clipboard.host_focus()
            carry.cancel()
            if mode=="display":modules.display.cancel()
            stage.footpath.cancel()
        if initialized and mode=="build" and builder.has_gesture():builder.reset()

func request_quit(exit_code := 0):
    if checking_quit:return
    _stop_file_picker()
    if initialized and not quittable and modules.has("options"):
        if mode=="confirm_quit":return
        if Platform.portable_trial() or modules.options.has_pending_work():
            open("confirm_quit")
            return
    checking_quit=true
    await shutdown()
    get_tree().quit(exit_code)

func _main_profile() -> String:
    return Platform.session_folder(qa_path)

func reload_session(action: String, reopen_system_settings := false) -> void:
    if busy or checking_quit: return
    var profile := session_profile
    match action:
        "reset": pass
        "fresh":
            var main := _main_profile()
            var test_saves := main.get_base_dir().path_join(main.get_file()+" Debug Saves")
            profile = test_saves.path_join(db.native.uid())
        "main": profile = ""
        _: return
    checking_quit = true
    await shutdown()
    var launcher := preload("res://runtime/launch.gd").new()
    launcher.qa_path = qa_path
    launcher.session_profile = profile
    if action == "reset": launcher.onboarding_profile = onboarding_destination
    launcher.reopen_system_settings = reopen_system_settings
    # The old scene and its native profile lock must be released before boot.
    var tree := get_tree()
    tree.process_frame.connect(tree.root.add_child.bind(launcher), CONNECT_ONE_SHOT)
    queue_free()

func shutdown():
    if not initialized:return
    _wake_rendering()
    if stage.flight.active:stage.flight.finish()
    _stop_file_picker()
    if is_instance_valid(share_picker):share_picker.shutdown()
    carry.cancel()
    busy=true
    if feeds.nested:
        var space = monitors.workspace
        var owners: Array = space.all_windows().map(func(info): return info.get("computer", ""))
        owners = owners.filter(space.sessions.scoped)
        var scoped: Array = []
        for owner: String in owners:
            if owner not in scoped: scoped.append(owner)
        if scoped: await space.window_session.park(scoped)
    save()
    set_process(false)
    plugins.shutdown()
    modules.conference_tv.stop_all()
    monitors.shutdown()
    feeds.shutdown()
    if modules.has("t3"):modules.t3.shutdown()
    if modules.has("media"):modules.media.shutdown()
    service.set_process(false)
    for voice in find_children("*","AudioStreamPlayer",true,false):
        voice.stop()
        voice.stream=null
    # Stop wildlife and weather callbacks during the mixer drain. Disabling the
    # sound branch also rejects late cues from UI signals via can_process().
    stage.process_mode = Node.PROCESS_MODE_DISABLED
    sound.process_mode = Node.PROCESS_MODE_DISABLED
    # Let the audio driver release its playback references before unloading Ogg.
    await get_tree().create_timer(.18).timeout

func _exit_tree():
    if not initialized:return
    world_rendering.stop()
    battery_saver.restore()
    save()
    feeds.shutdown()
    if modules.has("t3"):modules.t3.shutdown()
    db.native.media("shutdown","")
    U.audio=null

