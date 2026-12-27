extends RefCounted
## Suspend just the island. The root, compositor, desktop controls, services
## and agents keep processing input and updates on the regular scene tree.
const Config = preload("res://config/game_config.gd")
const RETURN_PANELS := ["app_library","quick_find","window_name","app_key_shortcut","drawer","system_panel","connections","window_settings","dock_settings","plugin_install"]
const TRAVEL_PANELS := ["islands","location_types","location_controls","location_form","island_map","region_form"]
const DESKTOP_PANELS := RETURN_PANELS + TRAVEL_PANELS + ["app_shortcuts","confirm_quit"]

var active := false
var _game
var _viewport: Viewport
var _camera: Camera3D
var _disabled_3d := false
var _scale := 1.
var _space: RID
var _space_active := false
var _physics_rate := 0
var _low_power := false
var _sleep_usec := 0
var _normal_sleep := 0
var _burst_until := 0
var _mouse_mode := Input.MOUSE_MODE_VISIBLE
var _muted := false
var _modes := {}
var _layers: Array[CanvasLayer] = []
var _paused: Array[AudioStreamPlayer] = []
var _recording := ""


func setup(game) -> void:
    _game = game
    _viewport = game.get_viewport()
    game.tree_exiting.connect(shutdown)


func enter() -> void:
    if active: return
    active = true
    _game.feeds.direct.focus_changed(true)
    _muted = AudioServer.is_bus_mute(0)
    # Master belongs to this Godot instance. Native Wayland clients have
    # their own audio connections, independent of the island mixer.
    AudioServer.set_bus_mute(0, true)
    _pause_media()

    # Re-enabling a branch unpauses even streams paused by the player.
    # Record those separately, without modifying the saved radio settings.
    for branch in [_game.sound, _game.stage.weather]:
        for child in branch.get_children():
            if child is AudioStreamPlayer and child.stream_paused:
                _paused.append(child)

    var lens = _game.monitors.lens
    lens.restore()
    _camera = _viewport.get_camera_3d()
    for branch: Node in [_game.stage, _game.builder, _game.sound, lens]:
        _modes[branch] = branch.process_mode
        branch.process_mode = Node.PROCESS_MODE_DISABLED
    # The camera vignette is a full-window canvas even with 3D disabled.
    for child in _game.stage.light.get_children():
        if child is CanvasLayer and child.visible:
            child.hide()
            _layers.append(child)

    _disabled_3d = _viewport.disable_3d
    _scale = _viewport.scaling_3d_scale
    _game.sync_world_render()
    # Godot retains its full-size depth, color and MSAA buffers on disable.
    # Shrink just those targets. The 2D canvas stays native.
    _viewport.scaling_3d_scale = Config.number("desktop.work_focus", "world_render_scale", .1, .1, 1.)
    _space = _viewport.find_world_3d().space
    _space_active = PhysicsServer3D.space_is_active(_space)
    if _space_active: PhysicsServer3D.space_set_active(_space, false)
    _physics_rate = Engine.physics_ticks_per_second
    var physics_cap := Config.integer("desktop.work_focus", "max_physics_hz", 30, 10, 120)
    Engine.physics_ticks_per_second = mini(_physics_rate, physics_cap)

    _mouse_mode = _game.feeds.cursor.base_mouse_mode
    _game.feeds.cursor.base_mouse_mode = Input.MOUSE_MODE_VISIBLE
    _low_power = OS.low_processor_usage_mode
    _sleep_usec = OS.low_processor_usage_mode_sleep_usec
    # Skip unchanged frames. A live window can still update at display rate.
    var hz := DisplayServer.screen_get_refresh_rate(_game.get_window().current_screen)
    var idle := Config.number("desktop.work_focus", "min_idle_poll_hz", 60., 30., 360.)
    OS.low_processor_usage_mode_sleep_usec = floori(1000000. / maxf(idle, hz))
    OS.low_processor_usage_mode = true
    _burst_until = 0


# A key or click can reach an otherwise idle client just after a poll.
# Briefly check its private socket more often, without redrawing unchanged
# frames or increasing the virtual output refresh rate. Never boost motion.
func input_burst(typing := false) -> void:
    # Stay alert across a short gap between letters, then restore idle pacing.
    var ms := Config.integer("desktop.work_focus", "typing_burst_ms", 150, 0, 500) if typing else Config.integer("desktop.work_focus", "click_burst_ms", 32, 0, 150)
    if ms == 0: return
    var until := Time.get_ticks_usec() + ms * 1000
    if not active:
        if typing: _game.feeds.direct.typing_burst(until)
        return
    if not OS.low_processor_usage_mode: return
    if not _burst_until: _normal_sleep = OS.low_processor_usage_mode_sleep_usec
    _burst_until = maxi(_burst_until, until)
    var interval := Config.integer("desktop.work_focus", "burst_poll_interval_us", 1500, 500, 16000)
    OS.low_processor_usage_mode_sleep_usec = mini(interval,_normal_sleep)


func end_burst(now := 0) -> void:
    if not _burst_until or (now and now<_burst_until): return
    _burst_until = 0
    OS.low_processor_usage_mode_sleep_usec = _normal_sleep


func leave() -> void:
    if not active: return
    active = false
    for branch: Node in _modes:
        branch.process_mode = _modes[branch]
    _modes.clear()
    for voice in _paused:
        if is_instance_valid(voice): voice.stream_paused = true
    _paused.clear()
    for layer in _layers:
        if is_instance_valid(layer): layer.show()
    _layers.clear()
    if is_instance_valid(_camera) and _camera.is_inside_tree():
        _camera.make_current()
    else:
        _game.stage.camera.make_current()
    _restore_engine()
    _game.sync_world_render()
    # The monitor or preset can change while the island is asleep.
    _game.stage.light.resize_world()
    _resume_media()


func _restore_engine() -> void:
    end_burst()
    if is_instance_valid(_game.feeds): _game.feeds.direct.focus_changed(false)
    OS.low_processor_usage_mode = _low_power
    OS.low_processor_usage_mode_sleep_usec = _sleep_usec
    Engine.physics_ticks_per_second = _physics_rate
    if _space_active: PhysicsServer3D.space_set_active(_space, true)
    _viewport.scaling_3d_scale = _scale
    _viewport.disable_3d = _disabled_3d
    if is_instance_valid(_game.feeds) and is_instance_valid(_game.feeds.cursor):
        _game.feeds.cursor.base_mouse_mode = _mouse_mode
    else:
        Input.mouse_mode = _mouse_mode
    AudioServer.set_bus_mute(0, _muted)


# The in-game TV and record player use a native decoder outside AudioServer.
# Only resume the same recording if we were the ones to pause it.
func _pause_media() -> void:
    var media = _game.modules.media
    # A floating TV is still visible over the focused desktop.
    if media.source and not media.pip_visible and not media.waiting():
        _recording = media.source
        media.pause()


func _resume_media() -> void:
    var media = _game.modules.media
    if _recording and media.source == _recording and media.waiting() and not media.player.has("error") and not media.player.get("ended", false):
        media.pause()
    _recording = ""


func shutdown() -> void:
    # A scene can close directly from work. Restore shared engine state
    # without restarting a decoder or touching children already torn down.
    if active:
        active = false
        _restore_engine()
