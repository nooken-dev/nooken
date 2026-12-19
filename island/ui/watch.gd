extends Node
## The game, wardrobe and shelf share one watch. The native reader sleeps
## when the watch is off and its preview is closed. Only clothing is saved.
const U = preload("res://ui/paint.gd")
const Config = U.Config
const Device = preload("res://people/wristwatch.gd")
const Face = preload("res://ui/watch_face.gd")
const Glance = preload("res://ui/watch_glance.gd")
const CLOCK_COLOR := &"watch.clock_background"
signal updated

var app
var readings := preload("res://devices/watch_readings.gd").new()
var worn := false
var band := 0
var supported := false
var _timer := Timer.new()
var _clock: Button
var _icon: Button
var _icon_art: TextureRect


func setup(controller) -> void:
    app = controller
    app.pages.watch = _page
    supported = app.db.native.has_method("system_vitals")
    app.screen_change.connect(_screen_changed)
    _timer.ignore_time_scale = true
    _timer.timeout.connect(_poll)
    add_child(_timer)
    var ui = app.ui
    var slot: Control = ui.play_motion.slot(ui.play_bottom)
    _icon = U.button(slot,"",app.open.bind("watch"),U.PAPER,U.INK,"",0,0,21)
    _icon.name = "OpenWatch"
    _icon.tooltip_text = "Puffin Watch    H\nWear to see CPU, memory and free disk space"
    _icon.accessibility_name = _icon.tooltip_text
    ui._style_shortcut(_icon,U.PAPER,21)
    _icon_art = U.texture(_icon,null,0.)
    U.bind_appearance(_icon_art,^"texture",ui.badge.bind("watch"))
    var cap := U.key(_icon,"H",U.DARK,U.WHITE)
    cap.name = "Hotkey"
    U.anchor(cap,Control.PRESET_BOTTOM_RIGHT,Vector2(24,23),Vector2(6,6))
    _clock = U.button(ui.play_bottom,"",app.open.bind("watch"),CLOCK_COLOR,U.WHITE,"",104,0,31)
    _clock.name = "WatchClock"
    U.anchor(_clock,Control.PRESET_BOTTOM_LEFT,Vector2(317,104),Vector2(32,-31))
    Glance.new().attach(self,_clock,Glance.CLOCK)
    Config.watch(self,["ui.watch"],_apply_config)
    Config.watch(self,["preferences.appearance","profile"],_read_equipment)
    _apply_config()
    _read_equipment()


func _read_equipment() -> void:
    var strap: Variant = Config.preferred(app.db.settings,"preferences.appearance","watch_band",0)
    var wear: Variant = Config.preferred(app.db.settings,"preferences.appearance","watch",false)
    equip(wear is bool and wear,int(strap) if strap is float or strap is int else 0,false,false)


func _apply_config() -> void:
    _timer.wait_time = Config.number("ui.watch","poll_seconds",.2,.1,1.25)
    var side := Config.integer("ui.watch","shortcut_size_px",53,38,70)
    var icon_size := minf(side - 8.,Config.integer("ui.watch","shortcut_icon_size_px",43,20,62))
    _icon.custom_minimum_size = Vector2.ONE * side
    U.anchor(_icon.get_parent(),Control.PRESET_BOTTOM_LEFT,Vector2.ONE * side,Vector2(229,-79))
    _icon_art.custom_minimum_size = Vector2.ONE * icon_size
    U.anchor(_icon_art,Control.PRESET_CENTER,_icon_art.custom_minimum_size)
    var clock_color = U.config_color("ui.watch","clock_background",CLOCK_COLOR)
    app.ui._style_shortcut(_clock,clock_color,31,&"watch.clock_hover_background")
    if app.mode == "watch":
        app.ui.set_backdrop_opacity(Config.number("ui.watch","backdrop_opacity",.22,0.,1.))
    updated.emit()


func refresh_key() -> void:
    var key: String = app.ui.key_hint("watch","H")
    _icon.tooltip_text = "Puffin Watch    " + key + "\nWear to see CPU, memory and free disk space"
    _icon.accessibility_name = _icon.tooltip_text
    var cap: Control = _icon.get_node("Hotkey")
    cap.visible = key.length() in [1,2,3]
    cap.get_child(0).text = key


func equip(on: bool, strap: int = -1, save_now := true, record_choice := true) -> void:
    if record_choice:
        if Config.prefers_file("preferences.appearance","watch"): on = worn
        else: app.db.settings.watch = on
        if Config.prefers_file("preferences.appearance","watch_band"): strap = -1
        else: app.db.settings.watch_band = clampi(strap,0,Device.STRAPS.size()-1) if strap >= 0 else band
    var changed := worn != on
    if strap >= 0: band = clampi(strap,0,Device.STRAPS.size()-1)
    worn = on
    app.stage.player.set_watch(worn,band)
    refresh_hud(not app.ui.teaching() or app.ui.tutorial.step >= app.ui.Tutorial.Step.PHONE)
    _sync()
    if worn: app.stage.player.watch_levels(readings.levels)
    if app.mode == "watch": app.stage.player_action = "watch" if worn else ""
    updated.emit()
    if changed and app.feeds.nested: app.monitors.workspace.refresh_dock()
    if save_now and not app.db.persist("settings",app.db.settings):
        app.toast("Watch changed for this session. Couldn’t save the outfit.","help")

func refresh_hud(on: bool) -> void:
    app.ui._reveal(app.ui.clock, on and not worn)
    app.ui._reveal(_icon, on and not worn)
    app.ui._reveal(_clock, on and worn)


func _screen_changed(_was: String, _page_name: String) -> void:
    _sync()


func _sync() -> void:
    if supported and (worn or app.mode == "watch"):
        if _timer.is_stopped():
            _timer.start()
            _poll()
    else:
        stop()


func stop() -> void:
    if _timer.is_stopped(): return
    _timer.stop()
    app.db.native.stop_system_vitals()
    readings.reset()


func _poll() -> void:
    var packet: Variant = JSON.parse_string(app.db.native.system_vitals())
    if not readings.read(packet if packet is Dictionary else {},Time.get_ticks_msec()): return
    if worn: app.stage.player.watch_levels(readings.levels)
    updated.emit()


func _page(_args: Dictionary) -> void:
    app.stage.player_action = "watch" if worn else ""
    app.ui.dim(Config.number("ui.watch","backdrop_opacity",.22,0.,1.))
    var face := Face.new()
    app.ui.overlay.add_child(face)
    face.setup(self,app.back)
    U.anchor(face,Control.PRESET_CENTER_LEFT,Face.EXTENT,Vector2(86,0))
    app.ui.set_window_panel(face)


func dock_button(row: Control, dock, compact: bool) -> void:
    var button := U.button(row,"",_open_dock.bind(dock),U.GHOST,U.WHITE,"",dock.item_size,0,12)
    button.name = "DockWatch"
    button.custom_minimum_size.x = dock.item_size if compact else 213.
    Glance.new().attach(self,button,Glance.COMPACT if compact else Glance.DESK)


func _open_dock(dock) -> void:
    if not dock._menu("WatchMenu"): return
    dock.menu.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
    var face := Face.new()
    dock.menu.add_child(face)
    face.setup(self,dock.dismiss)
    dock._position_menu(dock.bar.find_child("DockWatch",true,false))
